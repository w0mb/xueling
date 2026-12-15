from pathlib import Path

from pydantic_settings import BaseSettings
from sqlalchemy import URL, event
from sqlalchemy.ext.asyncio import create_async_engine


class Settings(BaseSettings):
    listings_db: Path = Path(__file__).resolve().parents[2] / "listings.db"

    @property
    def url(self):
        return URL.create("sqlite", database=str(self.listings_db))


def create_database(settings: Settings):
    engine = create_async_engine(settings.url.set(drivername="sqlite+aiosqlite"),
                                 connect_args={"timeout": 10})

    @event.listens_for(engine.sync_engine, "connect")
    def enable_foreign_keys(connection, _):
        cursor = connection.cursor()
        cursor.execute("PRAGMA foreign_keys=ON")
        cursor.close()

    return engine
