# Aeza Proxy

Kubernetes сервис-прокси для доступа к удаленному SOCKS5-прокси на сервере Aeza из кластера.

## Описание

Проект предоставляет решение для проксирования TCP трафика к внешнему SOCKS5-прокси (Aeza) через Kubernetes Service.

Используется контейнер `alpine/socat` для создания TCP-прокси между кластером и удаленным сервером Aeza (SOCKS5 на порту **30128**). **Использование SOCKS5 на Aeza с этого ПК** — см. [docs/PROXY_AEZA_SERVER.md](docs/PROXY_AEZA_SERVER.md) (порт 30128, аутентификация proxy:TOKEN).

## Структура проекта

```
aeza-proxy/
├── README.md                          # Этот файл
├── MIGRATION.md                       # Руководство по переносу на другой ПК
├── PROXY_CONNECTION_BEST_PRACTICES.md # Рекомендации по корректному закрытию соединений
├── deploy.sh                          # Скрипт автоматического развертывания
├── k8s/
│   ├── deployment.yaml                # Deployment для прокси-контейнера
│   ├── service.yaml                   # ClusterIP Service
│   └── service-nodeport.yaml          # NodePort Service (опционально)
├── scripts/
│   ├── setup_remote_server.sh         # Настройка удаленного сервера Aeza через SSH
│   └── get-nodeport-info.sh           # Информация о NodePort Service
└── tests/
    ├── test_proxy_connection.py       # Тесты подключения к прокси
    └── test_remote_server.py          # Тесты проверки удаленного сервера
```

## Требования

- Kubernetes кластер с доступом через `kubectl`
- Удаленный сервер Aeza с SOCKS5 прокси на порту 30128
- SSH доступ к удаленному серверу (для настройки, опционально)

## Быстрый старт

### Автоматическое развертывание (рекомендуется)

Укажите IP вашего сервера Aeza и запустите:

```bash
./deploy.sh -H YOUR_AEZA_SERVER_IP -u art
```

С ключом SSH:

```bash
./deploy.sh -H YOUR_AEZA_SERVER_IP -u art -k ~/.ssh/id_rsa
```

Скрипт проверит зависимости, при необходимости настроит удаленный сервер и развернет прокси в Kubernetes. Подробнее: [MIGRATION.md](MIGRATION.md).

### Ручное развертывание

#### 1. Укажите адрес сервера Aeza

В `k8s/deployment.yaml` задайте переменные окружения контейнера:

```yaml
env:
- name: REMOTE_HOST
  value: "YOUR_AEZA_SERVER_IP"  # IP или hostname сервера Aeza
- name: REMOTE_PORT
  value: "30128"
```

Или при применении через deploy.sh будет установлено из `-H` и `-s`.

#### 2. Настройка удаленного сервера (опционально)

На сервере Aeza должен быть запущен SOCKS5 прокси на порту 30128, порт открыт в firewall.

Для проверки и настройки firewall через SSH:

```bash
./scripts/setup_remote_server.sh -H YOUR_AEZA_SERVER_IP -u art
```

**Параметры скрипта:**
- `-H, --host` — IP или hostname удаленного сервера (обязательно)
- `-u, --user` — пользователь SSH (по умолчанию: root)
- `-p, --port` — порт SSH (по умолчанию: 22)
- `-s, --service-port` — порт SOCKS5 на удаленном сервере (по умолчанию: 30128)
- `-k, --key` — путь к SSH приватному ключу

#### 3. Развертывание в Kubernetes

```bash
kubectl apply -f k8s/deployment.yaml -n mllab
kubectl apply -f k8s/service.yaml -n mllab
```

Для прямого доступа с хоста (NodePort):

```bash
kubectl apply -f k8s/service-nodeport.yaml -n mllab
```

Проверка:

```bash
kubectl get pods -l app=aeza-proxy -n mllab
kubectl get svc aeza-proxy -n mllab
kubectl get svc aeza-proxy-nodeport -n mllab
```

### 4. Использование

#### Аутентификация по токену на стороне Aeza

Если на сервере Aeza включена авторизация (токен или логин/пароль), **учётные данные задаются на стороне клиента** — в URL прокси при подключении. Прокси в кластере (socat) только пробрасывает TCP; SOCKS5-рукопожатие и токен отправляет ваше приложение на сервер Aeza.

Формат URL с учётными данными:

- **Токен как пароль:** `socks5://:YOUR_TOKEN@aeza-proxy:1080`
- **Логин + токен:** `socks5://username:YOUR_TOKEN@aeza-proxy:1080`

Токен не должен храниться в манифестах в открытом виде. Рекомендуется:

- передавать URL прокси через переменную окружения (значение подставляется при запуске из Secret или CI);
- либо собирать URL в коде приложения из `AEZA_PROXY_TOKEN` / `AEZA_PROXY_USER` и т.п.

Пример хранения в Kubernetes и использования в Pod см. в разделе [Токен в Kubernetes](#токен-в-kubernetes). Готовый пример на Python (токен из env): [examples/use_proxy_with_token.py](examples/use_proxy_with_token.py).

#### NodePort (рекомендуется для доступа с хоста)

```bash
./scripts/get-nodeport-info.sh
```

Будет выведен адрес вида `socks5://NODE_IP:31081`. Без токена:

```bash
export http_proxy=socks5://NODE_IP:31081
export https_proxy=socks5://NODE_IP:31081
```

С токеном (если Aeza требует авторизацию):

```bash
export http_proxy="socks5://:YOUR_TOKEN@NODE_IP:31081"
export https_proxy="socks5://:YOUR_TOKEN@NODE_IP:31081"
```

#### ClusterIP (внутри кластера)

Из Pod в том же namespace: `aeza-proxy:1080`. Из другого namespace: `aeza-proxy.mllab.svc.cluster.local:1080`.

**Пример (Python) без токена:**

```python
import requests

proxies = {
    'http': 'socks5://aeza-proxy:1080',
    'https': 'socks5://aeza-proxy:1080'
}
response = requests.get('https://api.example.com', proxies=proxies)
```

**Пример (Python) с токеном:**

```python
import os
import requests

# Токен из переменной окружения (или из K8s Secret)
token = os.environ.get("AEZA_PROXY_TOKEN", "")
proxy_url = f"socks5://:{token}@aeza-proxy:1080" if token else "socks5://aeza-proxy:1080"
proxies = {"http": proxy_url, "https": proxy_url}
response = requests.get('https://api.example.com', proxies=proxies)
```

Для `requests` нужен пакет `requests[socks]` или `PySocks`. Для httpx: `httpx[socks]`.

Или через переменные окружения в Pod:

```bash
export http_proxy="socks5://:YOUR_TOKEN@aeza-proxy:1080"
export https_proxy="socks5://:YOUR_TOKEN@aeza-proxy:1080"
```

#### Токен в Kubernetes

Создайте Secret с токеном и подставьте его в приложение через env:

```bash
kubectl create secret generic aeza-proxy-auth -n mllab \
  --from-literal=token=YOUR_AEZA_TOKEN
```

В Deployment приложения, которое ходит через прокси:

```yaml
env:
- name: AEZA_PROXY_TOKEN
  valueFrom:
    secretKeyRef:
      name: aeza-proxy-auth
      key: token
- name: http_proxy
  value: "socks5://aeza-proxy:1080"   # без токена в URL — токен приложение подставит само
- name: https_proxy
  value: "socks5://aeza-proxy:1080"
```

Если клиент поддерживает только proxy URL с логином/паролем, собирайте URL в init-скрипте или в коде из `AEZA_PROXY_TOKEN`.

**curl с токеном:**

```bash
curl --proxy "socks5://:YOUR_TOKEN@NODE_IP:31081" https://api.example.com
# или из кластера
curl --proxy "socks5://:YOUR_TOKEN@aeza-proxy:1080" https://api.example.com
```

## Тестирование

### Удаленный сервер Aeza

```bash
REMOTE_HOST=YOUR_AEZA_SERVER_IP python3 tests/test_remote_server.py
```

### Прокси в Kubernetes

```bash
python3 tests/test_proxy_connection.py
```

Требуются настроенный `kubectl` и доступ к кластеру.

## Конфигурация

### Изменение целевого сервера

В `k8s/deployment.yaml` измените переменные окружения:

```yaml
env:
- name: REMOTE_HOST
  value: "НОВЫЙ_IP_ИЛИ_HOSTNAME"
- name: REMOTE_PORT
  value: "30128"
```

Либо при деплое передайте хост в deploy.sh: `./deploy.sh -H НОВЫЙ_IP`.

### Порт NodePort

По умолчанию SOCKS5 доступен на NodePort **31081** (отличается от contabo-proxy 31080). Изменить можно в `k8s/service-nodeport.yaml` (поле `nodePort`).

### Ресурсы

В `k8s/deployment.yaml` в секции `resources` заданы запросы и лимиты (по умолчанию минимальные). При необходимости измените их.

## Мониторинг

```bash
kubectl logs -l app=aeza-proxy -n mllab
kubectl describe pod -l app=aeza-proxy -n mllab
```

Проверка подключения из кластера:

```bash
kubectl run -it --rm debug --image=busybox --restart=Never -n mllab -- nc aeza-proxy 1080
```

Через NodePort:

```bash
./scripts/get-nodeport-info.sh
```

## Устранение неполадок

- **Прокси не подключается к Aeza** — проверьте `REMOTE_HOST` и доступность порта 30128 на сервере Aeza: `REMOTE_HOST=IP REMOTE_PORT=30128 python3 tests/test_remote_server.py`. Проверьте логи: `kubectl logs -l app=aeza-proxy -n mllab`.
- **Pod не запускается** — `kubectl describe pod -l app=aeza-proxy -n mllab`, проверьте образ и события.
- **Service недоступен** — убедитесь, что Pod в состоянии Ready: `kubectl get pods -l app=aeza-proxy -n mllab`, проверьте `kubectl get endpoints aeza-proxy -n mllab`.

## Безопасность

- Прокси работает с минимальными привилегиями (`runAsNonRoot: true`).
- Используется TCP keepalive для стабильности соединений.
- Рекомендуется ограничить доступ к Service через NetworkPolicy при необходимости.

## Рекомендации по использованию прокси

Для корректного закрытия соединений и предотвращения утечек ресурсов см. [PROXY_CONNECTION_BEST_PRACTICES.md](PROXY_CONNECTION_BEST_PRACTICES.md).

## Лицензия

Проект создан для внутреннего использования.
