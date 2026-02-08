#!/usr/bin/env python3
"""
Пример использования aeza-proxy с аутентификацией по токену.

Токен задаётся через переменные окружения:
  AEZA_PROXY_TOKEN  — токен (или пароль) для SOCKS5
  AEZA_PROXY_USER   — опционально, имя пользователя (если пусто — только токен в пароле)
  AEZA_PROXY_HOST   — хост прокси (по умолчанию aeza-proxy для работы из Pod в кластере)
  AEZA_PROXY_PORT   — порт (по умолчанию 1080)

Установка зависимостей:
  pip install "requests[socks]"   # или  pip install PySocks requests
  # для httpx:
  pip install "httpx[socks]"
"""

import os
import sys


def get_proxy_url() -> str:
    """Собирает URL прокси с учётными данными из переменных окружения."""
    host = os.environ.get("AEZA_PROXY_HOST", "aeza-proxy")
    port = os.environ.get("AEZA_PROXY_PORT", "1080")
    user = os.environ.get("AEZA_PROXY_USER", "")
    token = os.environ.get("AEZA_PROXY_TOKEN", "")

    if not token:
        return f"socks5://{host}:{port}"
    if user:
        # Логин и токен; пароль нужно URL-кодировать при наличии спецсимволов
        from urllib.parse import quote_plus
        return f"socks5://{quote_plus(user)}:{quote_plus(token)}@{host}:{port}"
    return f"socks5://:{token}@{host}:{port}"


def main():
    proxy_url = get_proxy_url()
    print(f"Proxy URL: {proxy_url.split('@')[-1] if '@' in proxy_url else proxy_url} (auth: {'yes' if os.environ.get('AEZA_PROXY_TOKEN') else 'no'})")

    try:
        import requests
    except ImportError:
        print("Установите: pip install 'requests[socks]'", file=sys.stderr)
        sys.exit(1)

    proxies = {"http": proxy_url, "https": proxy_url}
    try:
        r = requests.get("https://api.ipify.org?format=json", proxies=proxies, timeout=15)
        r.raise_for_status()
        print("Ответ через прокси:", r.json())
    except Exception as e:
        print("Ошибка:", e, file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
