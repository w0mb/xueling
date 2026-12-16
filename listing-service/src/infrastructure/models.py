from datetime import date

from sqlalchemy import CheckConstraint, ForeignKey, Index
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship


class Base(DeclarativeBase):
    pass


class Listing(Base):
    __tablename__ = "listings"
    __table_args__ = (
        CheckConstraint("price > 0 AND capacity > 0", name="positive_values"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    owner: Mapped[str] = mapped_column(index=True)
    title: Mapped[str]
    area: Mapped[str]
    description: Mapped[str]
    price: Mapped[int]
    capacity: Mapped[int]


class Booking(Base):
    __tablename__ = "bookings"
    __table_args__ = (
        CheckConstraint("departure > arrival AND guests > 0", name="valid_stay"),
        CheckConstraint(
            "status IN ('pending','confirmed','declined','cancelled')",
            name="valid_status",
        ),
        Index("ix_stays", "listing_id", "status", "arrival", "departure"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    listing_id: Mapped[int] = mapped_column(ForeignKey("listings.id"))
    listing: Mapped[Listing] = relationship(lazy="joined")
    guest: Mapped[str] = mapped_column(index=True)
    arrival: Mapped[date]
    departure: Mapped[date]
    guests: Mapped[int]
    contact: Mapped[str]
    status: Mapped[str] = mapped_column(default="pending")


class ChatMessage(Base):
    __tablename__ = "chat_messages"
    __table_args__ = (Index("ix_chat_booking_id", "booking_id", "id"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    booking_id: Mapped[int] = mapped_column(ForeignKey("bookings.id"))
    sender: Mapped[str]
    body: Mapped[str]
    sent_at: Mapped[str]
