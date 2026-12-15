from datetime import datetime, timezone

from shared.core import ServiceError
from .schemas import PublicProfile, PrivateProfile


class ProfileService:
    def __init__(self, repo, cache):
        self.repo = repo
        self.cache = cache

    async def me(self, uid, changes=None):
        data = await self.repo.save(uid, changes or {}) if changes else await self.repo.find(uid)
        if not data:
            data = await self.repo.save(uid, {})
        if changes:
            await self.cache.invalidate(uid)
        return PrivateProfile.model_validate({**data, **await self.repo.summary(uid)})

    async def public(self, uid):
        cached = await self.cache.get(uid)
        if cached:
            return PublicProfile.model_validate_json(cached)
        data = await self.repo.find(uid)
        if not data or data.get("blocked"):
            raise ServiceError(404, "profile_not_found")
        profile = PublicProfile.model_validate({**data, **await self.repo.summary(uid)})
        await self.cache.put(uid, profile.model_dump_json())
        return profile

    async def review(self, uid, data):
        booking = await self.repo.booking(str(data.booking_id))
        if not booking or uid not in (booking["guest_id"], booking["host_id"]):
            raise ServiceError(404, "booking_not_found")
        if booking["status"] != "completed":
            raise ServiceError(409, "stay_incomplete")
        recipient = booking["host_id"] if uid == booking["guest_id"] else booking["guest_id"]
        if recipient == uid:
            raise ServiceError(403, "self_review")
        review = {**data.model_dump(mode="json"), "recipient_id": recipient,
                  "author_id": uid, "created_at": datetime.now(timezone.utc).isoformat()}
        if not await self.repo.add_review(review):
            raise ServiceError(409, "duplicate_review")
        await self.cache.invalidate(recipient)
        return review
