from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI, Request
from sqlalchemy import text
from sqlalchemy.exc import InterfaceError, OperationalError, TimeoutError as PoolTimeout
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from shared.core import Cache, setup_errors, Unavailable, ServiceError
from shared.oidc import Verifier
from src.core.config import AuthSettings
from src.modules.sessions.router import router
from src.modules.sessions.native import NativeAuth


@asynccontextmanager
async def lifespan(app):
    settings = AuthSettings()
    engine = create_async_engine(settings.database_url, pool_pre_ping=True, pool_timeout=3,
                                 connect_args={"timeout": 3})
    app.state.factory = async_sessionmaker(engine, expire_on_commit=False)
    app.state.cache = Cache(settings, "auth")
    async with httpx.AsyncClient(timeout=3) as http:
        app.state.verifier = Verifier(settings, http)
        app.state.native = NativeAuth(settings, http)
        try:
            yield
        finally:
            await app.state.cache.redis.aclose()
            await engine.dispose()


app = FastAPI(title="Xueling Auth", lifespan=lifespan)
setup_errors(app)
app.include_router(router)


@app.exception_handler(OSError)
@app.exception_handler(PoolTimeout)
@app.exception_handler(OperationalError)
@app.exception_handler(InterfaceError)
async def database_failure(request, exc):
    return await app.exception_handlers[ServiceError](request, Unavailable())


@app.get("/health/ready")
async def ready(request: Request):
    async with request.app.state.factory() as session:
        await session.execute(text("SELECT id FROM users LIMIT 1"))
    return {"status": "ok"}
