import asyncio
import json
import logging

import aio_pika
from sqlalchemy import select
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from shared.events import topology
from src.core.config import AuthSettings
from src.infrastructure.models import Outbox


async def publish_one(factory, exchange):
    async with factory.begin() as session:
        event = await session.scalar(
            select(Outbox).where(Outbox.published.is_(False))
            .order_by(Outbox.occurred_at).limit(1).with_for_update(skip_locked=True)
        )
        if event is None:
            return False
        envelope = {
            "event_id": str(event.event_id), "aggregate_id": str(event.aggregate_id),
            "version": event.version, "occurred_at": event.occurred_at.isoformat(),
            "correlation_id": event.correlation_id, "payload": event.payload,
            "event_type": event.event_type,
        }
        message = aio_pika.Message(json.dumps(envelope).encode(), content_type="application/json",
                                   message_id=str(event.event_id),
                                   delivery_mode=aio_pika.DeliveryMode.PERSISTENT)
        await exchange.publish(message, routing_key=event.event_type, mandatory=True, timeout=5)
        event.published = True
        return True


async def run():
    settings = AuthSettings()
    engine = create_async_engine(settings.database_url, pool_pre_ping=True)
    factory = async_sessionmaker(engine)
    while True:
        try:
            async with await aio_pika.connect(settings.amqp_url, timeout=5) as conn:
                channel = await conn.channel(publisher_confirms=True, on_return_raises=True)
                exchange, *_ = await topology(channel)
                while not conn.is_closed:
                    if not await publish_one(factory, exchange):
                        await asyncio.sleep(1)
        except Exception as exc:
            logging.warning("Outbox retry: %s", type(exc).__name__)
            await asyncio.sleep(3)


if __name__ == "__main__":
    asyncio.run(run())
