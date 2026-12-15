from typing import Literal

from fastapi import APIRouter

from src.application.services.bookings import BookingService
from src.application.services.listings import ListingService
from src.domain.entities import ListingData, StayData
from shared.session import UserIdDep as UserDep
from .dependencies import DBDep
from .schemas import BookingView, Decision, ListingInput, ListingView, Stay

router = APIRouter()


@router.get("/health/ready")
async def ready(db: DBDep):
    await db.check_ready()
    return {"status": "ok"}


@router.get("/listings", response_model=list[ListingView])
async def listings(db: DBDep, user: UserDep, mine: bool = False):
    return await ListingService(db).list_for(user, mine)


@router.post("/listings", response_model=ListingView, status_code=201)
async def publish(data: ListingInput, db: DBDep, user: UserDep):
    return await ListingService(db).publish(ListingData(**data.model_dump()), user)


@router.post("/listings/{listing_id}/bookings", response_model=BookingView, status_code=201)
async def request_stay(listing_id: int, data: Stay, db: DBDep, user: UserDep):
    return await BookingService(db).create_booking(listing_id, StayData(**data.model_dump()), user)


@router.get("/bookings", response_model=list[BookingView])
async def bookings(db: DBDep, user: UserDep, role: Literal["host", "guest"]):
    return await BookingService(db).get_bookings(user, role == "host")


@router.patch("/bookings/{booking_id}", response_model=BookingView)
async def decide(booking_id: int, data: Decision, db: DBDep, user: UserDep):
    return await BookingService(db).decide(booking_id, data.status, user)
