# Руководство по переносу aeza-proxy на другой ПК

Описание переноса проекта `aeza-proxy` на новый компьютер.

## Требования

- **kubectl** — клиент Kubernetes (1.20+), настроенный доступ к кластеру
- **SSH** — для доступа к удаленному серверу Aeza (опционально)
- **Python 3** (3.6+) — для тестов, без внешних зависимостей

## Подготовка

### Конфигурация

Перед переносом зафиксируйте:

- **IP или hostname сервера Aeza** — для `REMOTE_HOST`
- **Порт SOCKS5 на Aeza** — по умолчанию 1080
- **SSH пользователь и порт** — если будете использовать setup_remote_server.sh
- **Kubernetes namespace** — по умолчанию `mllab`
- **Путь к SSH ключу** — при необходимости

## Развертывание на новом ПК

### Автоматическое (рекомендуется)

```bash
cd aeza-proxy
./deploy.sh -H YOUR_AEZA_SERVER_IP -u art -k ~/.ssh/id_rsa -n mllab
```

Опции:

- `-H, --host` — IP или hostname сервера Aeza (обязательно указать свой)
- `-u, --user` — пользователь SSH
- `-p, --ssh-port` — порт SSH
- `-k, --key` — путь к SSH ключу
- `-n, --namespace` — namespace в Kubernetes
- `-s, --service-port` — порт SOCKS5 на удаленном сервере (по умолчанию 1080)
- `--skip-remote-setup` — не запускать настройку удаленного сервера
- `--skip-tests` — не запускать тесты после деплоя

### Ручное

1. Проверка доступа:
   ```bash
   kubectl cluster-info
   kubectl create namespace mllab
   kubectl config set-context --current --namespace=mllab
   ```

2. В `k8s/deployment.yaml` задайте `REMOTE_HOST` и при необходимости `REMOTE_PORT`.

3. Настройка удаленного сервера (если нужна):
   ```bash
   ./scripts/setup_remote_server.sh -H YOUR_AEZA_SERVER_IP -u art -k ~/.ssh/id_rsa -s 1080
   ```

4. Применение манифестов:
   ```bash
   kubectl apply -f k8s/deployment.yaml -n mllab
   kubectl apply -f k8s/service.yaml -n mllab
   kubectl apply -f k8s/service-nodeport.yaml -n mllab
   ```

5. Проверка:
   ```bash
   kubectl get pods -l app=aeza-proxy -n mllab
   kubectl get svc aeza-proxy aeza-proxy-nodeport -n mllab
   REMOTE_HOST=YOUR_AEZA_SERVER_IP python3 tests/test_remote_server.py
   python3 tests/test_proxy_connection.py
   ./scripts/get-nodeport-info.sh
   ```

## Устранение неполадок

- **kubectl не подключается к кластеру** — проверьте `kubectl config view` и `kubectl config current-context`.
- **SSH не работает** — проверьте ключи и доступность хоста; для работы прокси достаточно доступности порта 1080.
- **Pod не стартует** — `kubectl describe pod -l app=aeza-proxy -n mllab`, проверьте образ и переменные REMOTE_HOST/REMOTE_PORT.
- **Прокси не выходит на Aeza** — убедитесь, что с нод кластера доступен YOUR_AEZA_SERVER_IP:1080; проверьте логи пода и тест удаленного сервера.

## Переменные окружения для deploy.sh

```bash
export REMOTE_HOST=YOUR_AEZA_SERVER_IP
export SSH_USER=art
export SSH_PORT=22
export SSH_KEY=~/.ssh/id_rsa
export NAMESPACE=mllab
export SERVICE_PORT=1080
./deploy.sh
```

## Полезные команды

```bash
kubectl get all -l app=aeza-proxy -n mllab
kubectl logs -f -l app=aeza-proxy -n mllab
kubectl delete deployment,service aeza-proxy aeza-proxy-nodeport -n mllab
kubectl rollout restart deployment aeza-proxy -n mllab
```
