`# Azadi VPN`

`> Flagship, high-prestige cross-platform VPN client for Windows and Android, engineered end-to-end with AI-assisted development (VibeCoding in Antigravity IDE).`

* `**Official Brand Name:** Azadi VPN`  
* `**Official Domain:** azadivpn.me`  
* **`Application ID / Package Name:`** `me.azadivpn.app`  
* **`Primary Taglines:`** `Azadi Means Digital Freedom (EN) / دروازه‌ای به آزادی دیجیتال (FA)`  
* `**Target Platforms:** Windows & Android`  
* `**Primary UX Principle:** Single unified, minimalist experience (no Gaming Mode, no manual two-mode toggle)`  
* **`Current Phase:`**`100% Documentation & UI/UX Assets Locked — Ready for End-to-End VibeCoding`

`## 1. Two-Stage Product Strategy`

| `Stage` | `Objective` | `Core Network / Infrastructure` | `Monetization Model` |
| :---- | :---- | :---- | :---- |
| `**Stage 1 (Bootstrap)**` | `Zero-server-cost launch; build user trust, brand prestige, and seed capital` | `AGPL-3.0 Flutter client chaining sing-box (TUN/Smart Route) -> Aether 2.4.0 (MASQUE H3/H2 + WireGuard) + Psiphon + Tor (Lyrebird) + Admin Emergency Rescue Nodes for Iran-Access blackouts` | `Admin-controlled remote ad/sponsor slots (fixed banner, popup, video — off by default when inactive), global announcements & remote version/forced-update control` |
| `**Stage 2 (Commercial)**` | `Scale into a Tier-1 paid VPN service` | `Dedicated sing-box servers (VLESS + Reality & Hysteria2)` | `5 GB/month free tier + 100% crypto subscriptions (NOWPayments / Plisio)` |

`## 2. Repository Structure`

```
Azadi VPN Project/
├── README.md                              # Project overview & master documentation index (this file)
├── AGENTS.md                              # Mandatory engineering & workflow rules for AI coding agents
├── CURRENT_STATE.md                       # Current status & operational state
├── CHANGELOG.md                           # Project changelog & revision history
├── assets/                                # Brand visuals, logos, icons, color swatches, typography
│   ├── azadi-color-studio.html
│   ├── azadi-icon-kit.html
│   ├── azadi-connect-button-studio.html

│   ├── azadi-splash-studio.html
│   ├── azadi-sound-studio.html
│   ├── icons/                             # 5 SVGs: primary/connected, idle, connecting, error, favicon
│   ├── tray/                              # 8 SVGs: dark & light taskbar 4-state icons
│   ├── wordmarks/                         # dark & light SVGs
│   ├── lockups/                           # horizontal & vertical dark SVGs
│   └── fonts/
│       ├── inter/                         # Inter Variable TTF
│       └── iranyekan/                     # IRANYekan 8 static TTF weights

│       └── ui-layouts/android/            # 12 Google Stitch HTML screens: dark & light, EN & FA
│       └── ui-layouts/windows/            # 24 Google Stitch HTML screens: dark & light, EN & FA, incl. Logs, About & System Tray Popover
└── docs/                                  # Staged product, design, architecture & security specs
    ├── 01-brand-identity.md               # Brand positioning, naming, domain, package ID, tagline
    ├── 02-visual-identity.md              # Visual language, colors, typography, UI components
    ├── 03-product-requirements.md         # PRD, user flows, unified UX, Stage 1 & Stage 2 scope
    ├── 04-tech-stack-architecture.md      # Framework, sing-box/WARP/Psiphon integration, remote config
    ├── 05-security-privacy-threat-model.md # Privacy guarantees, leak protection, signing & licensing
    ├── 06-implementation-roadmap.md       # Phased build tasks, QA test matrix & release checklist
    └── 07-admin-operations-guide.md       # Admin operations guide & runbook
```

`## 3. Master Documentation Index`

| `Order` | `Document Path` | `Stage` | `Scope` | `Status` |
| :---- | :---- | :---- | :---- | :---- |
| `0` | `AGENTS.md` | `Foundation` | `AI Agent rules, coding standards, anti-hallucination guardrails` | `Ready` |
| `1` | `docs/01-brand-identity.md` | `Stage 1` | `Brand identity, me.azadivpn.app package ID, finalized EN/FA taglines, voice` | `Approved` |
| `2` | `docs/02-visual-identity.md` | `Stage 2` | `Logo system, palette, typography, flagship UI/UX system` | `Approved` |
| `3` | `docs/03-product-requirements.md` | `Stage 3` | `Functional & non-functional requirements for Windows & Android` | `Approved` |
| `4` | `docs/04-tech-stack-architecture.md` | `Stage 4` | `Flutter + Riverpod, chained sing-box/Aether/Psiphon/Tor core, Cloudflare Pages + Local Offline Admin Tool & Zero-IP Telemetry` | `Approved` |
| `5` | `docs/05-security-privacy-threat-model.md` | `Stage 5` | `Security model, DNS/IP leak prevention, licensing, build security` | `Approved` |
| `6` | `docs/06-implementation-roadmap.md` | `Stage 6` | `Step-by-step VibeCoding implementation plan & QA checklist` | `Approved` |
| `7` | `docs/07-admin-operations-guide.md` | `Stage 7` | `Step-by-step non-technical admin runbook for all 7 remote controls, Iran-Access playbook & 4-account security` | `Approved` |

`## 4. Instructions for AI Coding Agents`

`Before reading source code, creating files, or making architectural decisions, **every AI Agent MUST read AGENTS.md in full** and verify which stage and documents in docs/ are marked as Approved. Never implement features from Planned documents without explicit approval from the project owner.`