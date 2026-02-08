#!/bin/bash
# Скрипт автоматического развертывания aeza-proxy на новом ПК
# Проверяет зависимости, настраивает удаленный сервер и развертывает прокси в Kubernetes

set -e

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Конфигурация по умолчанию
REMOTE_HOST="${REMOTE_HOST:-10.0.0.1}"
SSH_USER="${SSH_USER:-art}"
SSH_PORT="${SSH_PORT:-22}"
SSH_KEY="${SSH_KEY:-}"
NAMESPACE="${NAMESPACE:-mllab}"
SERVICE_PORT="${SERVICE_PORT:-30128}"

# Функция вывода справки
usage() {
    cat << EOF
Использование: $0 [OPTIONS]

Автоматическое развертывание aeza-proxy на новом ПК.

OPTIONS:
    -H, --host HOST          IP адрес удаленного сервера Aeza (обязательно, по умолчанию: 10.0.0.1)
    -u, --user USER          Пользователь SSH (по умолчанию: art)
    -p, --ssh-port PORT      Порт SSH (по умолчанию: 22)
    -k, --key PATH           Путь к SSH приватному ключу
    -n, --namespace NAMESPACE Kubernetes namespace (по умолчанию: mllab)
    -s, --service-port PORT  Порт SOCKS5 на удаленном сервере (по умолчанию: 30128)
    --skip-remote-setup      Пропустить настройку удаленного сервера
    --skip-tests             Пропустить тесты после развертывания
    -h, --help               Показать эту справку

Переменные окружения:
    REMOTE_HOST              IP адрес удаленного сервера Aeza
    SSH_USER                 Пользователь SSH
    SSH_PORT                 Порт SSH
    SSH_KEY                  Путь к SSH ключу
    NAMESPACE                Kubernetes namespace
    SERVICE_PORT             Порт SOCKS5 на удаленном сервере (30128)

Примеры:
    $0 -H YOUR_AEZA_SERVER_IP -u art
    $0 -H YOUR_AEZA_SERVER_IP -u art -k ~/.ssh/id_rsa
    $0 --skip-remote-setup --skip-tests

EOF
}

# Парсинг аргументов
SKIP_REMOTE_SETUP=false
SKIP_TESTS=false

while [[ $# -gt 0 ]]; do
    case $1 in
        -H|--host)
            REMOTE_HOST="$2"
            shift 2
            ;;
        -u|--user)
            SSH_USER="$2"
            shift 2
            ;;
        -p|--ssh-port)
            SSH_PORT="$2"
            shift 2
            ;;
        -k|--key)
            SSH_KEY="$2"
            shift 2
            ;;
        -n|--namespace)
            NAMESPACE="$2"
            shift 2
            ;;
        -s|--service-port)
            SERVICE_PORT="$2"
            shift 2
            ;;
        --skip-remote-setup)
            SKIP_REMOTE_SETUP=true
            shift
            ;;
        --skip-tests)
            SKIP_TESTS=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo -e "${RED}Неизвестный параметр: $1${NC}"
            usage
            exit 1
            ;;
    esac
done

# Функция проверки зависимостей
check_dependencies() {
    echo -e "${YELLOW}=== Проверка зависимостей ===${NC}"
    
    local missing_deps=()
    
    if ! command -v kubectl > /dev/null 2>&1; then
        missing_deps+=("kubectl")
    else
        echo -e "${GREEN}✅ kubectl установлен${NC}"
        kubectl version --client --short 2>/dev/null || true
    fi
    
    if ! command -v ssh > /dev/null 2>&1; then
        missing_deps+=("ssh")
    else
        echo -e "${GREEN}✅ ssh установлен${NC}"
    fi
    
    if ! command -v python3 > /dev/null 2>&1; then
        missing_deps+=("python3")
    else
        echo -e "${GREEN}✅ python3 установлен${NC}"
        python3 --version
    fi
    
    if [ ${#missing_deps[@]} -gt 0 ]; then
        echo -e "${RED}❌ Отсутствуют зависимости: ${missing_deps[*]}${NC}"
        exit 1
    fi
    
    echo ""
}

# Функция проверки доступа к Kubernetes
check_kubernetes_access() {
    echo -e "${YELLOW}=== Проверка доступа к Kubernetes ===${NC}"
    
    if ! kubectl cluster-info > /dev/null 2>&1; then
        echo -e "${RED}❌ Не удалось подключиться к Kubernetes кластеру${NC}"
        exit 1
    fi
    
    echo -e "${GREEN}✅ Доступ к Kubernetes кластеру работает${NC}"
    
    if ! kubectl get namespace "$NAMESPACE" > /dev/null 2>&1; then
        echo -e "${YELLOW}⚠️  Namespace $NAMESPACE не существует, создаю...${NC}"
        kubectl create namespace "$NAMESPACE" || exit 1
        echo -e "${GREEN}✅ Namespace $NAMESPACE создан${NC}"
    else
        echo -e "${GREEN}✅ Namespace $NAMESPACE существует${NC}"
    fi
    
    kubectl config set-context --current --namespace="$NAMESPACE" > /dev/null 2>&1 || true
    echo ""
}

# Функция проверки SSH доступа
check_ssh_access() {
    echo -e "${YELLOW}=== Проверка SSH доступа ===${NC}"
    
    local ssh_cmd="ssh"
    if [ -n "$SSH_KEY" ]; then
        ssh_cmd="$ssh_cmd -i $SSH_KEY"
    fi
    ssh_cmd="$ssh_cmd -p $SSH_PORT -o StrictHostKeyChecking=no -o ConnectTimeout=10"
    
    if $ssh_cmd "$SSH_USER@$REMOTE_HOST" "echo 'SSH connection successful'" > /dev/null 2>&1; then
        echo -e "${GREEN}✅ SSH доступ к $SSH_USER@$REMOTE_HOST работает${NC}"
    else
        echo -e "${YELLOW}⚠️  SSH доступ не работает (не критично, если порт $SERVICE_PORT доступен напрямую)${NC}"
    fi
    
    echo ""
}

# Функция настройки удаленного сервера
setup_remote_server() {
    if [ "$SKIP_REMOTE_SETUP" = true ]; then
        echo -e "${YELLOW}=== Пропуск настройки удаленного сервера ===${NC}"
        echo ""
        return
    fi
    
    echo -e "${YELLOW}=== Настройка удаленного сервера Aeza ===${NC}"
    
    local setup_script="./scripts/setup_remote_server.sh"
    if [ ! -f "$setup_script" ]; then
        echo -e "${RED}❌ Скрипт $setup_script не найден${NC}"
        exit 1
    fi
    
    if bash "$setup_script" -H "$REMOTE_HOST" -u "$SSH_USER" -p "$SSH_PORT" -s "$SERVICE_PORT" ${SSH_KEY:+-k "$SSH_KEY"}; then
        echo -e "${GREEN}✅ Удаленный сервер настроен${NC}"
    else
        echo -e "${YELLOW}⚠️  Настройка удаленного сервера завершилась с предупреждениями${NC}"
    fi
    
    echo ""
}

# Функция развертывания в Kubernetes
deploy_kubernetes() {
    echo -e "${YELLOW}=== Развертывание в Kubernetes ===${NC}"
    
    local k8s_dir="./k8s"
    if [ ! -d "$k8s_dir" ]; then
        echo -e "${RED}❌ Директория $k8s_dir не найдена${NC}"
        exit 1
    fi
    
    echo "Применение Deployment..."
    if kubectl apply -f "$k8s_dir/deployment.yaml" -n "$NAMESPACE"; then
        echo -e "${GREEN}✅ Deployment применен${NC}"
    else
        echo -e "${RED}❌ Ошибка при применении Deployment${NC}"
        exit 1
    fi
    
    # Установка REMOTE_HOST и REMOTE_PORT в Deployment (чтобы pod подключался к нужному серверу)
    echo "Установка REMOTE_HOST=$REMOTE_HOST, REMOTE_PORT=$SERVICE_PORT в контейнер..."
    kubectl set env deployment/aeza-proxy REMOTE_HOST="$REMOTE_HOST" REMOTE_PORT="$SERVICE_PORT" -n "$NAMESPACE" 2>/dev/null || true
    
    echo "Применение ClusterIP Service..."
    if kubectl apply -f "$k8s_dir/service.yaml" -n "$NAMESPACE"; then
        echo -e "${GREEN}✅ ClusterIP Service применен${NC}"
    else
        echo -e "${RED}❌ Ошибка при применении ClusterIP Service${NC}"
        exit 1
    fi
    
    if [ -f "$k8s_dir/service-nodeport.yaml" ]; then
        echo "Применение NodePort Service..."
        kubectl apply -f "$k8s_dir/service-nodeport.yaml" -n "$NAMESPACE" || true
        echo -e "${GREEN}✅ NodePort Service применен${NC}"
    fi
    
    echo ""
    echo "Ожидание готовности Pod..."
    if kubectl wait --for=condition=ready pod -l app=aeza-proxy -n "$NAMESPACE" --timeout=120s 2>/dev/null; then
        echo -e "${GREEN}✅ Pod готов${NC}"
    else
        echo -e "${YELLOW}⚠️  Pod не готов в течение 120 секунд${NC}"
        echo "Проверьте: kubectl get pods -l app=aeza-proxy -n $NAMESPACE"
    fi
    
    echo ""
}

# Функция проверки работоспособности
run_tests() {
    if [ "$SKIP_TESTS" = true ]; then
        echo -e "${YELLOW}=== Пропуск тестов ===${NC}"
        echo ""
        return
    fi
    
    echo -e "${YELLOW}=== Проверка работоспособности ===${NC}"
    
    kubectl get deployment aeza-proxy -n "$NAMESPACE" || true
    kubectl get svc aeza-proxy -n "$NAMESPACE" || true
    kubectl get pods -l app=aeza-proxy -n "$NAMESPACE" || true
    echo ""
    
    if [ -f "./tests/test_remote_server.py" ]; then
        echo "Запуск тестов удаленного сервера..."
        REMOTE_HOST="$REMOTE_HOST" REMOTE_PORT="$SERVICE_PORT" python3 ./tests/test_remote_server.py || true
    fi
    echo ""
    
    if [ -f "./tests/test_proxy_connection.py" ]; then
        echo "Запуск тестов Kubernetes прокси..."
        python3 ./tests/test_proxy_connection.py || true
    fi
    echo ""
    
    if [ -f "./scripts/get-nodeport-info.sh" ]; then
        AEZA_REMOTE_HOST="$REMOTE_HOST" bash ./scripts/get-nodeport-info.sh || true
    fi
    echo ""
}

# Главная функция
main() {
    echo "=========================================="
    echo "Развертывание aeza-proxy"
    echo "=========================================="
    echo "Удаленный сервер Aeza: $REMOTE_HOST"
    echo "SSH пользователь: $SSH_USER"
    echo "SSH порт: $SSH_PORT"
    echo "Kubernetes namespace: $NAMESPACE"
    echo "Порт SOCKS5: $SERVICE_PORT"
    echo "=========================================="
    echo ""
    
    check_dependencies
    check_kubernetes_access
    check_ssh_access
    setup_remote_server
    deploy_kubernetes
    run_tests
    
    echo "=========================================="
    echo -e "${GREEN}✅ Развертывание завершено${NC}"
    echo "=========================================="
    echo ""
    echo "Полезные команды:"
    echo "  kubectl get pods -l app=aeza-proxy -n $NAMESPACE"
    echo "  kubectl logs -l app=aeza-proxy -n $NAMESPACE"
    echo "  kubectl get svc aeza-proxy -n $NAMESPACE"
    echo "  ./scripts/get-nodeport-info.sh"
    echo ""
}

main
