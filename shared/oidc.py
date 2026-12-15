import asyncio
from dataclasses import dataclass
from time import monotonic
from typing import Annotated

import httpx
import jwt
from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .core import Settings, Unauthorized, Unavailable


@dataclass(frozen=True)
class Identity:
    issuer: str
    subject: str
    sid: str


class Verifier:
    def __init__(self, settings: Settings, http: httpx.AsyncClient):
        self.settings = settings
        self.http = http
        self.lock = asyncio.Lock()
        self.keys = {}
        self.updated = float("-inf")

    async def key(self, kid):
        async with self.lock:
            age = monotonic() - self.updated
            if age > 300 or (kid not in self.keys and age > 5):
                try:
                    response = await self.http.get(self.settings.oidc_jwks_url)
                    response.raise_for_status()
                    keys = jwt.PyJWKSet.from_dict(response.json()).keys
                    self.keys = {k.key_id: k.key for k in keys
                                 if k.key_id and k.algorithm_name == "RS256"
                                 and k.public_key_use in (None, "sig")}
                    self.updated = monotonic()
                except (httpx.HTTPError, ValueError, jwt.PyJWTError) as exc:
                    raise Unavailable() from exc
            if kid not in self.keys:
                raise Unauthorized()
            return self.keys[kid]

    async def verify(self, token: str):
        try:
            header = jwt.get_unverified_header(token)
            kid = header.get("kid")
            if not isinstance(kid, str) or not kid or header.get("alg") != "RS256":
                raise Unauthorized()
            claims = jwt.decode(token, await self.key(kid), algorithms=["RS256"],
                                issuer=self.settings.oidc_issuer,
                                audience=self.settings.oidc_audience,
                                options={"require": ["exp", "iat", "sub", "sid"]})
            if claims.get("typ") != "Bearer" or not all(
                isinstance(claims[k], str) and claims[k] for k in ("sub", "sid")
            ):
                raise Unauthorized()
            return Identity(claims["iss"], claims["sub"], claims["sid"])
        except (jwt.PyJWTError, TypeError, ValueError) as exc:
            raise Unauthorized() from exc


async def identity(request: Request, auth: Annotated[
    HTTPAuthorizationCredentials | None, Depends(HTTPBearer(auto_error=False))
]):
    if not auth:
        raise Unauthorized()
    return await request.app.state.verifier.verify(auth.credentials)


Principal = Annotated[Identity, Depends(identity)]
