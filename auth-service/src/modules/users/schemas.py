from uuid import UUID
from pydantic import BaseModel


class Account(BaseModel):
    user_id: UUID
    role: str
