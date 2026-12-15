from sqlalchemy import select, text
from sqlalchemy.ext.asyncio import async_sessionmaker

from .models import Booking, Listing
from .repositories.bookings import BookingsRepository
from .repositories.listings import ListingsRepository


class DBManager:
    def __init__(self, session_factory: async_sessionmaker):
        self.session_factory = session_factory

    async def __aenter__(self):
        self.session = self.session_factory()
        self.listings = ListingsRepository(self.session)
        self.bookings = BookingsRepository(self.session)
        return self

    async def __aexit__(self, *args):
        try:
            await self.session.rollback()
        finally:
            await self.session.close()

    async def begin_write(self):
        # Serialize availability checks and updates on SQLite.
        await self.session.execute(text("BEGIN IMMEDIATE"))

    async def commit(self):
        await self.session.commit()

    async def check_ready(self):
        await self.session.execute(select(Listing.id, Booking.id).outerjoin(Booking).limit(1))
