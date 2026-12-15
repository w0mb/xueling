from sqlalchemy import update
from sqlalchemy.dialects.postgresql import insert

from src.infrastructure.models import Session


class SessionsRepository:
    def __init__(self, session):
        self.session = session

    async def open(self, uid, sid):
        await self.session.execute(insert(Session).values(user_id=uid, sid=sid)
                                   .on_conflict_do_nothing())
        return await self.get(uid, sid)

    async def get(self, uid, sid):
        return await self.session.get(Session, (uid, sid))

    async def revoke_all(self, uid):
        await self.session.execute(update(Session).where(Session.user_id == uid)
                                   .values(revoked=True))
