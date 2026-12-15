import asyncio
import hashlib
import hmac
import os
from pathlib import Path
from time import time
from uuid import uuid4

import httpx
import jwt
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

from shared.core import ServiceError, Unauthorized
from shared.oidc import Identity, KeySet, NATIVE_ISSUER, NATIVE_KID
from src.core.config import AuthSettings


def load_key(path: Path):
    if not path.exists():
        key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                serialization.NoEncryption())
        temp = path.with_suffix(f".{uuid4().hex}.tmp")
        with os.fdopen(os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
            f.write(pem)
        try:
            os.link(temp, path)
        except FileExistsError:
            pass
        finally:
            temp.unlink()
    return serialization.load_pem_private_key(path.read_bytes(), password=None)


def password_hash(password: str, salt: str) -> str:
    digest = hashlib.scrypt(password.encode(), salt=bytes.fromhex(salt), n=2**15, r=8,
                            p=3, maxmem=64 * 1024**2, dklen=32)
    return salt + ":" + digest.hex()


class NativeAuth:
    def __init__(self, settings: AuthSettings, http: httpx.AsyncClient):
        self.key = load_key(Path(settings.signing_key_path))
        self.audience = settings.oidc_audience
        self.google_id = settings.google_client_id
        self.google_keys = KeySet("https://www.googleapis.com/oauth2/v3/certs", http)
        self.password_slots = asyncio.Semaphore(2)

    def jwks(self):
        public = jwt.algorithms.RSAAlgorithm.to_jwk(self.key.public_key(), as_dict=True)
        return {"keys": [dict(public, kid=NATIVE_KID, alg="RS256", use="sig")]}

    async def password(self, email, password, register, db):
        stored = await db.users.credential(email)
        salt = stored.password_hash.split(":")[0] if stored and not register else os.urandom(16).hex()
        async with self.password_slots:
            digest = await asyncio.to_thread(password_hash, password, salt)
        if register:
            subject = await db.users.create_credential(email, digest)
            if subject is None:
                raise ServiceError(409, "email_taken")
        else:
            if not stored or not hmac.compare_digest(stored.password_hash, digest):
                raise ServiceError(401, "invalid_credentials")
            subject = stored.subject
        return Identity(NATIVE_ISSUER, f"email:{subject}", str(uuid4()))

    async def google(self, token):
        if not self.google_id:
            raise ServiceError(503, "google_not_configured")
        try:
            header = jwt.get_unverified_header(token)
            kid = header.get("kid")
            if not isinstance(kid, str) or not kid or header.get("alg") != "RS256":
                raise Unauthorized()
            claims = jwt.decode(token, await self.google_keys.key(kid), algorithms=["RS256"],
                                audience=self.google_id,
                                issuer=["accounts.google.com", "https://accounts.google.com"],
                                options={"require": ["exp", "iat", "sub", "iss"]})
            if not claims["sub"]:
                raise Unauthorized()
        except (jwt.PyJWTError, TypeError, ValueError) as exc:
            raise Unauthorized() from exc
        return Identity(NATIVE_ISSUER, "google:" + claims["sub"], str(uuid4()))

    def issue(self, identity, *, refresh=True):
        now = int(time())
        claims = dict(iss=NATIVE_ISSUER, sub=identity.subject, sid=identity.sid, iat=now)

        def sign(kind, audience, lifetime):
            return jwt.encode(dict(claims, typ=kind, aud=audience, exp=now + lifetime),
                              self.key, algorithm="RS256", headers={"kid": NATIVE_KID})

        result = {"access_token": sign("Bearer", self.audience, 300),
                  "token_type": "Bearer", "expires_in": 300}
        if refresh:
            result["refresh_token"] = sign("Refresh", "xueling-refresh", 30 * 86400)
        return result

    def refresh_identity(self, token):
        try:
            claims = jwt.decode(token, self.key.public_key(), algorithms=["RS256"],
                                audience="xueling-refresh", issuer=NATIVE_ISSUER,
                                options={"require": ["exp", "iat", "sub", "sid"]})
            if claims.get("typ") != "Refresh":
                raise Unauthorized()
            return Identity(NATIVE_ISSUER, claims["sub"], claims["sid"])
        except (jwt.PyJWTError, TypeError, ValueError) as exc:
            raise Unauthorized() from exc
