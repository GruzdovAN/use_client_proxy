#!/bin/bash
# Скрипт для получения информации о NodePort Service aeza-proxy
# Улучшенная версия с диагностикой причин недоступности прокси

NAMESPACE="${NAMESPACE:-mllab}"

# REMOTE_HOST и REMOTE_PORT для проверки (должны совпадать с k8s/deployment.yaml)
REMOTE_HOST="${AEZA_REMOTE_HOST:-}"
REMOTE_PORT="${AEZA_REMOTE_PORT:-30128}"

echo "=== Информация о NodePort Service (aeza-proxy) ==="
echo ""

# Проверка существования Service
if ! kubectl get service aeza-proxy-nodeport -n "$NAMESPACE" > /dev/null 2>&1; then
    echo "❌ NodePort Service не найден"
    echo "Создайте его командой:"
    echo "  kubectl apply -f k8s/service-nodeport.yaml"
    exit 1
fi

# Получаем информацию о Service
NODE_PORT_SOCKS5=$(kubectl get service aeza-proxy-nodeport -n "$NAMESPACE" -o jsonpath='{.spec.ports[?(@.name=="socks5")].nodePort}')

# Получаем информацию о pod'е
POD_NAME=$(kubectl get pod -l app=aeza-proxy -n "$NAMESPACE" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [ -z "$POD_NAME" ]; then
    echo "❌ Pod aeza-proxy не найден"
    exit 1
fi

POD_STATUS=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null)
POD_RESTARTS=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" -o jsonpath='{.status.containerStatuses[0].restartCount}' 2>/dev/null)
POD_READY=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)

POD_NODE=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" -o jsonpath='{.spec.nodeName}' 2>/dev/null)
if [ -z "$POD_NODE" ]; then
    echo "❌ Не удалось получить ноду pod'а"
    exit 1
fi

NODE_IP=$(kubectl get node $POD_NODE -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null)
if [ -z "$NODE_IP" ]; then
    echo "❌ Не удалось получить IP ноды"
    exit 1
fi

# Проверка endpoints
ENDPOINTS=$(kubectl get endpoints aeza-proxy-nodeport -n "$NAMESPACE" -o jsonpath='{.subsets[0].addresses[0].ip}' 2>/dev/null || echo "")
if [ -n "$ENDPOINTS" ]; then
    ENDPOINTS_COUNT=$(kubectl get endpoints aeza-proxy-nodeport -n "$NAMESPACE" -o jsonpath='{.subsets[0].addresses[*].ip}' 2>/dev/null | tr ' ' '\n' | grep -v '^$' | wc -l)
else
    ENDPOINTS_COUNT=0
fi

echo "=== Состояние компонентов ==="
echo ""
echo "✅ NodePort Service: aeza-proxy-nodeport"
echo "✅ Pod: $POD_NAME"
echo "   Статус: $POD_STATUS"
echo "   Ready: $POD_READY"
echo "   Рестартов: $POD_RESTARTS"
echo "✅ Нода: $POD_NODE"
echo "✅ IP ноды: $NODE_IP"
if [ -n "$ENDPOINTS" ]; then
    echo "✅ Endpoints: $ENDPOINTS_COUNT активных"
else
    echo "⚠️  Endpoints: не найдены"
fi
echo ""
echo "=== Адреса для подключения ==="
echo ""
echo "SOCKS5 прокси (без auth, если нужен — см. docs/PROXY_AEZA_SERVER.md):"
echo "  socks5://$NODE_IP:$NODE_PORT_SOCKS5"
echo ""
echo "С аутентификацией (proxy:TOKEN — подставьте свой токен):"
echo "  socks5://proxy:TOKEN@$NODE_IP:$NODE_PORT_SOCKS5"
echo ""
echo "=== Использование ==="
echo ""
echo "Для переменных окружения:"
echo "  export http_proxy=socks5://proxy:TOKEN@$NODE_IP:$NODE_PORT_SOCKS5"
echo "  export https_proxy=socks5://proxy:TOKEN@$NODE_IP:$NODE_PORT_SOCKS5"
echo ""
echo "Для curl (прямо на Aeza 213.176.65.227:30128 или через этот NodePort):"
echo "  curl --socks5-hostname \"proxy:TOKEN@$NODE_IP:$NODE_PORT_SOCKS5\" -s https://ipinfo.io/"
echo ""
echo "Для Python с httpx-socks:"
echo "  transport = SyncProxyTransport.from_url('socks5://proxy:TOKEN@$NODE_IP:$NODE_PORT_SOCKS5')"
echo ""
echo "=== Диагностика подключений ==="
echo ""

# Проверка доступности удаленного сервера из pod'а (если задан REMOTE_HOST)
REMOTE_AVAILABLE=false
if [ -n "$REMOTE_HOST" ]; then
    echo "Проверка доступности удаленного сервера Aeza ($REMOTE_HOST:$REMOTE_PORT) из pod'а..."
    REMOTE_CHECK=$(kubectl exec "$POD_NAME" -n "$NAMESPACE" -- sh -c "timeout 3 nc -zv $REMOTE_HOST $REMOTE_PORT 2>&1" 2>/dev/null || echo "timeout")
    if echo "$REMOTE_CHECK" | grep -q "open\|succeeded"; then
        echo "✅ Удаленный сервер доступен из pod'а"
        REMOTE_AVAILABLE=true
    else
        echo "⚠️  Удаленный сервер недоступен или не отвечает из pod'а"
        REMOTE_AVAILABLE=false
    fi
else
    echo "Переменная AEZA_REMOTE_HOST не задана — проверка удаленного сервера пропущена"
fi

# Проверка последних ошибок в логах
echo ""
echo "Проверка последних ошибок в логах pod'а..."
RECENT_ERRORS=$(kubectl logs "$POD_NAME" -n "$NAMESPACE" --tail=10 2>/dev/null | grep -i "timeout\|error\|failed" | wc -l)
if [ "$RECENT_ERRORS" -gt 0 ]; then
    echo "⚠️  Обнаружено ошибок в последних 10 строках логов: $RECENT_ERRORS"
    echo "   Проверьте логи: kubectl logs $POD_NAME -n $NAMESPACE --tail=20"
else
    echo "✅ Критических ошибок в последних логах не обнаружено"
fi

echo ""
echo "=== Проверка доступности прокси ==="
echo ""

# Проверка SOCKS5
SOCKS5_STATUS="unknown"
if timeout 5 curl -s --proxy socks5://$NODE_IP:$NODE_PORT_SOCKS5 --max-time 3 --connect-timeout 2 --head http://www.example.com > /dev/null 2>&1; then
    echo "✅ SOCKS5 прокси доступен и работает"
    SOCKS5_STATUS="ok"
else
    SOCKS5_STATUS="failed"
    if [ -n "$REMOTE_HOST" ] && [ "$REMOTE_AVAILABLE" = false ]; then
        echo "❌ SOCKS5 прокси недоступен: удаленный сервер Aeza не отвечает"
    elif [ "$POD_READY" != "True" ]; then
        echo "❌ SOCKS5 прокси недоступен: pod не готов (Ready: $POD_READY)"
    elif [ -z "$ENDPOINTS" ]; then
        echo "❌ SOCKS5 прокси недоступен: endpoints не настроены"
    else
        echo "⚠️  SOCKS5 прокси недоступен (может потребоваться время для применения)"
    fi
fi

# Рекомендации по устранению проблем
if [ "$SOCKS5_STATUS" = "failed" ]; then
    echo ""
    echo "=== Рекомендации по устранению проблем ==="
    echo ""
    if [ -n "$REMOTE_HOST" ] && [ "$REMOTE_AVAILABLE" = false ]; then
        echo "1. Проверьте доступность удаленного сервера Aeza:"
        echo "   kubectl exec $POD_NAME -n $NAMESPACE -- nc -zv $REMOTE_HOST $REMOTE_PORT"
        echo ""
        echo "2. Убедитесь, что в k8s/deployment.yaml указан правильный REMOTE_HOST"
    fi
    if [ "$POD_READY" != "True" ]; then
        echo "1. Проверьте состояние pod'а:"
        echo "   kubectl describe pod $POD_NAME -n $NAMESPACE"
    fi
    if [ -z "$ENDPOINTS" ]; then
        echo "1. Проверьте endpoints Service:"
        echo "   kubectl get endpoints aeza-proxy-nodeport -n $NAMESPACE"
    fi
fi

echo ""
echo "=== Преимущества NodePort ==="
echo "✅ Прямой доступ к pod, минуя Kubernetes API Server"
echo "✅ Нет проблем с таймаутами port-forward"
echo "✅ Стабильное соединение без переподключений"
echo "✅ Можно использовать из любой машины с доступом к сети кластера"
