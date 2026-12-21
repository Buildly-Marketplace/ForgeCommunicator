"""
Who gets notified when a message is posted, shared by every way a message can
arrive: the web composer, the native/mobile API, the Slack webhook and AI
coding agents. Keeping this in one place is what makes a message from any
source reach the same people on every device (web push and APNs).

Rules:
- DM: every other member of the channel.
- @mention: the mentioned workspace member (any channel type they can see).
- Opt-in: members who turned on "notify me for all messages" get top-level
  messages in public channels.
Nobody is notified about their own message, and nobody is notified twice.
"""

import asyncio
import logging
import re

from sqlalchemy import select

from app.db import async_session_maker
from app.models.channel import Channel
from app.models.membership import ChannelMembership, Membership
from app.models.user import User
from app.models.workspace import Workspace
from app.services.push import push_service

logger = logging.getLogger(__name__)

MENTION_PATTERN = re.compile(r"@(\w+(?:\s+\w+)?)", re.IGNORECASE)

# Fire-and-forget tasks must be referenced or the event loop may drop them.
_background_tasks: set[asyncio.Task] = set()


def clean_channel_label(name: str) -> str:
    """Bridged channels are stored as "SLACK:<name>"; show the real name."""
    for prefix in ("SLACK:", "DISCORD:"):
        if name.upper().startswith(prefix):
            return name[len(prefix):].strip() or name
    return name


async def notify_message_recipients(
    *,
    message_id: int,
    channel_id: int,
    workspace_id: int,
    sender_user_id: int | None,
    sender_name: str,
    body: str,
    parent_id: int | None = None,
) -> None:
    """Send push notifications for one new message. Never raises.

    `sender_user_id` is None for messages that don't come from a Forge user
    (Slack, AI agents); in that case no recipient is excluded as "the sender".
    """
    preview = (body or "")[:100]
    try:
        async with async_session_maker() as db:
            channel = (
                await db.execute(select(Channel).where(Channel.id == channel_id))
            ).scalar_one_or_none()
            if channel is None:
                return

            notified: set[int] = set()

            async def notify_once(user_id: int, send) -> None:
                if user_id in notified or user_id == sender_user_id:
                    return
                notified.add(user_id)
                await send(user_id)

            if channel.is_dm:
                workspace_name = (
                    await db.execute(select(Workspace.name).where(Workspace.id == workspace_id))
                ).scalar_one_or_none()
                member_ids = (
                    await db.execute(
                        select(ChannelMembership.user_id).where(ChannelMembership.channel_id == channel_id)
                    )
                ).scalars().all()
                for uid in member_ids:
                    await notify_once(
                        uid,
                        lambda u: push_service.notify_dm(
                            db=db,
                            recipient_user_id=u,
                            sender_name=sender_name,
                            workspace_id=workspace_id,
                            channel_id=channel_id,
                            message_preview=preview,
                            workspace_name=workspace_name,
                            message_id=message_id,
                        ),
                    )

            channel_label = clean_channel_label(channel.display_name)
            for mention in MENTION_PATTERN.findall(body or ""):
                mentioned = (
                    await db.execute(
                        select(User)
                        .join(Membership, Membership.user_id == User.id)
                        .where(
                            Membership.workspace_id == workspace_id,
                            User.display_name.ilike(f"%{mention}%"),
                        )
                    )
                ).scalars().first()
                if mentioned is None or mentioned.id in notified:
                    continue
                # Don't reveal a private channel's existence to someone who can't see it.
                if channel.is_private or channel.is_dm:
                    is_member = (
                        await db.execute(
                            select(ChannelMembership.id).where(
                                ChannelMembership.channel_id == channel_id,
                                ChannelMembership.user_id == mentioned.id,
                            )
                        )
                    ).first()
                    if is_member is None:
                        continue
                await notify_once(
                    mentioned.id,
                    lambda u: push_service.notify_mention(
                        db=db,
                        mentioned_user_id=u,
                        sender_name=sender_name,
                        channel_name=channel_label,
                        workspace_id=workspace_id,
                        channel_id=channel_id,
                        message_preview=preview,
                        message_id=message_id,
                    ),
                )

            if not channel.is_dm and not parent_id:
                opted_in = (
                    await db.execute(
                        select(Membership.user_id).where(
                            Membership.workspace_id == workspace_id,
                            Membership.notify_all_messages == True,  # noqa: E712
                        )
                    )
                ).scalars().all()
                if channel.is_private:
                    # Only people actually in a private channel may get previews of it.
                    channel_member_ids = set(
                        (
                            await db.execute(
                                select(ChannelMembership.user_id).where(
                                    ChannelMembership.channel_id == channel_id
                                )
                            )
                        ).scalars().all()
                    )
                    opted_in = [uid for uid in opted_in if uid in channel_member_ids]
                for uid in opted_in:
                    await notify_once(
                        uid,
                        lambda u: push_service.notify_channel_message(
                            db=db,
                            user_id=u,
                            sender_name=sender_name,
                            channel_name=channel_label,
                            workspace_id=workspace_id,
                            channel_id=channel_id,
                            message_preview=preview,
                            message_id=message_id,
                        ),
                    )
    except Exception as exc:  # a notification problem must never break messaging
        logger.error("Message notification error (message %s): %s", message_id, exc)


def schedule_message_notifications(**kwargs) -> None:
    """Fire-and-forget wrapper so callers don't wait on Apple/browser push services."""
    task = asyncio.create_task(notify_message_recipients(**kwargs))
    _background_tasks.add(task)
    task.add_done_callback(_background_tasks.discard)
