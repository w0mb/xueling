from datetime import date

from pydantic import BaseModel, ConfigDict, Field

from src.domain.entities import DecisionStatus


class ListingInput(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")
    title: str = Field(min_length=1, max_length=80)
    area: str = Field(min_length=1, max_length=120)
    description: str = Field(min_length=1, max_length=1500)
    price: int = Field(strict=True, ge=1, le=10000000)
    capacity: int = Field(strict=True, ge=1, le=100)


class ListingView(ListingInput):
    id: int


class Stay(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")
    arrival: date
    departure: date
    guests: int = Field(strict=True, ge=1, le=100)
    contact: str = Field(min_length=3, max_length=120)


class BookingView(Stay):
    id: int
    listing: ListingView
    status: str


class Decision(BaseModel):
    status: DecisionStatus
