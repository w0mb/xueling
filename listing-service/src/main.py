from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI
from shared.core import OidcSettings, setup_errors
from shared.oidc import Verifier
from sqlalchemy.exc import OperationalError
from sqlalchemy.ext.asyncio import async_sessionmaker

from src.domain.exceptions import DomainError
from src.infrastructure.database import Settings, create_database
from src.presentation.api import router
from src.presentation.chat import chat_router
from src.presentation.errors import database_error, domain_error


class AuthSettings(OidcSettings):
    auth_url: str


def create_app(settings: Settings | None = None):
    @asynccontextmanager
    async def lifespan(app):
        app.state.settings = AuthSettings()
        app.state.chat_rooms = {}
        engine = create_database(settings or Settings())
        app.state.session_factory = async_sessionmaker(engine, expire_on_commit=False)
        try:
            async with httpx.AsyncClient(timeout=4, trust_env=False) as http:
                app.state.http = http
                app.state.verifier = Verifier(app.state.settings, http)
                yield
        finally:
            await engine.dispose()

    app = FastAPI(title="Xueling · Lodging", version="1.0", lifespan=lifespan)
    setup_errors(app)
    app.include_router(router)
    app.include_router(chat_router)
    app.add_exception_handler(DomainError, domain_error)
    app.add_exception_handler(OperationalError, database_error)
    return app


app = create_app()
