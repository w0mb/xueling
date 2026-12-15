from sqlalchemy import func, select

from src.infrastructure.models import ExternalIdentity, User


class UsersRepository:
    def __init__(self, session):
        self.session = session

    async def find(self, identity, lock=False):
        query = select(User).join(ExternalIdentity).where(
            ExternalIdentity.issuer == identity.issuer,
            ExternalIdentity.subject == identity.subject,
        )
        if lock:
            query = query.with_for_update(of=User)
        return await self.session.scalar(query)

    async def register(self, identity):
        # Serialize first logins before the identity row exists.
        key = identity.issuer + "|" + identity.subject
        await self.session.execute(select(func.pg_advisory_xact_lock(func.hashtextextended(key, 0))))
        user = await self.find(identity, lock=True)
        if user:
            return user, False
        user = User()
        self.session.add(user)
        await self.session.flush()
        self.session.add(ExternalIdentity(issuer=identity.issuer, subject=identity.subject,
                                          user_id=user.id))
        return user, True

    async def by_id(self, uid):
        return await self.session.get(User, uid, with_for_update=True)
