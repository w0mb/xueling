from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import DateTime, ForeignKey, UniqueConstraint, func
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column


class Base(DeclarativeBase):
    pass


class User(Base):
    __tablename__ = "users"
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    blocked: Mapped[bool] = mapped_column(default=False)
    role: Mapped[str] = mapped_column(default="member")
    version: Mapped[int] = mapped_column(default=1)


class ExternalIdentity(Base):
    __tablename__ = "external_identities"
    issuer: Mapped[str] = mapped_column(primary_key=True)
    subject: Mapped[str] = mapped_column(primary_key=True)
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"), index=True)


class Credential(Base):
    __tablename__ = "credentials"
    email: Mapped[str] = mapped_column(primary_key=True)
    subject: Mapped[UUID] = mapped_column(unique=True, default=uuid4)
    password_hash: Mapped[str]


class Session(Base):
    __tablename__ = "sessions"
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"), primary_key=True)
    sid: Mapped[str] = mapped_column(primary_key=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    revoked: Mapped[bool] = mapped_column(default=False)


class Outbox(Base):
    __tablename__ = "outbox"
    __table_args__ = (UniqueConstraint("aggregate_id", "version"),)
    event_id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    aggregate_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    version: Mapped[int]
    event_type: Mapped[str]
    correlation_id: Mapped[str]
    payload: Mapped[dict] = mapped_column(JSONB)
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    published: Mapped[bool] = mapped_column(default=False, index=True)
