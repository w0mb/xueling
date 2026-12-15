from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Query, Request

from src.api.dependencies import UserIdDep
from .schemas import PrivateProfile, ProfilePatch, PublicProfile, Review, ReviewInput, Stay
from .service import ProfileService

router = APIRouter()


async def service(request: Request):
    return request.app.state.service


Profiles = Annotated[ProfileService, Depends(service)]
Offset = Annotated[int, Query(ge=0)]
Limit = Annotated[int, Query(ge=1, le=100)]


@router.get("/profiles/me", response_model=PrivateProfile)
async def mine(uid: UserIdDep, profiles: Profiles):
    return await profiles.me(uid)


@router.patch("/profiles/me", response_model=PrivateProfile)
async def update(data: ProfilePatch, uid: UserIdDep, profiles: Profiles):
    return await profiles.me(uid, data.model_dump(mode="json", exclude_unset=True))


@router.get("/profiles/me/bookings", response_model=list[Stay])
async def history(uid: UserIdDep, profiles: Profiles, offset: Offset = 0, limit: Limit = 20):
    return await profiles.repo.history(uid, offset, limit)


@router.get("/profiles/{user_id}", response_model=PublicProfile)
async def public(user_id: UUID, profiles: Profiles):
    return await profiles.public(str(user_id))


@router.get("/profiles/{user_id}/reviews", response_model=list[Review])
async def reviews(user_id: UUID, profiles: Profiles, offset: Offset = 0, limit: Limit = 20):
    await profiles.public(str(user_id))
    return await profiles.repo.reviews(str(user_id), offset, limit)


@router.post("/reviews", response_model=Review, status_code=201)
async def review(data: ReviewInput, uid: UserIdDep, profiles: Profiles):
    return await profiles.review(uid, data)
