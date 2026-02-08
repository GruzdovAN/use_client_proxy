#!/bin/bash
# Скрипт для настройки сервиса на удаленном сервере Aeza через SSH
# Настраивает firewall и проверяет доступность сервиса на порту 30128 (SOCKS5)

set -e

# Параметры по умолчанию
SSH_HOST=""
SSH_PORT=22
SSH_USER="root"
SERVICE_PORT=30128
SSH_KEY=""

# Функция вывода справки
usage() {
    cat << EOF
Использование: $0 [OPTIONS]

Настраивает удаленный сервер Aeza для работы с прокси через SSH.

OPTIONS:
    -H, --host HOST          IP адрес или hostname удаленного сервера (обязательно)
    -u, --user USER          Пользователь SSH (по умолчанию: root)
    -p, --port PORT          Порт SSH (по умолчанию: 22)
    -s, --service-port PORT  Порт сервиса на удаленном сервере (по умолчанию: 30128)
    -k, --key PATH           Путь к SSH приватному ключу
    -h, --help               Показать эту справку

Примеры:
    $0 -H YOUR_AEZA_SERVER_IP -u art
    $0 -H YOUR_AEZA_SERVER_IP -u art -k ~/.ssh/id_rsa -s 30128

EOF
}

# Парсинг аргументов
while [[ $# -gt 0 ]]; do
    case $1 in
        -H|--host)
            SSH_HOST="$2"
            shift 2
            ;;
        -u|--user)
            SSH_USER="$2"
            shift 2
            ;;
        -p|--port)
            SSH_PORT="$2"
            shift 2
            ;;
        -s|--service-port)
            SERVICE_PORT="$2"
            shift 2
            ;;
        -k|--key)
            SSH_KEY="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Неизвестный параметр: $1"
            usage
            exit 1
            ;;
    esac
done

# Проверка обязательных параметров
if [ -z "$SSH_HOST" ]; then
    echo "Ошибка: не указан хост (-H или --host)"
    usage
    exit 1
fi

# Формирование SSH команды
SSH_CMD="ssh"
if [ -n "$SSH_KEY" ]; then
    SSH_CMD="$SSH_CMD -i $SSH_KEY"
fi
SSH_CMD="$SSH_CMD -p $SSH_PORT -o StrictHostKeyChecking=no -o ConnectTimeout=10"
SSH_TARGET="$SSH_USER@$SSH_HOST"

echo "=== Настройка удаленного сервера Aeza $SSH_HOST ==="
echo "SSH пользователь: $SSH_USER"
echo "SSH порт: $SSH_PORT"
echo "Порт сервиса (SOCKS5): $SERVICE_PORT"
echo ""

# Проверка SSH подключения
echo "1. Проверка SSH подключения..."
if $SSH_CMD $SSH_TARGET "echo 'SSH подключение успешно'" > /dev/null 2>&1; then
    echo "   ✅ SSH подключение работает"
else
    echo "   ❌ Не удалось подключиться по SSH"
    echo "   Проверьте:"
    echo "   - Доступность сервера $SSH_HOST"
    echo "   - Правильность SSH порта ($SSH_PORT)"
    echo "   - Наличие SSH ключа или пароля"
    exit 1
fi

# Проверка наличия сервиса на целевом порту
echo ""
echo "2. Проверка сервиса на порту $SERVICE_PORT..."
set +e
check_result=$($SSH_CMD $SSH_TARGET "command -v ss > /dev/null 2>&1 && ss -tlnp 2>/dev/null | grep -q ':$SERVICE_PORT '" 2>/dev/null; echo $?)
set -e
if [ "$check_result" = "0" ]; then
    echo "   ✅ Сервис слушает на порту $SERVICE_PORT"
    set +e
    $SSH_CMD $SSH_TARGET "ss -tlnp 2>/dev/null | grep ':$SERVICE_PORT '" 2>/dev/null || true
    set -e
else
    echo "   ⚠️  Сервис не найден на порту $SERVICE_PORT"
    echo "   Убедитесь, что SOCKS5 прокси запущен и слушает на порту $SERVICE_PORT"
fi

# Настройка firewall (ufw)
echo ""
echo "3. Настройка firewall (ufw)..."
if $SSH_CMD $SSH_TARGET "command -v ufw > /dev/null 2>&1" 2>/dev/null; then
    echo "   ufw найден, настраиваем правила..."
    
    set +e
    if $SSH_CMD $SSH_TARGET "ufw status | grep -q '$SERVICE_PORT/tcp'" 2>/dev/null; then
        set -e
        echo "   ✅ Правило для порта $SERVICE_PORT уже существует"
    else
        set -e
        echo "   Добавление правила для порта $SERVICE_PORT..."
        $SSH_CMD $SSH_TARGET "ufw allow $SERVICE_PORT/tcp comment 'Aeza proxy SOCKS5'" 2>/dev/null || {
            echo "   ⚠️  Не удалось добавить правило (может потребоваться sudo)"
            echo "   Попробуйте выполнить вручную: sudo ufw allow $SERVICE_PORT/tcp"
        }
    fi
    
    echo ""
    echo "   Статус firewall:"
    set +e
    $SSH_CMD $SSH_TARGET "ufw status | head -5" 2>/dev/null || true
    set -e
else
    echo "   ⚠️  ufw не установлен, пропускаем настройку firewall"
    echo "   Убедитесь, что порт $SERVICE_PORT открыт в firewall вручную"
fi

# Проверка доступности сервиса извне
echo ""
echo "4. Проверка доступности сервиса с локальной машины..."
if command -v nc > /dev/null 2>&1; then
    set +e
    if command -v timeout > /dev/null 2>&1; then
        timeout_result=$(timeout 3 nc -zv $SSH_HOST $SERVICE_PORT 2>&1)
        timeout_exit=$?
    else
        timeout_result=$(nc -zv -w 3 $SSH_HOST $SERVICE_PORT 2>&1)
        timeout_exit=$?
    fi
    if echo "$timeout_result" | grep -q "succeeded\|open"; then
        set -e
        echo "   ✅ Порт $SERVICE_PORT доступен с локальной машины"
    else
        set -e
        echo "   ⚠️  Порт $SERVICE_PORT недоступен с локальной машины"
        echo "   Возможные причины:"
        echo "   - Firewall блокирует подключения"
        echo "   - Сервис не слушает на внешнем интерфейсе"
        echo "   - Сетевые ограничения"
    fi
else
    echo "   ⚠️  nc (netcat) не установлен, пропускаем проверку"
fi

# Финальная проверка
echo ""
echo "5. Финальная проверка на удаленном сервере..."
set +e
final_check=$($SSH_CMD $SSH_TARGET "command -v ss > /dev/null 2>&1 && ss -tlnp 2>/dev/null | grep -q ':$SERVICE_PORT '" 2>/dev/null; echo $?)
set -e
if [ "$final_check" = "0" ]; then
    echo "   ✅ Сервис активен на порту $SERVICE_PORT"
    set +e
    $SSH_CMD $SSH_TARGET "ss -tlnp 2>/dev/null | grep ':$SERVICE_PORT '" 2>/dev/null || true
    set -e
else
    echo "   ❌ Сервис не найден на порту $SERVICE_PORT"
    echo "   Запустите SOCKS5 прокси на удаленном сервере Aeza перед использованием"
fi

echo ""
echo "=== Настройка завершена ==="
echo ""
echo "Сервер Aeza: $SSH_HOST"
echo "Порт сервиса (SOCKS5): $SERVICE_PORT"
echo ""
echo "Для применения Kubernetes манифестов выполните:"
echo "  kubectl apply -f k8s/deployment.yaml"
echo "  kubectl apply -f k8s/service.yaml"
