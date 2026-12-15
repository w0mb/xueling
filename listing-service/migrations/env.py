from alembic import context
from sqlalchemy import create_engine
from src.infrastructure.database import Settings
from src.infrastructure.models import Base

engine = create_engine(Settings().url)


def migrate(connection=None):
    context.configure(
        connection=connection,
        url=engine.url,
        target_metadata=Base.metadata,
        literal_binds=connection is None,
    )
    with context.begin_transaction():
        context.run_migrations()


if context.is_offline_mode():
    migrate()
else:
    with engine.begin() as connection:
        migrate(connection)
    engine.dispose()
