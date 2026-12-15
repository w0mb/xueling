"""End-to-end check for the local Compose stack. Creates disposable local accounts."""
import base64
import hashlib
import json
import os
import secrets
import subprocess
import time
from html.parser import HTMLParser
from urllib.parse import parse_qs, urlparse, urljoin
from uuid import uuid4

import httpx

API = f"http://127.0.0.1:{int(os.getenv('API_PORT', 8731))}/api/v1"
ISSUER = f"http://localhost:{int(os.getenv('OIDC_PORT', 18732))}/realms/xueling"
CALLBACK = "http://127.0.0.1:18733/callback"


class Form(HTMLParser):
    def __init__(self, response):
        super().__init__()
        self.action = None
        self.registration = None
        self.feed(response.text)

    def handle_starttag(self, tag, attrs):
        values = dict(attrs)
        if tag == "form" and values.get("method", "").lower() == "post":
            self.action = values["action"]
        if tag == "a" and "/registration" in values.get("href", ""):
            self.registration = values["href"]


def register():
    verifier = secrets.token_urlsafe(48)
    digest = hashlib.sha256(verifier.encode()).digest()
    challenge = base64.urlsafe_b64encode(digest).decode().rstrip("=")
    state = secrets.token_urlsafe(24)
    base = ISSUER + "/protocol/openid-connect"
    with httpx.Client(timeout=30, trust_env=False) as browser:
        page = browser.get(base + "/auth", params={
            "client_id": "mobile-app", "redirect_uri": CALLBACK, "scope": "openid",
            "response_type": "code", "state": state, "nonce": secrets.token_urlsafe(24),
            "code_challenge": challenge, "code_challenge_method": "S256",
        })
        # Match browser localhost behavior in this isolated loopback client.
        for cookie in browser.cookies.jar:
            if cookie.domain == "localhost.local":
                cookie.secure = False
        registration = Form(page).registration
        assert registration
        link = urljoin(ISSUER + "/", registration)
        assert link and link.startswith(ISSUER + "/"), ("registration", page.status_code)
        form = Form(browser.get(link))
        assert form.action
        form.action = urljoin(ISSUER + "/", form.action)
        assert form.action and form.action.startswith(ISSUER + "/")
        username = "local-" + uuid4().hex[:12]
        password = secrets.token_urlsafe(32)
        result = browser.post(form.action, data={
            "username": username, "email": username + "@example.org",
            "firstName": "Local", "lastName": "Test",
            "password": password, "password-confirm": password,
        })
        location = result.headers.get("location", "")
        assert location.startswith(CALLBACK + "?"), ("callback", result.status_code)
        query = parse_qs(urlparse(location).query)
        assert query["state"] == [state]
        response = browser.post(base + "/token", data={
            "client_id": "mobile-app", "code": query["code"][0],
            "grant_type": "authorization_code", "redirect_uri": CALLBACK,
            "code_verifier": verifier,
        })
        assert response.status_code == 200
        return response.json()


def call(method, path, token, status=200, data=None):
    headers = {"Authorization": "Bearer " + token} if token else {}
    response = httpx.request(method, API + path, headers=headers, json=data,
                             timeout=20, trust_env=False)
    assert response.status_code == status, (method, path, status, response.status_code)
    if status != 204:
        return response.json()


def exercise_reviews(guest, host, uid, other):
    bid = str(uuid4())
    stay = {"booking_id": bid, "guest_id": uid, "host_id": other,
            "listing_id": str(uuid4()), "check_in": "2026-01-01", "check_out": "2026-01-04"}
    # Simulate the future listing-service producer on the same local broker.
    producer = """
import asyncio, json, os, sys, aio_pika
from shared.events import topology
async def send():
    async with await aio_pika.connect(os.environ["AMQP_URL"]) as connection:
        channel = await connection.channel()
        exchange, *_ = await topology(channel)
        for event in json.load(sys.stdin):
            await exchange.publish(aio_pika.Message(json.dumps(event).encode()),
                                   routing_key=event["event_type"])
asyncio.run(send())
"""
    def publish(*versions):
        events = [{"event_type": "booking.status_changed.v1", "version": version,
                   "aggregate_id": bid, "event_id": str(uuid4()), "correlation_id": uuid4().hex,
                   "occurred_at": "2026-01-04T00:00:00Z",
                   "payload": {**stay, "status": "completed" if version == 2 else "confirmed"}}
                  for version in versions]
        subprocess.run(["docker", "compose", "exec", "-T", "profile-worker", "python", "-c",
                        producer], input=json.dumps(events), text=True, check=True)
        for _ in range(25):
            history = call("GET", "/profiles/me/bookings", guest)
            if history and history[0]["status"] == events[0]["payload"]["status"]:
                return
            time.sleep(1)
        raise AssertionError("Missing history")

    publish(1)
    review = {"booking_id": bid, "rating": 5, "text": "Great"}
    call("POST", "/reviews", guest, 409, review)
    publish(2, 2, 1)
    call("POST", "/reviews", guest, 201, review)
    call("POST", "/reviews", guest, 409, review)
    call("POST", "/reviews", host, 201, {**review, "rating": 4})
    result = call("GET", "/profiles/" + other, None)
    assert result["rating"] == 5 and result["reviews_count"] == 1 and result["completed"] == 1
    assert call("GET", "/profiles/" + uid, None)["rating"] == 4
    assert len(call("GET", "/profiles/" + uid + "/reviews", None)) == 1
    print("History versions and bilateral review checks passed", flush=True)


def check():
    call("GET", "/auth/me", None, 401)
    a, b = register(), register()
    first, second = a["access_token"], b["access_token"]
    call("POST", "/auth/session", a["id_token"], 401)
    call("GET", "/profiles/me", first, 401)
    account = call("POST", "/auth/session", first)
    assert call("POST", "/auth/session", first) == account
    assert call("GET", "/auth/me", first) == account
    uid = account["user_id"]
    other = call("POST", "/auth/session", second)["user_id"]
    assert other != uid
    call("GET", "/listings", None, 401)
    listing = call("POST", "/listings", first, 201, {
        "title": "Test", "area": "Central", "description": "Studio", "price": 500, "capacity": 2,
    })
    assert listing in call("GET", "/listings?mine=true", first)
    assert listing not in call("GET", "/listings?mine=true", second)
    print("PKCE, token type, session and identity checks passed", flush=True)
    for _ in range(45):
        response = httpx.get(API + "/profiles/" + uid, timeout=10, trust_env=False)
        if response.status_code == 200:
            break
        time.sleep(1)
    assert response.status_code == 200, "No registration projection"
    mine = call("PATCH", "/profiles/me", first, data={
        "name": "Local", "theme": "dark", "language": "zh",
    })
    assert mine["theme"] == "dark"
    public = call("GET", "/profiles/" + uid, None)
    assert public["name"] == "Local" and "language" not in public and "theme" not in public
    call("PATCH", "/profiles/" + uid, second, 405, {"name": "Other"})
    call("PATCH", "/profiles/me", second, 422, {"user_id": uid, "name": "Other"})
    assert call("GET", "/profiles/me", first)["name"] == "Local"
    assert call("GET", "/profiles/me/bookings", second) == []
    call("POST", "/reviews", second, 404, {"booking_id": str(uuid4()), "rating": 5})
    print("RabbitMQ projection, privacy and ownership checks passed", flush=True)
    exercise_reviews(first, second, uid, other)
    call("DELETE", "/auth/session", second, 204)
    call("POST", "/auth/session", second, 401)
    call("GET", "/profiles/me", second, 401)
    call("GET", "/listings", second, 401)
    subprocess.run(["docker", "compose", "exec", "-T", "auth-service",
                    "python", "-m", "src.block", uid], check=True)
    call("GET", "/auth/me", first, 403)
    call("GET", "/listings", first, 403)
    call("POST", "/auth/session", first, 403)
    call("PATCH", "/profiles/me", first, 403, {"name": "Blocked"})
    print("Logout, revoked session and blocked account checks passed")


if __name__ == "__main__":
    check()
