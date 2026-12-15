from src.modules.users.repository import UsersRepository
from src.modules.sessions.repository import SessionsRepository
from .models import Outbox


class DBManager:
    def __init__(self, factory):
        self.factory = factory

    async def __aenter__(self):
        self.session = self.factory()
        self.users = UsersRepository(self.session)
        self.sessions = SessionsRepository(self.session)
        return self

    def emit(self, user, event_type, correlation_id):
        self.session.add(Outbox(aggregate_id=user.id, version=user.version,
                                event_type=event_type, correlation_id=correlation_id,
                                payload={"user_id": str(user.id), "blocked": user.blocked}))

    async def commit(self):
        await self.session.commit()

    async def __aexit__(self, *args):
        await self.session.close()
