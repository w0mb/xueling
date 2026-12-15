import re

from src.domain.exceptions import NotFound
from src.domain.entities import Listing, ListingData
from src.infrastructure.models import Listing as ListingOrm
from .base import BaseRepository, DataMapper


ACCOUNT_ID = r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"


class ListingsRepository(BaseRepository[Listing]):
    model = ListingOrm
    mapper = DataMapper(Listing)

    async def get_one(self, id: int) -> Listing:
        listing = await super().get_one(id)
        if not re.fullmatch(ACCOUNT_ID, listing.owner):
            raise NotFound("not_found")
        return listing

    async def get_filtered(self, owner: str | None):
        # Old device hashes have no verified account owner.
        visible = ListingOrm.owner.regexp_match(ACCOUNT_ID) if owner is None else ListingOrm.owner == owner
        return await self._fetch(visible, order_by=(ListingOrm.id.desc(),))

    async def add(self, data: ListingData, owner: str):
        return await self._insert(owner=owner, **data.model_dump())
