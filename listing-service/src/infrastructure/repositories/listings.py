from src.domain.entities import Listing, ListingData
from src.infrastructure.models import Listing as ListingOrm
from .base import BaseRepository, DataMapper


class ListingsRepository(BaseRepository[Listing]):
    model = ListingOrm
    mapper = DataMapper(Listing)

    async def get_filtered(self, owner: str | None):
        filters = () if owner is None else (ListingOrm.owner == owner,)
        return await self._fetch(*filters, order_by=(ListingOrm.id.desc(),))

    async def add(self, data: ListingData, owner: str):
        return await self._insert(owner=owner, **data.model_dump())
