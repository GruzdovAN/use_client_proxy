# Рекомендации по корректному закрытию соединений с прокси

При использовании aeza-proxy (и любого SOCKS5/HTTP прокси) важно корректно управлять соединениями, чтобы избежать утечек и зависаний.

## Общие принципы

1. **Всегда используйте таймауты** — предотвращают зависание соединений.
2. **Закрывайте соединения явно** — через context manager или явный `.close()`.
3. **Ограничивайте connection pool** — задавайте `max_connections` и `max_keepalive_connections`.

## Python

### httpx.Client с прокси (рекомендуется)

```python
import httpx
import os

proxy = os.getenv('AEZA_PROXY_URL', 'socks5://aeza-proxy:1080')

# С таймаутами и лимитами
http_client = httpx.Client(
    proxy=proxy,
    timeout=httpx.Timeout(30.0, connect=10.0, read=30.0, write=30.0),
    limits=httpx.Limits(max_keepalive_connections=5, max_connections=10)
)

try:
    response = http_client.get('https://api.example.com')
finally:
    http_client.close()
```

### Context manager

```python
with httpx.Client(
    proxy='socks5://aeza-proxy:1080',
    timeout=httpx.Timeout(30.0, connect=10.0),
    limits=httpx.Limits(max_keepalive_connections=5, max_connections=10)
) as client:
    response = client.get('https://api.example.com')
```

### OpenAI с прокси

```python
import httpx
from openai import OpenAI

proxy = 'socks5://aeza-proxy:1080'
http_client = httpx.Client(
    proxy=proxy,
    timeout=httpx.Timeout(30.0, connect=10.0),
    limits=httpx.Limits(max_keepalive_connections=5, max_connections=10)
)
client = OpenAI(api_key=api_key, http_client=http_client)
try:
    response = client.chat.completions.create(...)
finally:
    client.close()
```

## Настройки в Kubernetes (aeza-proxy)

В `k8s/deployment.yaml` уже заданы параметры TCP keepalive (keepidle=60, keepintvl=30, keepcnt=3), чтобы неактивные соединения быстрее закрывались и не накапливались в CLOSE-WAIT.

## Частые ошибки

- **Не закрывать клиент** — соединения остаются открытыми.
- **Без таймаутов** — запросы могут висеть бесконечно.
- **Без limits** — слишком много одновременных соединений к прокси.

Подробнее общие рекомендации по прокси и закрытию соединений см. в проекте [contabo-proxy](../contabo-proxy/PROXY_CONNECTION_BEST_PRACTICES.md) (если доступен).
