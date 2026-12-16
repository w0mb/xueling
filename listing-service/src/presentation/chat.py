import asyncio
from datetime import datetime, timezone

from fastapi import APIRouter, WebSocket, WebSocketDisconnect
from shared.core import ServiceError, Unauthorized
from shared.session import session_user
from sqlalchemy import select

from src.infrastructure.models import Booking, ChatMessage

chat_router = APIRouter()


async def authenticate(socket):
    state = socket.app.state
    header = socket.headers.get("authorization", "")
    scheme, _, token = header.partition(" ")
    if scheme.lower() != "bearer" or not token:
        raise Unauthorized()
    await state.verifier.verify(token)
    return await session_user(state, header)


async def receive(socket, inbox):
    while True:
        frame = await socket.receive()
        await inbox.put(frame)
        if frame["type"] == "websocket.disconnect":
            return


async def deliver(socket, booking_id, user, cursor):
    query = select(ChatMessage).where(ChatMessage.booking_id == booking_id)
    if cursor is None:
        query = query.order_by(ChatMessage.id.desc()).limit(100)
    else:
        query = query.where(ChatMessage.id > cursor).order_by(ChatMessage.id).limit(100)
    async with socket.app.state.session_factory() as session:
        rows = (await session.scalars(query)).all()
    if cursor is None:
        rows.reverse()
    if rows or cursor is None:
        await socket.send_json({
            "messages": [
                {"id": row.id, "mine": row.sender == user,
                 "text": row.body, "sent_at": row.sent_at}
                for row in rows
            ],
        })
    return rows[-1].id if rows else cursor or 0


@chat_router.websocket("/bookings/{booking_id}/chat")
async def chat(socket: WebSocket, booking_id: int):
    state = socket.app.state
    try:
        user = await authenticate(socket)
    except ServiceError:
        await socket.close(code=1008)
        return
    async with state.session_factory() as session:
        booking = await session.get(Booking, booking_id)
        if not booking or user not in (booking.guest, booking.listing.owner):
            await socket.close(code=1008)
            return

    await socket.accept()
    # Subscribe before reading history. Committed IDs deduplicate racing notifications.
    room = state.chat_rooms.setdefault(booking_id, set())
    inbox = asyncio.Queue(maxsize=32)
    room.add(inbox)
    reader = asyncio.create_task(receive(socket, inbox))
    try:
        cursor = await deliver(socket, booking_id, user, None)
        while True:
            try:
                frame = await asyncio.wait_for(inbox.get(), timeout=25)
            except TimeoutError:
                frame = None
            if frame and frame["type"] == "websocket.disconnect":
                return
            if await authenticate(socket) != user:
                raise Unauthorized()
            if frame:
                body = (frame.get("text") or "").strip()
                if not 1 <= len(body) <= 2000:
                    await socket.close(code=1008)
                    return
                async with state.session_factory.begin() as session:
                    session.add(ChatMessage(
                        booking_id=booking_id, sender=user, body=body,
                        sent_at=datetime.now(timezone.utc).isoformat(),
                    ))
                for peer in room:
                    if peer != inbox and not peer.full():
                        peer.put_nowait(None)
                await socket.send_json({"saved": True})
            cursor = await deliver(socket, booking_id, user, cursor)
    except ServiceError:
        await socket.close(code=1008)
    except WebSocketDisconnect:
        pass
    finally:
        room.remove(inbox)
        if not room:
            del state.chat_rooms[booking_id]
        reader.cancel()
        await asyncio.gather(reader, return_exceptions=True)
