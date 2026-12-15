"""Local-only failure simulation on the isolated xuelingidentity Compose project."""
import os
import subprocess
import time

from identity_flow import call, register


def compose(*args):
    subprocess.run(["docker", "compose", *args], check=True)


def check():
    if os.getenv("COMPOSE_PROJECT_NAME") != "xuelingidentity":
        raise RuntimeError("Run on the dedicated xuelingidentity test stack only")
    token = register()["access_token"]
    try:
        compose("stop", "redis", "rabbitmq")
        account = call("POST", "/auth/session", token)
        assert call("GET", "/auth/me", token) == account
        path = "/profiles/" + account["user_id"]
        call("GET", path, None, 404)
        print("Login and database fallback passed while dependencies offline", flush=True)
    finally:
        compose("start", "redis", "rabbitmq")
    for _ in range(90):
        try:
            assert call("GET", path, None)["user_id"] == account["user_id"]
            break
        except AssertionError:
            time.sleep(1)
    else:
        raise AssertionError("Outbox did not recover")
    print("Registration event delivered after restart", flush=True)
    try:
        compose("stop", "auth-service")
        call("PATCH", "/profiles/me", token, 503, {"name": "Unavailable"})
    finally:
        compose("start", "auth-service")
    for _ in range(45):
        try:
            assert call("GET", "/profiles/me", token)["name"] == ""
            break
        except AssertionError:
            time.sleep(1)
    else:
        raise AssertionError("Auth did not recover")
    print("Failed closed during auth outage and recovered", flush=True)


if __name__ == "__main__":
    check()
