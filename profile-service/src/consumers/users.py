import asyncio
import json
import logging
import sys
from uuid import UUID

import aio_pika
from pymongo import AsyncMongoClient

from shared.core import Cache
from shared.events import topology
from src.api.profile.repo import ProfileRepository
from src.api.profile.schemas import Stay
from src.core.config import ProfileSettings


async def project(event, repo, cache):
    aggregate = str(UUID(event["aggregate_id"]))
    version = event["version"]
    if type(version) is not int or version < 1:
        raise ValueError("Invalid version")
    kind = event["event_type"]
    if kind in ("user.registered.v1", "user.blocked.v1"):
        await repo.project("profiles", aggregate, version, {
            "user_id": aggregate, "blocked": kind == "user.blocked.v1",
        })
        await cache.invalidate(aggregate)
    elif kind == "booking.status_changed.v1":
        stay = Stay.model_validate(event["payload"]).model_dump(mode="json")
        if stay["booking_id"] != aggregate:
            raise ValueError("Invalid booking ID")
        await repo.project("history", aggregate, version, stay)
        for uid in (stay["guest_id"], stay["host_id"]):
            await cache.invalidate(uid)
    else:
        raise ValueError("Unknown event")


async def forward(channel, msg, queue, attempts):
    await channel.default_exchange.publish(aio_pika.Message(
        msg.body, message_id=msg.message_id, headers={"attempts": attempts},
        delivery_mode=aio_pika.DeliveryMode.PERSISTENT,
    ), routing_key=queue.name, mandatory=True, timeout=5)
    await msg.ack()


async def consume(settings, repo, cache, replay):
    async with await aio_pika.connect(settings.amqp_url, timeout=5) as conn:
        channel = await conn.channel(publisher_confirms=True, on_return_raises=True)
        await channel.set_qos(prefetch_count=8)
        _, queue, retry, dead = await topology(channel)
        if replay:
            for _ in range(dead.declaration_result.message_count):
                msg = await dead.get(fail=False)
                if msg is None:
                    break
                await forward(channel, msg, queue, 0)
            return
        async with queue.iterator() as messages:
            async for msg in messages:
                try:
                    await project(json.loads(msg.body), repo, cache)
                except Exception as exc:
                    logging.warning("Projection failed: %s", type(exc).__name__)
                    attempts = msg.headers.get("attempts", 0)
                    if attempts >= 3:
                        await msg.reject(requeue=False)
                    else:
                        await forward(channel, msg, retry, attempts + 1)
                else:
                    await msg.ack()


async def run():
    settings = ProfileSettings()
    replay = "--replay" in sys.argv
    cache = Cache(settings, "profile")
    async with AsyncMongoClient(settings.mongo_url, serverSelectionTimeoutMS=3000) as client:
        repo = ProfileRepository(client.get_default_database())
        try:
            while True:
                try:
                    await consume(settings, repo, cache, replay)
                    if replay:
                        return
                except Exception as exc:
                    if replay:
                        raise
                    logging.warning("Consumer retry: %s", type(exc).__name__)
                await asyncio.sleep(3)
        finally:
            await cache.redis.aclose()


if __name__ == "__main__":
    asyncio.run(run())
