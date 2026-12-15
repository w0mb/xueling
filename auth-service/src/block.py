import argparse
import asyncio
from uuid import UUID, uuid4

from shared.core import Cache
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from src.core.config import AuthSettings
from src.infrastructure.db_manager import DBManager
from src.modules.users.service import UserService


async def block(uid):
    settings = AuthSettings()
    cache = Cache(settings, "auth")
    engine = create_async_engine(settings.database_url)
    try:
        async with DBManager(async_sessionmaker(engine, expire_on_commit=False)) as db:
            await UserService(db, cache).block(uid, uuid4().hex)
    finally:
        await cache.redis.aclose()
        await engine.dispose()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Block account and revoke sessions")
    parser.add_argument("user_id", type=UUID)
    asyncio.run(block(parser.parse_args().user_id))
