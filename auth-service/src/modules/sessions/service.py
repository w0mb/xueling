from shared.core import ServiceError, Unauthorized
from src.modules.users.schemas import Account


def require_active(user):
    if user is None:
        raise Unauthorized()
    if user.blocked:
        raise ServiceError(403, "account_blocked")


class SessionService:
    def __init__(self, db, cache):
        self.db = db
        self.cache = cache

    async def login(self, identity, request_id):
        user, created = await self.db.users.register(identity)
        require_active(user)
        session = await self.db.sessions.open(user.id, identity.sid)
        if session.revoked:
            raise Unauthorized()
        if created:
            self.db.emit(user, "user.registered.v1", request_id)
        await self.db.commit()
        return Account(user_id=user.id, role=user.role)

    async def current(self, identity, *, use_cache=False):
        user = await self.db.users.find(identity)
        require_active(user)
        session = await self.db.sessions.get(user.id, identity.sid)
        if not session or session.revoked:
            raise Unauthorized()
        key = f"{user.id}:{user.version}"
        if use_cache:
            cached = await self.cache.get(key)
            if cached:
                return Account.model_validate_json(cached)
        account = Account(user_id=user.id, role=user.role)
        if use_cache:
            await self.cache.put(key, account.model_dump_json())
        return account

    async def logout(self, identity):
        account = await self.current(identity)
        session = await self.db.sessions.get(account.user_id, identity.sid)
        session.revoked = True
        await self.db.commit()
