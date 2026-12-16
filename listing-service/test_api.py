import os
import sqlite3
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from pathlib import Path
from tempfile import TemporaryDirectory
from time import time
from unittest import TestCase
from unittest.mock import patch
from uuid import uuid4

import httpx
import jwt
from alembic import command
from alembic.config import Config
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient

from src.domain.rules import today
from src.main import create_app


ISSUER = "https://identity.invalid"
PRIVATE = rsa.generate_private_key(public_exponent=65537, key_size=2048)
PUBLIC = jwt.algorithms.RSAAlgorithm.to_jwk(PRIVATE.public_key(), as_dict=True)
USERS = {name: str(uuid4()) for name in "abc"}


def headers(key):
    claims = dict(iss=ISSUER, aud="xueling-api", sub=key, sid=str(uuid4()),
                  typ="Bearer", iat=int(time()), exp=int(time()) + 600)
    token = jwt.encode(claims, PRIVATE, algorithm="RS256", headers={"kid": "test"})
    return {"Authorization": "Bearer " + token}


HOST, GUEST, OTHER = map(headers, "abc")


class LodgingTests(TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.enterContext(patch.dict(os.environ, {"LISTINGS_DB": str(Path(tmp.name) / "test.db")}))
        self.enterContext(patch.dict(os.environ, {
            "AUTH_URL": "http://auth-service:8000", "OIDC_ISSUER": ISSUER,
            "OIDC_JWKS_URL": ISSUER + "/jwks",
        }))
        command.upgrade(Config(str(Path(__file__).with_name("alembic.ini"))), "head")
        self.client = self.enterContext(TestClient(create_app()))
        self.status = 200
        self.enterContext(patch.object(self.client.app.state.http, "get", self.auth_get))
        response = self.client.post("/listings", headers=HOST, json={
            "title": "Дом", "area": "Центр", "description": "С террасой",
            "price": 3500, "capacity": 2,
        })
        self.assertEqual(response.status_code, 201)
        self.listing = response.json()
        self.path = f"/listings/{self.listing['id']}/bookings"
        start = today() + timedelta(days=3)
        self.stay = dict(arrival=start.isoformat(), departure=(start + timedelta(days=2)).isoformat(),
                         guests=2, contact="guest@example.org")

    async def auth_get(self, url, headers=None):
        request = httpx.Request("GET", url)
        if url == ISSUER + "/jwks":
            return httpx.Response(200, request=request, json={
                "keys": [{**PUBLIC, "kid": "test", "alg": "RS256"}]})
        self.assertEqual(url, "http://auth-service:8000/internal/session")
        token = headers["Authorization"].split()[1]
        claims = jwt.decode(token, PRIVATE.public_key(), algorithms=["RS256"], audience="xueling-api")
        return httpx.Response(self.status, request=request, json={"user_id": USERS[claims["sub"]]})

    def test_identity(self):
        other_session = headers("a")
        self.assertEqual(self.client.get("/listings?mine=true", headers=other_session).json(),
                         [self.listing])
        self.assertEqual(self.client.get("/listings", headers={
            "Authorization": "Bearer " + "a" * 64}).status_code, 401)
        for self.status in (401, 403, 503):
            self.assertEqual(self.book().status_code, self.status)
        self.status = 200
        self.assertEqual(self.client.get("/bookings?role=host", headers=HOST).json(), [])

    def book(self, who=GUEST, **changes):
        return self.client.post(self.path, headers=who, json=self.stay | changes)

    def decide(self, bid, who=HOST, status="confirmed"):
        return self.client.patch(f"/bookings/{bid}", headers=who, json={"status": status})

    def test_catalog(self):
        self.assertEqual(self.client.get("/health/ready").status_code, 200)
        self.assertEqual(self.client.get("/listings").status_code, 401)
        self.assertEqual(self.client.get("/listings?mine=true", headers=GUEST).json(), [])
        self.assertEqual(self.client.get("/listings", headers=GUEST).json(), [self.listing])
        self.assertNotIn("owner", self.listing)

    def test_unmapped_device_listing(self):
        db = sqlite3.connect(os.environ["LISTINGS_DB"])
        self.addCleanup(db.close)
        db.execute("UPDATE listings SET owner = ?", ("a" * 64,))
        db.commit()
        self.assertEqual(self.client.get("/listings", headers=GUEST).json(), [])
        self.assertEqual(self.book().status_code, 404)
        self.assertEqual(db.execute("SELECT count(*) FROM listings").fetchone(), (1,))

    def test_validation(self):
        self.assertEqual(self.book(HOST).status_code, 403)
        self.assertEqual(self.book(guests=3).status_code, 422)
        self.assertEqual(self.book(departure=self.stay["arrival"]).status_code, 422)

    def test_permissions(self):
        response = self.book()
        self.assertEqual(response.status_code, 201)
        bid = response.json()["id"]
        self.assertEqual(self.book().status_code, 409)
        self.assertEqual(self.client.get("/bookings?role=guest", headers=OTHER).json(), [])
        self.assertEqual(self.client.get("/bookings?role=host", headers=HOST).json(), [response.json()])
        self.assertEqual(self.decide(bid, GUEST).status_code, 403)
        self.assertEqual(self.decide(bid, GUEST, "cancelled").json()["status"], "cancelled")
        self.assertEqual(self.decide(bid).status_code, 409)

    def test_competing_confirmations(self):
        ids = [self.book(who).json()["id"] for who in (GUEST, OTHER)]
        with ThreadPoolExecutor(2) as pool:
            results = list(pool.map(self.decide, ids))
        self.assertEqual(sorted(r.status_code for r in results), [200, 409])
        self.assertEqual(self.book().status_code, 409)
        departure = (today() + timedelta(days=7)).isoformat()
        self.assertEqual(self.book(arrival=self.stay["departure"], departure=departure).status_code, 201)

    def test_booking_chat(self):
        from starlette.websockets import WebSocketDisconnect

        path = f"/bookings/{self.book().json()['id']}/chat"
        for auth in ({}, OTHER):
            with self.assertRaises(WebSocketDisconnect):
                with self.client.websocket_connect(path, headers=auth):
                    self.fail("unauthorized connection")
        with self.client.websocket_connect(path, headers=HOST) as host, \
                self.client.websocket_connect(path, headers=GUEST) as guest:
            for peer in (host, guest):
                self.assertEqual(peer.receive_json()["messages"], [])
            guest.send_text("  Привет!  ")
            self.assertTrue(guest.receive_json()["saved"])
            sent, = guest.receive_json()["messages"]
            self.assertTrue(sent["mine"])
            self.assertEqual(sent["text"], "Привет!")
            self.assertEqual(host.receive_json()["messages"], [sent | {"mine": False}])
            host.send_text("你好")
            reply, = guest.receive_json()["messages"]
            self.assertEqual(reply["text"], "你好")
            self.assertFalse(reply["mine"])
        with self.client.websocket_connect(path, headers=GUEST) as guest:
            self.assertEqual(guest.receive_json()["messages"], [sent, reply])
            self.status = 401
            guest.send_text("revoked")
            self.assertEqual(guest.receive()["type"], "websocket.close")

    def test_chat_invalid_messages(self):
        path = f"/bookings/{self.book().json()['id']}/chat"
        for text in ("   ", "a" * 2001):
            with self.client.websocket_connect(path, headers=GUEST) as guest:
                self.assertEqual(guest.receive_json()["messages"], [])
                guest.send_text(text)
                self.assertEqual(guest.receive()["code"], 1008)
