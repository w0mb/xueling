"""Private booking messages."""
import sqlalchemy as sa
from alembic import op

revision = "a18d6a86f322"
down_revision = "def904ab02aa"


def upgrade():
    op.create_table(
        "chat_messages",
        sa.Column("id", sa.Integer, primary_key=True),
        sa.Column("booking_id", sa.Integer, sa.ForeignKey("bookings.id"), nullable=False),
        sa.Column("sender", sa.String, nullable=False),
        sa.Column("body", sa.String, nullable=False),
        sa.Column("sent_at", sa.String, nullable=False),
    )
    op.create_index("ix_chat_booking_id", "chat_messages", ["booking_id", "id"])


def downgrade():
    op.drop_table("chat_messages")
