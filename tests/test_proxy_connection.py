#!/usr/bin/env python3
"""
Тесты для проверки работы Kubernetes прокси aeza-proxy
"""

import socket
import subprocess
import time
import sys
from typing import Optional, Tuple


def run_kubectl_command(cmd: list) -> Tuple[bool, str]:
    """Выполняет kubectl команду и возвращает результат"""
    try:
        result = subprocess.run(
            ["kubectl"] + cmd,
            capture_output=True,
            text=True,
            timeout=30
        )
        return result.returncode == 0, result.stdout.strip()
    except subprocess.TimeoutExpired:
        return False, "Timeout при выполнении команды"
    except FileNotFoundError:
        return False, "kubectl не найден в PATH"
    except Exception as e:
        return False, f"Ошибка: {str(e)}"


def get_service_info(service_name: str = "aeza-proxy", namespace: Optional[str] = None) -> Optional[dict]:
    """Получает информацию о Kubernetes Service"""
    cmd = ["get", "svc", service_name, "-o", "json"]
    if namespace:
        cmd.extend(["-n", namespace])
    
    success, output = run_kubectl_command(cmd)
    if not success:
        print(f"❌ Не удалось получить информацию о сервисе: {output}")
        return None
    
    try:
        import json
        return json.loads(output)
    except json.JSONDecodeError:
        print(f"❌ Не удалось распарсить JSON ответ")
        return None


def check_tcp_connection_from_cluster(namespace: str, host: str, port: int, timeout: int = 10) -> bool:
    """Проверяет TCP подключение изнутри кластера (через временный Pod)."""
    pod_name = f"proxy-test-{int(time.time())}"
    cmd = [
        "run",
        "--rm",
        "-i",
        "--restart=Never",
        "-n",
        namespace,
        pod_name,
        "--image=busybox:latest",
        "--",
        "sh",
        "-c",
        f"nc -vz -w {timeout} {host} {port} </dev/null",
    ]

    try:
        result = subprocess.run(
            ["kubectl"] + cmd,
            capture_output=True,
            text=True,
            timeout=timeout + 30,
        )
    except subprocess.TimeoutExpired:
        print("   Timeout при выполнении проверки из кластера")
        return False
    except Exception as e:
        print(f"   Ошибка при запуске проверки из кластера: {e}")
        return False

    if result.returncode == 0:
        return True

    stderr = (result.stderr or "").strip()
    stdout = (result.stdout or "").strip()
    msg = stderr or stdout or "неизвестная ошибка"
    print(f"   Ошибка проверки из кластера: {msg}")
    return False


def test_service_exists():
    """Тест 1: Проверка существования Service"""
    print("\n=== Тест 1: Проверка существования Service ===")
    
    service_info = get_service_info()
    if service_info:
        print("✅ Service aeza-proxy существует")
        metadata = service_info.get("metadata", {})
        print(f"   Namespace: {metadata.get('namespace', 'default')}")
        print(f"   Name: {metadata.get('name')}")
        return True
    else:
        print("❌ Service aeza-proxy не найден")
        print("   Выполните: kubectl apply -f k8s/service.yaml")
        return False


def test_service_port():
    """Тест 2: Проверка порта Service (SOCKS5 1080)"""
    print("\n=== Тест 2: Проверка порта Service ===")
    
    service_info = get_service_info()
    if not service_info:
        return False
    
    spec = service_info.get("spec", {})
    ports = spec.get("ports", [])
    
    if not ports:
        print("❌ Порт не настроен в Service")
        return False
    
    port = ports[0].get("port")
    target_port = ports[0].get("targetPort")
    
    if port == 1080:
        print(f"✅ Порт Service настроен правильно: {port} (SOCKS5)")
        print(f"   Target port: {target_port}")
        return True
    else:
        print(f"❌ Неправильный порт Service: {port} (ожидается 1080)")
        return False


def test_deployment_exists():
    """Тест 3: Проверка существования Deployment"""
    print("\n=== Тест 3: Проверка существования Deployment ===")
    
    success, output = run_kubectl_command(["get", "deploy", "aeza-proxy", "-o", "json"])
    if success:
        try:
            import json
            deploy_info = json.loads(output)
            status = deploy_info.get("status", {})
            replicas = status.get("replicas", 0)
            ready = status.get("readyReplicas", 0)
            
            print("✅ Deployment aeza-proxy существует")
            print(f"   Replicas: {replicas}, Ready: {ready}")
            
            if ready > 0:
                print("✅ Deployment готов к работе")
                return True
            else:
                print("⚠️  Deployment не готов (нет готовых реплик)")
                return False
        except Exception as e:
            print(f"❌ Ошибка при парсинге информации о Deployment: {e}")
            return False
    else:
        print("❌ Deployment aeza-proxy не найден")
        print("   Выполните: kubectl apply -f k8s/deployment.yaml")
        return False


def test_service_clusterip():
    """Тест 4: Проверка ClusterIP Service"""
    print("\n=== Тест 4: Проверка ClusterIP Service ===")
    
    service_info = get_service_info()
    if not service_info:
        return False
    
    spec = service_info.get("spec", {})
    cluster_ip = spec.get("clusterIP")
    namespace = service_info.get("metadata", {}).get("namespace", "default")
    service_type = spec.get("type", "ClusterIP")
    
    if cluster_ip and cluster_ip != "None":
        print(f"✅ ClusterIP назначен: {cluster_ip}")
        print(f"   Тип Service: {service_type}")
        return True
    else:
        print("❌ ClusterIP не назначен")
        return False


def test_proxy_connectivity():
    """Тест 5: Проверка подключения к прокси через Service (порт 1080 SOCKS5)"""
    print("\n=== Тест 5: Проверка подключения к прокси ===")
    
    service_info = get_service_info()
    if not service_info:
        return False
    
    spec = service_info.get("spec", {})
    cluster_ip = spec.get("clusterIP")
    namespace = service_info.get("metadata", {}).get("namespace", "default")
    
    if not cluster_ip or cluster_ip == "None":
        print("⚠️  ClusterIP недоступен, пропускаем тест подключения")
        return False
    
    print(f"   Попытка подключения к {cluster_ip}:1080 (SOCKS5)...")
    
    if check_tcp_connection_from_cluster(namespace, cluster_ip, 1080, timeout=10):
        print("✅ Подключение к прокси успешно")
        return True
    else:
        print("❌ Не удалось подключиться к прокси")
        print("   Возможные причины:")
        print("   - Pod не запущен или не готов")
        print("   - Удаленный сервер Aeza недоступен из кластера")
        return False


def test_pod_status():
    """Тест 6: Проверка статуса Pod"""
    print("\n=== Тест 6: Проверка статуса Pod ===")
    
    success, output = run_kubectl_command(["get", "pods", "-l", "app=aeza-proxy", "-o", "json"])
    if not success:
        print("❌ Не удалось получить информацию о Pod")
        return False
    
    try:
        import json
        pods_info = json.loads(output)
        items = pods_info.get("items", [])
        
        if not items:
            print("❌ Pod не найден")
            return False
        
        pod = items[0]
        metadata = pod.get("metadata", {})
        status = pod.get("status", {})
        phase = status.get("phase")
        conditions = status.get("conditions", [])
        
        print(f"✅ Pod найден: {metadata.get('name')}")
        print(f"   Phase: {phase}")
        
        ready = False
        for condition in conditions:
            if condition.get("type") == "Ready":
                ready = condition.get("status") == "True"
                break
        
        if ready:
            print("✅ Pod готов к работе")
            return True
        else:
            print("⚠️  Pod не готов")
            return False
            
    except Exception as e:
        print(f"❌ Ошибка при парсинге информации о Pod: {e}")
        return False


def main():
    """Запуск всех тестов"""
    print("=" * 60)
    print("Тестирование Kubernetes прокси aeza-proxy")
    print("=" * 60)
    
    results = []
    
    results.append(("Service существует", test_service_exists()))
    results.append(("Порт Service (SOCKS5)", test_service_port()))
    results.append(("Deployment существует", test_deployment_exists()))
    results.append(("ClusterIP назначен", test_service_clusterip()))
    results.append(("Статус Pod", test_pod_status()))
    results.append(("Подключение к прокси", test_proxy_connectivity()))
    
    print("\n" + "=" * 60)
    print("Результаты тестирования:")
    print("=" * 60)
    
    passed = 0
    total = len(results)
    
    for name, result in results:
        status = "✅ PASS" if result else "❌ FAIL"
        print(f"{status}: {name}")
        if result:
            passed += 1
    
    print("=" * 60)
    print(f"Пройдено: {passed}/{total}")
    
    if passed == total:
        print("✅ Все тесты пройдены успешно!")
        return 0
    else:
        print("⚠️  Некоторые тесты не пройдены")
        return 1


if __name__ == "__main__":
    sys.exit(main())
