"""Native (APNs) push: provider token, payloads, delivery bookkeeping, device
registration, and who gets notified for a new message. No network or database:
Apple's servers and the DB session are replaced with scripted fakes."""

import asyncio
import base64
import json
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature
from fastapi import HTTPException

from app.routers import mobile_api
from app.services import apns, message_notifications
from app.services.apns import APNsService, build_payload, build_provider_token, normalize_pem
from app.settings import settings


def run(coro):
    return asyncio.run(coro)


def b64url_decode(s: str) -> bytes:
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


@pytest.fixture(scope="module")
def p8():
    key = ec.generate_private_key(ec.SECP256R1())
    pem = key.private_bytes(
        serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
    ).decode()
    return key, pem


# --- provider token ---------------------------------------------------------

def test_provider_token_is_a_valid_es256_jwt(p8):
    key, pem = p8
    token = build_provider_token("KEY123", "TEAM456", pem, now=1_700_000_000)
    header_b64, claims_b64, sig_b64 = token.split(".")

    assert json.loads(b64url_decode(header_b64)) == {"alg": "ES256", "kid": "KEY123", "typ": "JWT"}
    assert json.loads(b64url_decode(claims_b64)) == {"iss": "TEAM456", "iat": 1_700_000_000}

    raw = b64url_decode(sig_b64)
    assert len(raw) == 64  # JWS requires raw r||s, not DER
    der = encode_dss_signature(int.from_bytes(raw[:32], "big"), int.from_bytes(raw[32:], "big"))
    key.public_key().verify(der, f"{header_b64}.{claims_b64}".encode(), ec.ECDSA(hashes.SHA256()))


def test_pem_accepts_env_var_escapes_and_bare_base64(p8):
    _, pem = p8
    escaped = pem.strip().replace("\n", "\\n")
    bare = "".join(pem.strip().splitlines()[1:-1])
    for variant in (pem, escaped, bare):
        assert build_provider_token("K", "T", variant, now=1)  # loads without error


# --- payload ----------------------------------------------------------------

def test_payload_shape():
    p = build_payload("Greg (Forge)", "hello", thread_id="channel-5",
                      data={"channel_id": 5, "workspace_id": 1, "message_id": None})
    assert p["aps"] == {"alert": {"title": "Greg (Forge)", "body": "hello"},
                        "sound": "default", "thread-id": "channel-5"}
    assert p["channel_id"] == 5 and p["workspace_id"] == 1
    assert "message_id" not in p  # None values are dropped


# --- delivery bookkeeping ---------------------------------------------------

class FakeDevices:
    def __init__(self, devices):
        self.devices = devices
        self.deleted, self.commits = [], 0

    async def execute(self, _stmt):
        return SimpleNamespace(scalars=lambda: SimpleNamespace(all=lambda: self.devices))

    async def delete(self, obj):
        self.deleted.append(obj)

    async def commit(self):
        self.commits += 1


def device(i, env="production"):
    return SimpleNamespace(id=i, token=f"{i:064x}", environment=env, user_id=1, is_active=True)


@pytest.fixture
def configured(monkeypatch, p8):
    monkeypatch.setattr(settings, "apns_key_id", "K")
    monkeypatch.setattr(settings, "apns_team_id", "T")
    monkeypatch.setattr(settings, "apns_auth_key", p8[1])


def test_does_nothing_until_configured(monkeypatch):
    monkeypatch.setattr(settings, "apns_key_id", None)
    svc = APNsService()
    db = FakeDevices([device(1)])
    assert run(svc.send_to_user(db, 1, "t", "b")) == 0


def test_counts_accepted_and_removes_dead_tokens(configured, monkeypatch):
    svc = APNsService()
    outcomes = {device(1).token: (200, None), device(2).token: (410, "Unregistered"),
                device(3).token: (400, "BadDeviceToken"), device(4).token: (429, "TooManyRequests")}

    async def fake_send(dev, payload, collapse):
        return outcomes[dev.token]

    monkeypatch.setattr(svc, "_send_one", fake_send)
    db = FakeDevices([device(i) for i in (1, 2, 3, 4)])
    assert run(svc.send_to_user(db, 1, "t", "b")) == 1
    assert sorted(d.id for d in db.deleted) == [2, 3]  # dead tokens pruned, throttled one kept
    assert db.commits == 1


def test_credential_rejection_drops_cached_provider_token(configured, monkeypatch):
    svc = APNsService()
    svc._provider_token = "stale"

    async def fake_send(dev, payload, collapse):
        return 403, "ExpiredProviderToken"

    monkeypatch.setattr(svc, "_send_one", fake_send)
    db = FakeDevices([device(1)])
    assert run(svc.send_to_user(db, 1, "t", "b")) == 0
    assert svc._provider_token is None and db.deleted == []


def test_one_failing_device_does_not_block_others(configured, monkeypatch):
    svc = APNsService()

    async def fake_send(dev, payload, collapse):
        if dev.id == 1:
            raise RuntimeError("connection reset")
        return 200, None

    monkeypatch.setattr(svc, "_send_one", fake_send)
    assert run(svc.send_to_user(FakeDevices([device(1), device(2)]), 1, "t", "b")) == 1


def test_sandbox_and_production_use_different_hosts():
    assert apns.HOSTS["sandbox"] != apns.HOSTS["production"]
    assert "sandbox" in apns.HOSTS["sandbox"]


# --- device registration ----------------------------------------------------

class FakeRegDB:
    def __init__(self, existing=None):
        self.existing, self.added, self.commits, self.deleted = existing, [], 0, []

    async def execute(self, _stmt):
        return SimpleNamespace(scalar_one_or_none=lambda: self.existing)

    def add(self, obj):
        self.added.append(obj)

    async def delete(self, obj):
        self.deleted.append(obj)

    async def commit(self):
        self.commits += 1


GOOD = "ab" * 32


def register(db, **kw):
    body = mobile_api.RegisterDeviceRequest(token=kw.pop("token", GOOD), **kw)
    return run(mobile_api.register_push_device(body, SimpleNamespace(id=7), db))


@pytest.mark.parametrize("kw", [{"token": "not-hex!"}, {"token": "ab"}, {"platform": "android"},
                                {"environment": "staging"}])
def test_register_rejects_bad_input(kw):
    with pytest.raises(HTTPException) as e:
        register(FakeRegDB(), **kw)
    assert e.value.status_code == 400


def test_register_new_device():
    db = FakeRegDB()
    register(db, environment="sandbox", device_name="Greg's iPhone")
    d = db.added[0]
    assert (d.token, d.user_id, d.environment, d.platform) == (GOOD, 7, "sandbox", "ios")
    assert db.commits == 1


def test_register_moves_token_to_the_new_user():
    old = SimpleNamespace(token=GOOD, user_id=3, platform="ios", environment="production",
                          device_name=None, bundle_id=None, is_active=False, last_registered_at=None)
    db = FakeRegDB(existing=old)
    register(db)
    assert db.added == [] and old.user_id == 7 and old.is_active is True


def test_unregister_deletes_only_a_match():
    dev = SimpleNamespace(token=GOOD)
    db = FakeRegDB(existing=dev)
    run(mobile_api.unregister_push_device(GOOD.upper(), SimpleNamespace(id=7), db))
    assert db.deleted == [dev]


# --- who gets notified ------------------------------------------------------

class Res:
    def __init__(self, v):
        self.v = v

    def scalar_one_or_none(self):
        return self.v

    def first(self):
        return None if self.v in (None, []) else (self.v,)

    def scalars(self):
        v = self.v
        return SimpleNamespace(all=lambda: list(v), first=lambda: (v[0] if v else None))


class ScriptDB:
    def __init__(self, *results):
        self.results = list(results)

    async def execute(self, _stmt):
        assert self.results, "unexpected extra query"
        return Res(self.results.pop(0))


class Session:
    def __init__(self, db):
        self.db = db

    def __call__(self):
        return self

    async def __aenter__(self):
        return self.db

    async def __aexit__(self, *a):
        return False


@pytest.fixture
def push(monkeypatch):
    calls = SimpleNamespace(dm=AsyncMock(), mention=AsyncMock(), channel=AsyncMock())
    monkeypatch.setattr(message_notifications.push_service, "notify_dm", calls.dm)
    monkeypatch.setattr(message_notifications.push_service, "notify_mention", calls.mention)
    monkeypatch.setattr(message_notifications.push_service, "notify_channel_message", calls.channel)
    return calls


def notify(db, monkeypatch, **kw):
    monkeypatch.setattr(message_notifications, "async_session_maker", Session(db))
    args = dict(message_id=1, channel_id=2, workspace_id=3, sender_user_id=1,
                sender_name="Greg", body="hello")
    args.update(kw)
    run(message_notifications.notify_message_recipients(**args))


def chan(**kw):
    return SimpleNamespace(is_dm=False, is_private=False, display_name="#general", **kw)


def test_dm_notifies_everyone_but_the_sender(monkeypatch, push):
    dm = SimpleNamespace(is_dm=True, is_private=True, display_name="Sam")
    notify(ScriptDB(dm, "Buildly", [1, 2, 3]), monkeypatch)
    assert sorted(c.kwargs["recipient_user_id"] for c in push.dm.await_args_list) == [2, 3]


def test_slack_dm_has_no_sender_to_exclude(monkeypatch, push):
    dm = SimpleNamespace(is_dm=True, is_private=True, display_name="Sam")
    notify(ScriptDB(dm, "Buildly", [5]), monkeypatch, sender_user_id=None, sender_name="Sam (Slack)")
    assert [c.kwargs["recipient_user_id"] for c in push.dm.await_args_list] == [5]


def test_mention_then_opt_in_never_notifies_twice(monkeypatch, push):
    sam = SimpleNamespace(id=9)
    # channel, mention lookup, opted-in members
    notify(ScriptDB(chan(), [sam], [9, 4]), monkeypatch, body="hi @Sam")
    assert [c.kwargs["mentioned_user_id"] for c in push.mention.await_args_list] == [9]
    assert [c.kwargs["user_id"] for c in push.channel.await_args_list] == [4]


def test_private_channel_never_leaks_to_non_members(monkeypatch, push):
    sam = SimpleNamespace(id=9)
    private = SimpleNamespace(is_dm=False, is_private=True, display_name="#secret")
    # channel, mention lookup, Sam is not in the channel, opted-in=[9], channel members=[]
    notify(ScriptDB(private, [sam], None, [9], []), monkeypatch, body="@Sam look")
    assert push.mention.await_count == 0 and push.channel.await_count == 0


def test_thread_replies_skip_the_opt_in_firehose(monkeypatch, push):
    notify(ScriptDB(chan()), monkeypatch, parent_id=55)
    assert push.channel.await_count == 0


def test_a_failure_never_propagates(monkeypatch, push):
    class Boom(ScriptDB):
        async def execute(self, _stmt):
            raise RuntimeError("db down")

    notify(Boom(), monkeypatch)  # must not raise
