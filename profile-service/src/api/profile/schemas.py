from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, HttpUrl, model_validator


class ProfilePatch(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    name: str | None = Field(default=None, min_length=1, max_length=80)
    bio: str | None = Field(default=None, max_length=1200)
    avatar: HttpUrl | None = None
    language: Literal["ru", "zh", "automatic"] | None = None
    theme: Literal["system", "dark", "light"] | None = None

    @model_validator(mode="after")
    def check_fields(self):
        if not self.model_fields_set or any(
            getattr(self, field) is None for field in self.model_fields_set - {"avatar"}
        ):
            raise ValueError("Provide non-null profile fields")
        if self.avatar and self.avatar.scheme != "https":
            raise ValueError("HTTPS required")
        return self


class PublicProfile(BaseModel):
    user_id: UUID
    name: str = ""
    bio: str = ""
    avatar: str | None = None
    rating: float | None = None
    reviews_count: int = 0
    completed: int = 0


class PrivateProfile(PublicProfile):
    language: str = "automatic"
    theme: str = "system"


class ReviewInput(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    booking_id: UUID
    rating: int = Field(strict=True, ge=1, le=5)
    text: str = Field(default="", max_length=2000)


class Review(BaseModel):
    author_id: UUID
    rating: int
    text: str
    created_at: str


class Stay(BaseModel):
    booking_id: UUID
    listing_id: UUID
    check_in: str
    check_out: str
    status: str
    guest_id: UUID
    host_id: UUID
