# SOCKS5-прокси на Aeza

Документация по прокси, развёрнутому **на стороне сервера Aeza**, и настройке использования **с этого ПК**.

Forward-прокси для выхода в интернет: клиенты подключаются к серверу Aeza по SOCKS5 (порт 30128) с аутентификацией по логину и токену.

---

## Конфигурация прокси на Aeza

| Параметр | Значение |
|----------|----------|
| Внешний IP сервера | 213.176.65.227 (или свой; на сервере: `curl -s ifconfig.me`) |
| Порт | **30128** |
| Протокол | **SOCKS5** |
| URL прокси | `socks5://proxy:TOKEN@213.176.65.227:30128` |
| Логин | `proxy` (или из `/root/.envs/.proxy.env` на сервере: `PROXY_USER`) |
| Токен (пароль) | из `/root/.envs/.proxy.env` на сервере (`PROXY_TOKEN`) — **не коммитить** |

---

## Настройка использования на этом ПК

### Переменные окружения

Подставьте свой токен (логин обычно `proxy`):

```bash
export PROXY_USER=proxy
export PROXY_TOKEN=ВАШ_ТОКЕН
export PROXY_SERVER_IP=213.176.65.227

export http_proxy="socks5://${PROXY_USER}:${PROXY_TOKEN}@${PROXY_SERVER_IP}:30128"
export https_proxy="socks5://${PROXY_USER}:${PROXY_TOKEN}@${PROXY_SERVER_IP}:30128"
```

Токен не хранить в репозитории; при необходимости подставлять при запуске или из защищённого файла.

### Проверка доступа (curl)

Рекомендуемый вариант — `--socks5-hostname` (резолвит DNS на стороне прокси):

```bash
curl --socks5-hostname "proxy:ВАШ_ТОКЕН@213.176.65.227:30128" -s --connect-timeout 10 https://ipinfo.io/
```

С переменными:

```bash
curl --socks5-hostname "${PROXY_USER}:${PROXY_TOKEN}@${PROXY_SERVER_IP}:30128" -s --connect-timeout 10 https://ipinfo.io/
```

Вариант через `--proxy`:

```bash
curl --proxy "socks5://proxy:ВАШ_ТОКЕН@213.176.65.227:30128" -s --connect-timeout 10 https://ifconfig.me
```

### Внешний IP и геолокация через прокси

```bash
# Внешний IP
curl --socks5-hostname "proxy:ТОКЕН@213.176.65.227:30128" -s --connect-timeout 10 https://ifconfig.me

# Город, страна, координаты
curl -s --socks5-hostname "proxy:ТОКЕН@213.176.65.227:30128" "https://ipapi.co/json/" | jq -r '"\(.city), \(.region), \(.country_name) — \(.latitude), \(.longitude)"'
```

Без jq: `curl -s --socks5-hostname "proxy:ТОКЕН@213.176.65.227:30128" "https://ipapi.co/json/"`. Другие сервисы: `https://ipinfo.io`, `https://ifconfig.me/all`.

### Прокси в браузере или в системе

- Тип: **SOCKS5**, хост: **213.176.65.227**, порт: **30128**.
- Аутентификация: логин `proxy`, пароль — токен из `.proxy.env`.

Формат URL для приложений:  
`socks5://proxy:ВАШ_ТОКЕН@213.176.65.227:30128`

---

## Использование через прокси в кластере (aeza-proxy)

Если развёрнут сервис aeza-proxy в Kubernetes (форвард на Aeza:30128), с хоста можно ходить через NodePort (см. `./scripts/get-nodeport-info.sh`). Тогда в URL подставляется IP ноды и порт NodePort (31081), а не 213.176.65.227:30128; логин и токен те же: `proxy:TOKEN`.

---

## Безопасность

- Токен и логин не коммитить.
- По возможности не хранить токен в открытом виде в `~/.bashrc`; использовать переменные при запуске или файл с ограниченными правами.
- На сервере Aeza открывать только нужные порты (SSH, 30128); при возможности ограничить 30128 по IP.

---

## Полезные команды (на этом ПК)

```bash
# Внешний IP без прокси
curl -s ifconfig.me

# Внешний IP через SOCKS5 на Aeza
curl --socks5-hostname "proxy:ТОКЕН@213.176.65.227:30128" -s --connect-timeout 10 https://ifconfig.me
```

Узнать внешний IP сервера Aeza: на сервере выполнить `curl -s ifconfig.me`.
