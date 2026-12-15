from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from src.domain.exceptions import NotFound
from src.infrastructure.models import Base


class DataMapper[T: BaseModel]:
    def __init__(self, schema: type[T]):
        self.schema = schema

    def map_to_domain_entity(self, row: Base) -> T:
        return self.schema.model_validate(row, from_attributes=True)


class BaseRepository[T: BaseModel]:
    model: type[Base]
    mapper: DataMapper[T]

    def __init__(self, session: AsyncSession):
        self.session = session

    async def get_one(self, id: int) -> T:
        row = await self.session.get(self.model, id)
        if row is None:
            raise NotFound("not_found")
        return self.mapper.map_to_domain_entity(row)

    async def _fetch(self, *filters, order_by) -> list[T]:
        query = select(self.model).where(*filters).order_by(*order_by)
        rows = await self.session.scalars(query)
        return [self.mapper.map_to_domain_entity(row) for row in rows]

    async def _insert(self, **values) -> T:
        row = self.model(**values)
        self.session.add(row)
        await self.session.flush()
        return await self.get_one(row.id)
