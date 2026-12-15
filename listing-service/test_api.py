from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch

from alembic import command
from alembic.config import Config
from fastapi.testclient import TestClient
from src.main import create_app
from src.domain.rules import today
import os


def headers(key):
    return {"Authorization": "Bearer " + key * 64}


HOST, GUEST, OTHER = map(headers, "abc")


class LodgingTests(TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.enterContext(patch.dict(os.environ, {"LISTINGS_DB": str(Path(tmp.name) / "test.db")}))
        command.upgrade(Config(str(Path(__file__).with_name("alembic.ini"))), "head")
        self.client = self.enterContext(TestClient(create_app()))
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
