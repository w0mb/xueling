from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI, Request
from pymongo import AsyncMongoClient
from pymongo.errors import ConnectionFailure

from shared.core import Cache, setup_errors, Unavailable, ServiceError
from shared.oidc import Verifier
from src.api.profile.repo import ProfileRepository
from src.api.profile.router import router
from src.api.profile.service import ProfileService
from src.core.config import ProfileSettings


@asynccontextmanager
async def lifespan(app):
    settings = ProfileSettings()
    app.state.settings = settings
    cache = Cache(settings, "profile")
    async with AsyncMongoClient(settings.mongo_url, serverSelectionTimeoutMS=3000) as client:
        async with httpx.AsyncClient(timeout=4) as http:
            app.state.http = http
            app.state.verifier = Verifier(settings, http)
            repo = ProfileRepository(client.get_default_database())
            await repo.indexes()
            app.state.service = ProfileService(repo, cache)
            try:
                yield
            finally:
                await cache.redis.aclose()


app = FastAPI(title="Xueling Profiles", lifespan=lifespan)
setup_errors(app)
app.include_router(router)


@app.exception_handler(ConnectionFailure)
async def mongo_failure(request, exc):
    return await app.exception_handlers[ServiceError](request, Unavailable())


@app.get("/health/ready")
async def ready(request: Request):
    await request.app.state.service.repo.db.command("ping")
    return {"status": "ok"}
