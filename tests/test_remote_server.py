#!/usr/bin/env python3
"""
Тесты для проверки доступности удаленного сервера Aeza
"""

import os
import socket
import subprocess
import sys
import time
from typing import Optional, Tuple


# Конфигурация удаленного сервера (можно задать через переменные окружения)
REMOTE_HOST = os.environ.get("REMOTE_HOST", "10.0.0.1")
REMOTE_PORT = int(os.environ.get("REMOTE_PORT", "30128"))
SSH_PORT = int(os.environ.get("SSH_PORT", "22"))
SSH_USER = os.environ.get("SSH_USER", "root")


def check_tcp_connection(host: str, port: int, timeout: int = 5) -> Tuple[bool, Optional[str]]:
    """Проверяет TCP подключение к хосту и порту"""
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.settimeout(timeout)
        result = sock.connect_ex((host, port))
        sock.close()
        
        if result == 0:
            return True, None
        else:
            return False, f"Порт {port} недоступен (код ошибки: {result})"
    except socket.gaierror as e:
        return False, f"Ошибка DNS: {str(e)}"
    except socket.timeout:
        return False, f"Таймаут подключения к {host}:{port}"
    except Exception as e:
        return False, f"Ошибка при подключении: {str(e)}"


def check_ssh_connection(host: str, port: int = 22, user: str = "root", timeout: int = 10) -> Tuple[bool, Optional[str]]:
    """Проверяет SSH подключение к серверу"""
    try:
        result = subprocess.run(
            [
                "ssh",
                "-o", "StrictHostKeyChecking=no",
                "-o", f"ConnectTimeout={timeout}",
                "-o", "BatchMode=yes",
                "-p", str(port),
                f"{user}@{host}",
                "echo 'SSH connection successful'"
            ],
            capture_output=True,
            text=True,
            timeout=timeout + 5
        )
        
        if result.returncode == 0:
            return True, None
        else:
            error_msg = result.stderr.strip() if result.stderr else "Неизвестная ошибка SSH"
            return False, error_msg
    except subprocess.TimeoutExpired:
        return False, "Таймаут SSH подключения"
    except FileNotFoundError:
        return False, "SSH клиент не найден"
    except Exception as e:
        return False, f"Ошибка SSH: {str(e)}"


def test_remote_host_resolution():
    """Тест 1: Проверка разрешения DNS имени"""
    print("\n=== Тест 1: Проверка разрешения DNS ===")
    
    try:
        ip = socket.gethostbyname(REMOTE_HOST)
        print(f"✅ Хост {REMOTE_HOST} разрешен в IP: {ip}")
        return True
    except socket.gaierror as e:
        print(f"❌ Не удалось разрешить хост {REMOTE_HOST}: {e}")
        return False
    except Exception as e:
        print(f"❌ Ошибка при разрешении хоста: {e}")
        return False


def test_remote_port_accessibility():
    """Тест 2: Проверка доступности порта сервиса (SOCKS5)"""
    print(f"\n=== Тест 2: Проверка доступности порта {REMOTE_PORT} ===")
    
    print(f"   Попытка подключения к {REMOTE_HOST}:{REMOTE_PORT}...")
    success, error = check_tcp_connection(REMOTE_HOST, REMOTE_PORT, timeout=10)
    
    if success:
        print(f"✅ Порт {REMOTE_PORT} (SOCKS5) доступен на {REMOTE_HOST}")
        return True
    else:
        print(f"❌ Порт {REMOTE_PORT} недоступен: {error}")
        print("   Возможные причины:")
        print("   - SOCKS5 прокси не запущен на удаленном сервере Aeza")
        print("   - Firewall блокирует подключения")
        return False


def test_ssh_connection():
    """Тест 3: Проверка SSH подключения"""
    print(f"\n=== Тест 3: Проверка SSH подключения ===")
    
    print(f"   Попытка SSH подключения к {SSH_USER}@{REMOTE_HOST}:{SSH_PORT}...")
    success, error = check_ssh_connection(REMOTE_HOST, SSH_PORT, SSH_USER, timeout=10)
    
    if success:
        print(f"✅ SSH подключение успешно")
        return True
    else:
        print(f"⚠️  SSH подключение не удалось: {error}")
        print("   Примечание: не критично, если порт SOCKS5 доступен напрямую")
        return False


def test_port_scan():
    """Тест 4: Сканирование портов"""
    print(f"\n=== Тест 4: Проверка открытых портов ===")
    
    common_ports = [22, 80, 443, 30128, 8080]
    open_ports = []
    
    print(f"   Сканирование портов на {REMOTE_HOST}...")
    for port in common_ports:
        success, _ = check_tcp_connection(REMOTE_HOST, port, timeout=3)
        if success:
            open_ports.append(port)
            print(f"   ✅ Порт {port} открыт")
        else:
            print(f"   ❌ Порт {port} закрыт или недоступен")
    
    if REMOTE_PORT in open_ports:
        print(f"✅ Целевой порт {REMOTE_PORT} (SOCKS5) открыт")
        return True
    else:
        print(f"❌ Целевой порт {REMOTE_PORT} не найден среди открытых портов")
        return False


def test_network_latency():
    """Тест 5: Проверка задержки сети"""
    print(f"\n=== Тест 5: Проверка задержки сети ===")
    
    try:
        times = []
        for i in range(3):
            start = time.time()
            success, _ = check_tcp_connection(REMOTE_HOST, REMOTE_PORT, timeout=5)
            elapsed = (time.time() - start) * 1000
            
            if success:
                times.append(elapsed)
                print(f"   Попытка {i+1}: {elapsed:.2f} мс")
            else:
                print(f"   Попытка {i+1}: неудачно")
        
        if times:
            avg_latency = sum(times) / len(times)
            print(f"✅ Средняя задержка: {avg_latency:.2f} мс")
            return True
        else:
            print("❌ Не удалось измерить задержку")
            return False
            
    except Exception as e:
        print(f"❌ Ошибка при измерении задержки: {e}")
        return False


def test_service_response():
    """Тест 6: Проверка ответа сервиса"""
    print(f"\n=== Тест 6: Проверка ответа сервиса ===")
    
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.settimeout(5)
        sock.connect((REMOTE_HOST, REMOTE_PORT))
        
        sock.settimeout(1)
        try:
            data = sock.recv(1024)
            if data:
                print(f"✅ Сервис отправил данные: {data[:50]}")
            else:
                print("✅ Подключение установлено (SOCKS5 ожидает handshake)")
        except socket.timeout:
            print("✅ Подключение установлено (SOCKS5 ожидает handshake)")
        
        sock.close()
        return True
        
    except Exception as e:
        print(f"❌ Не удалось проверить ответ сервиса: {e}")
        return False


def main():
    """Запуск всех тестов"""
    print("=" * 60)
    print("Тестирование удаленного сервера Aeza")
    print("=" * 60)
    print(f"Хост: {REMOTE_HOST}")
    print(f"Порт SOCKS5: {REMOTE_PORT}")
    print(f"SSH порт: {SSH_PORT}")
    print("=" * 60)
    
    results = []
    
    results.append(("Разрешение DNS", test_remote_host_resolution()))
    results.append(("Доступность порта SOCKS5", test_remote_port_accessibility()))
    results.append(("SSH подключение", test_ssh_connection()))
    results.append(("Сканирование портов", test_port_scan()))
    results.append(("Задержка сети", test_network_latency()))
    results.append(("Ответ сервиса", test_service_response()))
    
    print("\n" + "=" * 60)
    print("Результаты тестирования:")
    print("=" * 60)
    
    passed = 0
    total = len(results)
    critical_passed = 0
    critical_total = 0
    
    for name, result in results:
        status = "✅ PASS" if result else "❌ FAIL"
        print(f"{status}: {name}")
        if result:
            passed += 1
        if "порта SOCKS5" in name or "Разрешение DNS" in name:
            critical_total += 1
            if result:
                critical_passed += 1
    
    print("=" * 60)
    print(f"Пройдено: {passed}/{total}")
    print(f"Критичные тесты: {critical_passed}/{critical_total}")
    
    if critical_passed == critical_total:
        print("✅ Критичные тесты пройдены - прокси должен работать")
        return 0
    else:
        print("❌ Критичные тесты не пройдены - настройте удаленный сервер Aeza")
        return 1


if __name__ == "__main__":
    sys.exit(main())
