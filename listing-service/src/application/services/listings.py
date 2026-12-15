from src.domain.entities import ListingData
from .base import BaseService


class ListingService(BaseService):
    async def list_for(self, user: str, mine: bool):
        return await self.db.listings.get_filtered(user if mine else None)

    async def publish(self, data: ListingData, user: str):
        listing = await self.db.listings.add(data, user)
        await self.db.commit()
        return listing
