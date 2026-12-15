from shared.core import ServiceError


class UserService:
    def __init__(self, db, cache):
        self.db = db
        self.cache = cache

    async def block(self, uid, request_id):
        user = await self.db.users.by_id(uid)
        if not user:
            raise ServiceError(404, "user_not_found")
        if user.blocked:
            return
        old_key = f"{uid}:{user.version}"
        user.blocked = True
        user.version += 1
        await self.db.sessions.revoke_all(uid)
        self.db.emit(user, "user.blocked.v1", request_id)
        await self.db.commit()
        await self.cache.invalidate(old_key)
