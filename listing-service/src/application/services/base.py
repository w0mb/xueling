from src.application.ports import UnitOfWork


class BaseService:
    def __init__(self, db: UnitOfWork):
        self.db = db
