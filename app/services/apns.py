"""
Apple Push Notification service (APNs) sender for the native iOS/macOS apps.

Uses token-based provider auth: an ES256-signed JWT built from the team's APNs
key (.p8), cached for ~50 minutes (Apple rejects tokens older than an hour and
asks providers not to mint them more than once every 20 minutes). Requests go
over HTTP/2 on a long-lived connection, as Apple requires.

Silently does nothing until APNS_KEY_ID, APNS_TEAM_ID and APNS_AUTH_KEY are set,
so it's safe to ship before the Apple Developer key exists.
"""

import asyncio
import base64
import json
import logging
import time
from typing import Any

import httpx
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.device_token import DeviceToken
from app.settings import settings

logger = logging.getLogger(__name__)

HOSTS = {
    "production": "https://api.push.apple.com",
    "sandbox": "https://api.sandbox.push.apple.com",
}

PROVIDER_TOKEN_TTL = 50 * 60  # seconds

# APNs rejection reasons meaning "this device token will never work again".
DEAD_TOKEN_REASONS = {"BadDeviceToken", "Unregistered", "DeviceTokenNotForTopic"}


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def normalize_pem(raw: str) -> str:
    """Accept the .p8 contents pasted into an env var, including with literal
    "\\n" escapes or without the BEGIN/END lines."""
    pem = raw.strip().replace("\\n", "\n")
    if "BEGIN" not in pem:
        pem = f"-----BEGIN PRIVATE KEY-----\n{pem}\n-----END PRIVATE KEY-----"
    return pem


def build_provider_token(key_id: str, team_id: str, auth_key: str, now: float | None = None) -> str:
    """Build the ES256 JWT APNs expects in the `authorization: bearer` header."""
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    claims = {"iss": team_id, "iat": int(now if now is not None else time.time())}
    signing_input = (
        _b64url(json.dumps(header, separators=(",", ":")).encode())
        + "."
        + _b64url(json.dumps(claims, separators=(",", ":")).encode())
    )
    key = serialization.load_pem_private_key(normalize_pem(auth_key).encode(), password=None)
    der = key.sign(signing_input.encode(), ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der)
    # JWS wants the raw 64-byte r||s, not the DER encoding.
    return signing_input + "." + _b64url(r.to_bytes(32, "big") + s.to_bytes(32, "big"))


def build_payload(
    title: str,
    body: str,
    *,
    thread_id: str | None = None,
    data: dict[str, Any] | None = None,
) -> dict[str, Any]:
    aps: dict[str, Any] = {"alert": {"title": title, "body": body}, "sound": "default"}
    if thread_id:
        aps["thread-id"] = thread_id  # groups a conversation's notifications together
    payload: dict[str, Any] = {"aps": aps}
    if data:
        payload.update({k: v for k, v in data.items() if v is not None})
    return payload


class APNsService:
    def __init__(self) -> None:
        self._client: httpx.AsyncClient | None = None
        self._provider_token: str | None = None
        self._provider_token_at = 0.0
        self._warned_disabled = False

    # -- plumbing -----------------------------------------------------------

    def _token(self) -> str:
        if self._provider_token and time.time() - self._provider_token_at < PROVIDER_TOKEN_TTL:
            return self._provider_token
        self._provider_token = build_provider_token(
            settings.apns_key_id, settings.apns_team_id, settings.apns_auth_key
        )
        self._provider_token_at = time.time()
        return self._provider_token

    def _http(self) -> httpx.AsyncClient:
        if self._client is None:
            self._client = httpx.AsyncClient(http2=True, timeout=10.0)
        return self._client

    async def close(self) -> None:
        if self._client is not None:
            await self._client.aclose()
            self._client = None

    # -- sending ------------------------------------------------------------

    async def _send_one(self, device: DeviceToken, payload: dict, collapse_id: str | None) -> tuple[int, str | None]:
        headers = {
            "authorization": f"bearer {self._token()}",
            "apns-topic": settings.apns_bundle_id,
            "apns-push-type": "alert",
            "apns-priority": "10",
            "apns-expiration": str(int(time.time()) + 24 * 3600),
        }
        if collapse_id:
            headers["apns-collapse-id"] = collapse_id[:64]

        host = HOSTS.get(device.environment, HOSTS["production"])
        resp = await self._http().post(f"{host}/3/device/{device.token}", json=payload, headers=headers)
        reason = None
        if resp.status_code != 200:
            try:
                reason = resp.json().get("reason")
            except Exception:
                reason = resp.text[:100]
        return resp.status_code, reason

    async def send_to_user(
        self,
        db: AsyncSession,
        user_id: int,
        title: str,
        body: str,
        *,
        thread_id: str | None = None,
        data: dict[str, Any] | None = None,
        collapse_id: str | None = None,
    ) -> int:
        """Push to every active device the user has registered. Returns the
        number of devices Apple accepted. Never raises."""
        if not settings.apns_enabled:
            if not self._warned_disabled:
                logger.warning("APNs not configured (APNS_KEY_ID/APNS_TEAM_ID/APNS_AUTH_KEY) - native push disabled")
                self._warned_disabled = True
            return 0

        try:
            result = await db.execute(
                select(DeviceToken).where(DeviceToken.user_id == user_id, DeviceToken.is_active == True)  # noqa: E712
            )
            devices = result.scalars().all()
            if not devices:
                return 0

            payload = build_payload(title, body, thread_id=thread_id, data=data)
            outcomes = await asyncio.gather(
                *(self._send_one(d, payload, collapse_id) for d in devices), return_exceptions=True
            )

            accepted, dead = 0, []
            for device, outcome in zip(devices, outcomes):
                if isinstance(outcome, Exception):
                    logger.error("APNs send failed for device %s: %s", device.id, outcome)
                    continue
                status, reason = outcome
                if status == 200:
                    accepted += 1
                elif status == 410 or reason in DEAD_TOKEN_REASONS:
                    dead.append(device)
                elif status == 403:
                    # Provider token rejected (expired/invalid key) - mint a fresh one next time.
                    self._provider_token = None
                    logger.error("APNs rejected our credentials: %s", reason)
                else:
                    logger.warning("APNs status %s (%s) for device %s", status, reason, device.id)

            for device in dead:
                logger.info("Removing dead APNs token for device %s", device.id)
                await db.delete(device)
            if dead:
                await db.commit()
            return accepted
        except Exception as exc:  # push must never break message delivery
            logger.error("APNs send_to_user error: %s", exc)
            return 0


apns_service = APNsService()
