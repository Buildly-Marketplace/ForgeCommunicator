---
name: bugs-fixed-notifications-messaging
description: Bugs found and fixed in notification/badge/messaging system (2026-07-01 session)
metadata:
  type: project
---

Six bugs fixed across native app and web app in the notifications, badge, and channel messaging system.

**Native macOS (ForgeInboxLite):**

1. **Dock badge never cleared** — `UNUserNotificationCenterDelegate` was setting `.badge` in `willPresent`, incrementing the count on every foreground notification, but nothing ever reset it. Fixed by:
   - Removing `.badge` from `willPresent` options so the system doesn't auto-increment
   - Adding `applicationDidBecomeActive` in `AppDelegate` that calls `setBadgeCount(0)`
   - Adding `didReceive response:` handler that also calls `setBadgeCount(0)` when user taps a notification

2. **Signal integration broken (fully resolved)** — `app.signal.org` requires WebRTC, SharedArrayBuffer, and Cross-Origin-Opener-Policy headers that WKWebView fundamentally cannot support. Blank white page is unavoidable regardless of UA spoofing. Replaced the webview with a `SignalLaunchView` that: (a) shows a clear explanation, (b) offers "Open Signal Desktop" if `/Applications/Signal.app` is installed, (c) always offers "Open in Browser" as a fallback, (d) shows a download link if Signal Desktop is absent.

**Web app (FastAPI):**

3. **WebSocket connection manager clobbered multi-tab** — `active_connections` stored one WebSocket per `user_id` per channel, so opening the same channel in a second tab silently killed the first tab's connection. Messages would then not arrive on the stale tab. Fixed by storing a `list[tuple[user_id, WebSocket]]` per channel so each WS gets its own slot.

4. **Unread badges never clearing for visited-but-empty channels** — When a user visited a channel with no messages, no `ChannelMembership` row was created (the upsert was guarded by `if messages:`). Later, when messages arrived, the count query fell into the "no membership → count everything" branch and showed all messages as unread even after revisiting. Fixed in two places:
   - `channel_view`: always upsert the membership record on visit, even if `last_message_id=None`
   - All three unread-count query sites (channels.py, workspaces.py ×2): distinguish `ch_id not in visited_ids` (never visited → count all) from `last_read_id is None` (visited empty → 0 unread)

5. **Unread count not consistent across list/workspace views** — Same visited-vs-never-visited bug existed in `get_total_unread_count` (the JSON endpoint for badge sync) and `list_workspaces`. Both patched with the same three-way logic.

**Why:** These issues combined caused badges to accumulate without clearing, and opened a secondary bug where messages appeared to be "in the wrong channel" because users were confused by stale badge numbers on channels they'd already read.
