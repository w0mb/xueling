from sqlalchemy import select, update

from src.domain.entities import Booking, DecisionStatus, Listing, StayData
from src.infrastructure.models import Booking as BookingOrm
from src.infrastructure.models import Listing as ListingOrm
from .base import BaseRepository, DataMapper


def overlapping(listing_id: int, stay: StayData):
    return (
        BookingOrm.listing_id == listing_id,
        BookingOrm.arrival < stay.departure,
        BookingOrm.departure > stay.arrival,
    )


class BookingsRepository(BaseRepository[Booking]):
    model = BookingOrm
    mapper = DataMapper(Booking)

    async def get_filtered(self, user: str, host: bool):
        actor = BookingOrm.listing.has(owner=user) if host else BookingOrm.guest == user
        return await self._fetch(actor, order_by=((BookingOrm.status == "pending").desc(),
                                                  BookingOrm.id.desc()))

    async def add(self, data: StayData, listing: Listing, guest: str):
        row = await self.session.get(ListingOrm, listing.id)
        return await self._insert(listing=row, guest=guest, **data.model_dump())

    async def conflicts(self, listing_id: int, stay: StayData, guest: str | None = None):
        condition = BookingOrm.status == "confirmed"
        if guest is not None:
            condition |= (BookingOrm.status == "pending") & (BookingOrm.guest == guest)
        query = select(BookingOrm.id).where(*overlapping(listing_id, stay), condition)
        return await self.session.scalar(query.limit(1)) is not None

    async def decline_overlapping(self, booking: Booking):
        await self.session.execute(
            update(BookingOrm)
            .where(*overlapping(booking.listing.id, booking),
                   BookingOrm.id != booking.id, BookingOrm.status == "pending")
            .values(status="declined")
        )

    async def set_status(self, id: int, status: DecisionStatus):
        await self.session.execute(update(BookingOrm).where(BookingOrm.id == id).values(status=status))
