import logging
from uuid import uuid4

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic_settings import BaseSettings
from redis.asyncio import Redis
from redis.exceptions import RedisError
from starlette.exceptions import HTTPException


class OidcSettings(BaseSettings):
    native_jwks_url: str | None = None
    oidc_issuer: str
    oidc_jwks_url: str
    oidc_audience: str = "xueling-api"


class Settings(OidcSettings):
    redis_url: str = "redis://redis:6379"
    amqp_url: str
    cache_ttl: int = 180


class ServiceError(Exception):
    def __init__(self, status: int, code: str):
        self.status = status
        self.code = code


class Unauthorized(ServiceError):
    def __init__(self):
        super().__init__(401, "invalid_session")


class Unavailable(ServiceError):
    def __init__(self):
        super().__init__(503, "dependency_unavailable")


def setup_errors(app: FastAPI):
    @app.middleware("http")
    async def correlation(request, call_next):
        request.state.request_id = uuid4().hex
        response = await call_next(request)
        response.headers["X-Request-ID"] = request.state.request_id
        return response

    def error(request, status, code, details=None):
        return JSONResponse(status_code=status, content={
            "code": code, "message": code.replace("_", " "),
            "details": details or {}, "request_id": request.state.request_id,
        }, headers={"WWW-Authenticate": "Bearer"} if status == 401 else {})

    @app.exception_handler(ServiceError)
    async def service_error(request: Request, exc):
        return error(request, exc.status, exc.code)

    @app.exception_handler(RequestValidationError)
    async def validation(request: Request, exc):
        return error(request, 422, "invalid_input", {
            "fields": [list(item["loc"]) for item in exc.errors()]
        })

    @app.exception_handler(HTTPException)
    async def http_error(request: Request, exc):
        return error(request, exc.status_code, "http_error")

    @app.exception_handler(Exception)
    async def unexpected(request: Request, exc):
        logging.error("Unexpected failure %s %s", request.state.request_id, type(exc).__name__)
        return error(request, 500, "internal_error")


class Cache:
    def __init__(self, settings: Settings, namespace: str):
        self.redis = Redis.from_url(settings.redis_url, socket_connect_timeout=0.3,
                                    socket_timeout=0.3, decode_responses=True)
        self.prefix = f"{namespace}:v1:"
        self.ttl = settings.cache_ttl

    async def get(self, key):
        try:
            return await self.redis.get(self.prefix + str(key))
        except RedisError:
            return None

    async def put(self, key, value):
        try:
            await self.redis.set(self.prefix + str(key), value, ex=self.ttl)
        except RedisError:
            pass

    async def invalidate(self, key):
        try:
            await self.redis.delete(self.prefix + str(key))
        except RedisError:
            pass
