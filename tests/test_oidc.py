from time import time
from unittest import IsolatedAsyncioTestCase

import httpx
import jwt
from cryptography.hazmat.primitives.asymmetric import rsa

from shared.core import Settings, Unauthorized, Unavailable
from shared.oidc import Verifier


class VerifierTests(IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.private = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        public = jwt.algorithms.RSAAlgorithm.to_jwk(self.private.public_key(), as_dict=True)
        self.calls = 0

        def jwks(request):
            self.calls += 1
            return httpx.Response(200, json={"keys": [{**public, "kid": "local", "alg": "RS256"}]})

        settings = Settings(oidc_jwks_url="https://test.invalid/jwks",
                            oidc_issuer="https://test.invalid", oidc_audience="api",
                            amqp_url="amqp://test.invalid")
        client = httpx.AsyncClient(transport=httpx.MockTransport(jwks))
        self.addAsyncCleanup(client.aclose)
        self.verifier = Verifier(settings, client)

    def signed(self, **overrides):
        claims = {"iss": "https://test.invalid", "aud": "api", "sub": "local-user",
                  "sid": "test-session", "typ": "Bearer", "iat": int(time()),
                  "exp": int(time()) + 60, **overrides}
        return jwt.encode(claims, self.private, algorithm="RS256", headers={"kid": "local"})

    async def test_cached_keys(self):
        for _ in range(2):
            identity = await self.verifier.verify(self.signed())
            self.assertEqual(identity.subject, "local-user")
        self.assertEqual(self.calls, 1)

    async def test_reject_invalid_claims(self):
        for claims in ({"iss": "other"}, {"aud": "other"}, {"exp": 1},
                       {"sid": None}, {"typ": "ID"}, {"sub": ""}):
            with self.subTest(claims=claims), self.assertRaises(Unauthorized):
                await self.verifier.verify(self.signed(**claims))

    async def test_unknown_signing_key(self):
        await self.verifier.verify(self.signed())
        self.private = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        with self.assertRaises(Unauthorized):
            await self.verifier.verify(self.signed())

    async def test_issuer_unavailable(self):
        async with httpx.AsyncClient(transport=httpx.MockTransport(
            lambda request: httpx.Response(503)
        )) as client:
            verifier = Verifier(self.verifier.settings, client)
            with self.assertRaises(Unavailable):
                await verifier.verify(self.signed())
