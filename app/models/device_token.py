"""
Device token model for native push notifications (APNs).

One row per physical app install. Tokens are unique across users: if a device
signs in as a different user, the row is reassigned rather than duplicated, so
the previous user stops receiving that device's notifications.
"""

from datetime import datetime, timezone

from sqlalchemy import Boolean, DateTime, ForeignKey, String
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db import Base
from app.models.base import TimestampMixin


class DeviceToken(Base, TimestampMixin):
    """An APNs device token registered by a signed-in native app."""

    __tablename__ = "device_tokens"

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )

    token: Mapped[str] = mapped_column(String(200), unique=True, nullable=False, index=True)
    platform: Mapped[str] = mapped_column(String(10), nullable=False, default="ios")  # ios | macos
    # APNs has separate sandbox and production endpoints, and a token only
    # works against the one it was issued for (dev-signed builds = sandbox,
    # TestFlight / App Store = production).
    environment: Mapped[str] = mapped_column(String(12), nullable=False, default="production")
    bundle_id: Mapped[str | None] = mapped_column(String(200), nullable=True)
    device_name: Mapped[str | None] = mapped_column(String(100), nullable=True)

    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    last_registered_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), nullable=False
    )

    user = relationship("User")

    def __repr__(self) -> str:
        return f"<DeviceToken {self.platform}/{self.environment} user={self.user_id} active={self.is_active}>"
