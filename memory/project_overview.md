---
name: project-overview
description: Core summary of ForgeCommunicator — what it is, its two main components, and technology stack
metadata:
  type: project
---

ForgeCommunicator is a Slack-like real-time team communication platform built for the Buildly Forge ecosystem, targeted at product and software development teams.

**Two main components:**

1. **Web App** (FastAPI backend + HTMX frontend)
   - Python 3.11+, FastAPI (async), PostgreSQL 14+ with SQLAlchemy 2.0 (asyncpg), Alembic migrations
   - Frontend: HTMX + Tailwind CSS + Jinja2 templates
   - Real-time: WebSockets
   - Auth: local accounts + Google OAuth + Buildly Labs SSO
   - Multi-tenant: User → Membership → Workspace → Channels → Messages
   - Push notifications via VAPID
   - White-label branding via env vars
   - Runs at http://localhost:8000 with `uvicorn app.main:app --reload`
   - Routers: auth, workspaces, channels, messages, artifacts, admin, push, realtime, sync, invites, ai, api, integrations, notes, profile, reactions, mobile_api

2. **Native macOS App** (`native/` — ForgeInboxLite Xcode project)
   - SwiftUI macOS app built as a unified shell for multiple chat providers
   - Providers: Communicator (native + web), WhatsApp Web (WKWebView), Signal (desktop process launch), Telegram Web (WKWebView)
   - Local encrypted config using CryptoKit AES-GCM + macOS Keychain
   - No cloud sync, no backend protocol reverse engineering
   - Build via Xcode `ForgeInboxLite` scheme or `scripts/build_macos_dmg.sh` for DMG
   - Entry: `native/Sources/ForgeInboxLite/`

**Why:** Forge Communicator is a white-labeled communication tool that integrates with the broader Buildly product ecosystem (Labs sync, artifacts, products).
