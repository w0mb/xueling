from contextlib import asynccontextmanager

from fastapi import FastAPI
from sqlalchemy.exc import OperationalError
from sqlalchemy.ext.asyncio import async_sessionmaker

from src.domain.exceptions import DomainError
from src.infrastructure.database import Settings, create_database
from src.presentation.api import router
from src.presentation.errors import database_error, domain_error


def create_app(settings: Settings | None = None):
    @asynccontextmanager
    async def lifespan(app):
        engine = create_database(settings or Settings())
        app.state.session_factory = async_sessionmaker(engine, expire_on_commit=False)
        try:
            yield
        finally:
            await engine.dispose()

    app = FastAPI(title="Xueling · Lodging", version="1.0", lifespan=lifespan)
    app.include_router(router)
    app.add_exception_handler(DomainError, domain_error)
    app.add_exception_handler(OperationalError, database_error)
    return app


app = create_app()
