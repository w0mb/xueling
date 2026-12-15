from datetime import date, datetime, timedelta, timezone

from .entities import Booking, DecisionStatus, Listing, StayData
from .exceptions import BookingConflict, Forbidden, InvalidStay


def today() -> date:
    return datetime.now(timezone(timedelta(hours=7))).date()


def validate_stay(listing: Listing, stay: StayData, guest: str):
    if listing.owner == guest:
        raise Forbidden("own_listing")
    if stay.guests > listing.capacity:
        raise InvalidStay("capacity")


def validate_decision(booking: Booking, status: DecisionStatus, user: str):
    actor = booking.guest if status == "cancelled" else booking.listing.owner
    if actor != user:
        raise Forbidden("forbidden")
    if booking.status != "pending":
        raise BookingConflict("already_decided")
    if status == "confirmed" and booking.arrival < today():
        raise BookingConflict("expired")
