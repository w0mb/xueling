from datetime import date
from typing import Literal

from pydantic import BaseModel

DecisionStatus = Literal["confirmed", "declined", "cancelled"]


class ListingData(BaseModel):
    title: str
    area: str
    description: str
    price: int
    capacity: int


class Listing(ListingData):
    id: int
    owner: str


class StayData(BaseModel):
    arrival: date
    departure: date
    guests: int
    contact: str


class Booking(StayData):
    id: int
    listing: Listing
    guest: str
    status: str
