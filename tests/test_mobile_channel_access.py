"""Access control for mobile API channel endpoints.

Private channels and DMs must only be reachable by their members. These tests
drive the endpoint functions directly with a scripted fake DB session (the
suite has no database), checking both the decision and which queries ran.
"""

import asyncio
from types import SimpleNamespace

import pytest
from fastapi import HTTPException

from app.routers import mobile_api


class _Result:
    def __init__(self, value):
        self._value = value

    def scalar_one_or_none(self):
        return self._value

    def first(self):
        return None if self._value is None else (self._value,)

    def all(self):
        return self._value or []

    def scalars(self):
        return SimpleNamespace(all=lambda: [])


class FakeDB:
    """Returns pre-scripted results, in order, for each execute() call."""

    def __init__(self, *results):
        self._results = list(results)
        self.added = []
        self.commits = 0

    async def execute(self, _stmt):
        assert self._results, "unexpected extra query"
        return _Result(self._results.pop(0))

    def add(self, obj):
        self.added.append(obj)

    async def commit(self):
        self.commits += 1


USER = SimpleNamespace(id=7)
WORKSPACE_MEMBER = SimpleNamespace(id=1)


def run(coro):
    return asyncio.run(coro)


def channel(**kw):
    return SimpleNamespace(id=2, workspace_id=1, is_private=False, is_dm=False, **kw)


def test_workspace_non_member_is_rejected():
    db = FakeDB(None)
    with pytest.raises(HTTPException) as e:
        run(mobile_api.require_channel_access(1, 2, USER, db))
    assert e.value.status_code == 403


def test_missing_channel_is_404():
    db = FakeDB(WORKSPACE_MEMBER, None)
    with pytest.raises(HTTPException) as e:
        run(mobile_api.require_channel_access(1, 2, USER, db))
    assert e.value.status_code == 404


def test_public_channel_needs_only_workspace_membership():
    db = FakeDB(WORKSPACE_MEMBER, channel())
    assert run(mobile_api.require_channel_access(1, 2, USER, db)).id == 2


@pytest.mark.parametrize("flags", [{"is_private": True}, {"is_dm": True}])
def test_private_channel_or_dm_rejects_non_member(flags):
    ch = channel()
    for k, v in flags.items():
        setattr(ch, k, v)
    db = FakeDB(WORKSPACE_MEMBER, ch, None)  # no ChannelMembership row
    with pytest.raises(HTTPException) as e:
        run(mobile_api.require_channel_access(1, 2, USER, db))
    assert e.value.status_code == 403


def test_private_channel_allows_member():
    ch = channel()
    ch.is_private = True
    db = FakeDB(WORKSPACE_MEMBER, ch, 99)  # ChannelMembership row exists
    assert run(mobile_api.require_channel_access(1, 2, USER, db)) is ch


def test_mark_read_cannot_join_a_private_channel():
    """Regression: mark-read used to create a membership row for anyone,
    which made the caller a member of the private channel."""
    ch = channel()
    ch.is_private = True
    db = FakeDB(WORKSPACE_MEMBER, ch, None)
    with pytest.raises(HTTPException) as e:
        run(mobile_api.mark_channel_read(1, 2, USER, db))
    assert e.value.status_code == 403
    assert db.added == [] and db.commits == 0


def test_mark_read_for_non_workspace_member_is_rejected():
    db = FakeDB(None)
    with pytest.raises(HTTPException) as e:
        run(mobile_api.mark_channel_read(1, 2, USER, db))
    assert e.value.status_code == 403
    assert db.added == []


def test_mark_read_on_public_channel_creates_cursor():
    # workspace member, public channel, no cursor row yet, latest message id 5
    db = FakeDB(WORKSPACE_MEMBER, channel(), None, 5)
    run(mobile_api.mark_channel_read(1, 2, USER, db))
    assert len(db.added) == 1 and db.added[0].last_read_message_id == 5
    assert db.commits == 1


def test_send_message_blocked_for_private_non_member():
    ch = channel()
    ch.is_private = True
    db = FakeDB(WORKSPACE_MEMBER, ch, None)
    body = SimpleNamespace(body="hi", parent_id=None)
    with pytest.raises(HTTPException) as e:
        run(mobile_api.send_message(1, 2, USER, body, db))
    assert e.value.status_code == 403
    assert db.added == []


def test_conversation_list_includes_bridged_org():
    """Regression: the list endpoint raised NameError in production."""
    ch = SimpleNamespace(id=2, workspace_id=1, name="SLACK:general",
                         display_name="SLACK:general", is_dm=False)
    db = FakeDB(
        [(ch, "Forge WS")],
        [SimpleNamespace(channel_id=2, platform="slack")],
        [SimpleNamespace(channel_id=2, external_team_name="Acme")],
        None,  # last message
        None,  # membership
        [],  # members
    )
    previews = run(mobile_api.list_conversations(USER, db, include_channels=True))
    assert previews[0].bridged_org == "Acme"
    assert previews[0].name == "general"
