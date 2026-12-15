from pymongo import ReturnDocument
from pymongo.errors import DuplicateKeyError


class ProfileRepository:
    def __init__(self, db):
        self.db = db

    async def indexes(self):
        await self.db.reviews.create_index([("booking_id", 1), ("author_id", 1)],
                                           unique=True, name="one_review_v1")
        await self.db.reviews.create_index([("recipient_id", 1), ("created_at", -1)])
        for field in ("guest_id", "host_id"):
            await self.db.history.create_index([(field, 1), ("check_out", -1)])

    async def find(self, uid):
        return await self.db.profiles.find_one({"_id": uid})

    async def save(self, uid, changes):
        # A first login may precede the registration event.
        return await self.db.profiles.find_one_and_update(
            {"_id": uid}, {"$set": {"user_id": uid, **changes}}, upsert=True,
            return_document=ReturnDocument.AFTER,
        )

    async def summary(self, uid):
        pipeline = [{"$match": {"recipient_id": uid}},
                    {"$group": {"_id": None, "rating": {"$avg": "$rating"},
                                "reviews_count": {"$sum": 1}}}]
        cursor = await self.db.reviews.aggregate(pipeline)
        result = await cursor.to_list(length=1)
        completed = await self.db.history.count_documents({
            "status": "completed", "$or": [{"guest_id": uid}, {"host_id": uid}],
        })
        return {**(result[0] if result else {}), "completed": completed}

    async def history(self, uid, offset, limit):
        query = {"$or": [{"guest_id": uid}, {"host_id": uid}]}
        return await self.db.history.find(query).sort([("check_out", -1), ("_id", 1)]).skip(
            offset).limit(limit).to_list(length=limit)

    async def booking(self, bid):
        return await self.db.history.find_one({"_id": bid})

    async def add_review(self, data):
        try:
            await self.db.reviews.insert_one(data)
            return True
        except DuplicateKeyError:
            return False

    async def reviews(self, uid, offset, limit):
        return await self.db.reviews.find({"recipient_id": uid}).sort(
            [("created_at", -1), ("_id", 1)]).skip(offset).limit(limit).to_list(length=limit)

    async def project(self, collection, uid, version, fields):
        try:
            await self.db[collection].update_one(
                {"_id": uid, "$or": [{"version": {"$lt": version}},
                                     {"version": {"$exists": False}}]},
                {"$set": {**fields, "version": version}}, upsert=True,
            )
        except DuplicateKeyError:
            # An equal or newer version already occupies this _id.
            if not await self.db[collection].find_one({"_id": uid, "version": {"$gte": version}}):
                raise
