from aio_pika import ExchangeType


async def topology(channel):
    exchange = await channel.declare_exchange("xueling", ExchangeType.TOPIC, durable=True)
    dead = await channel.declare_queue("profile.dead", durable=True)
    queue = await channel.declare_queue("profile.events", durable=True, arguments={
        "x-dead-letter-exchange": "", "x-dead-letter-routing-key": dead.name,
    })
    for name in ("user.registered.v1", "user.blocked.v1", "booking.status_changed.v1"):
        await queue.bind(exchange, routing_key=name)
    retry = await channel.declare_queue("profile.retry", durable=True, arguments={
        "x-message-ttl": 5000, "x-dead-letter-exchange": "",
        "x-dead-letter-routing-key": queue.name,
    })
    return exchange, queue, retry, dead
