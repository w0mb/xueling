from src.domain.entities import DecisionStatus, StayData
from src.domain.exceptions import BookingConflict, InvalidStay
from src.domain.rules import today, validate_decision, validate_stay
from .base import BaseService


class BookingService(BaseService):
    async def get_bookings(self, user: str, host: bool):
        return await self.db.bookings.get_filtered(user, host)

    async def create_booking(self, listing_id: int, data: StayData, user: str):
        if not today() <= data.arrival < data.departure:
            raise InvalidStay("invalid_dates")
        await self.db.begin_write()
        listing = await self.db.listings.get_one(listing_id)
        validate_stay(listing, data, user)
        if await self.db.bookings.conflicts(listing_id, data, user):
            raise BookingConflict("unavailable")
        booking = await self.db.bookings.add(data, listing, user)
        await self.db.commit()
        return booking

    async def decide(self, booking_id: int, status: DecisionStatus, user: str):
        await self.db.begin_write()
        booking = await self.db.bookings.get_one(booking_id)
        validate_decision(booking, status, user)
        if status == "confirmed":
            if await self.db.bookings.conflicts(booking.listing.id, booking):
                raise BookingConflict("unavailable")
            await self.db.bookings.decline_overlapping(booking)
        await self.db.bookings.set_status(booking.id, status)
        await self.db.commit()
        return booking.model_copy(update={"status": status})
