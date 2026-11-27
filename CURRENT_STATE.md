# **CURRENT\_STATE.md — Azadi VPN Live Project State**

**Mandatory AI Agent Rule:** Read this file at the start of every coding session, and update it at the end of every completed milestone or significant task so project state never drifts between Antigravity IDE sessions.

* **Last Updated:** `2026-11-27`  
* **Current Phase:** **Milestone 1 (M1) Completed & Verified** — Awaiting Founder Approval for **Milestone 2 (M2)**  
* **Target Version:** `v1.0.0` (Stage 1 Bootstrap MVP)  
* **Active Platforms:** Windows (10/11, x64/ARM64) & Android (API 26+, Google Play `play` flavor \+ `direct` flavor)

# **1\. Documentation & Asset Readiness**

| Component | Status | Notes |
| :---- | :---- | :---- |
| `README.md` & `AGENTS.md` | **Approved** | Master index & mandatory AI coding constitution |
| `docs/01-brand-identity.md` | **Approved** | `Azadi VPN`, `azadivpn.me`, `me.azadivpn.app`, EN/FA taglines & 13 slogans locked |
| `docs/02-visual-identity.md` | **Approved (100% Complete)** | Icons, 8 Tray SVGs, Wordmarks, Lockups, Inter \+ IRANYekan, 5 HTML Studios, Android UI (12 Stitch HTML screens) & Windows UI (24 Stitch HTML screens incl. Tray Popover, Logs & About) — all locked. |
| `docs/03-product-requirements.md` | **Approved** | Stage 1 MVP scope, 3 remote ad slots, announcements, optional/forced updates, Play Store rules |
| `docs/04-tech-stack-architecture.md` | **Approved** | Flutter \+ Riverpod, `sing-box` \+ `Aether 2.4.0` \+ `Psiphon` \+ `Tor` (`Lyrebird`) \+ Emergency Rescue Nodes, Cloudflare Pages \+ Local Admin Tool \+ Zero-IP Worker |
| `docs/05-security-privacy-threat-model.md` | **Approved** | Zero-Logs, DNS/IPv6 leak guard, Offline Ed25519 Dual-Key, Two-Repo GitHub boundary (`AGPL-3.0` public vs private ops) |
| `docs/06-implementation-roadmap.md` | **Approved** | 7 VibeCoding Milestones (M1–M7), QA matrix & release checklists |
| `docs/07-admin-operations-guide.md` | **Approved** | Founder non-technical runbook for all 7 remote controls & emergencies |

# **2\. Milestone Progress Tracker**

- [x] **M1 — Project Scaffold, Theme, Fonts, 48 Icons, Audio Engine & Localization**  
- [ ] **M2 — Animated Squircle Connect Button, 1.7s Splash Screen & Riverpod State Machine** *(NEXT)*  
- [ ] **M3 — Android Multi-Core VPN Engine (`VpnService` \+ `libbox` \+ `Aether` \+ `Psiphon` \+ `Tor`)**  
- [ ] **M4 — Windows Multi-Core VPN Engine (`AzadiVpnService.exe` \+ `Wintun` \+ 8-Icon Tray)**  
- [ ] **M5 — Local Offline Admin Tool, 7-Category Remote Control Plane & Zero-IP Telemetry Worker**  
- [ ] **M6 — Final UI/UX Screen Layouts & Visual Polish** *(Awaiting founder's final UI Layout pass)*  
- [ ] **M7 — Full QA, Leak Testing & Google Play / Windows Release**

# **3\. Immediate Next Action (For AI Agent)**

1. Wait for founder review and approval of the Milestone 1 verification report.  
2. Propose a concise, step-by-step plan for **Milestone 2 (M2 — Animated Squircle Connect Button, 1.7s Splash Screen & Riverpod Connection State Machine)** before editing code.  
3. Keep `IRANYekan` commercial `.ttf` files, `assets/ui-layouts/`, and secrets excluded via `.gitignore` prior to any Git commit.

# **4\. Known Deferred Items & Open Blockers**

* **Zero Deferred Design Assets:** All visual, sonic, splash, Android mobile, and Windows desktop UI/UX specs are 100% locked and stored in `assets/`.  
* **No Active Code Blockers:** Local Git repository initialized on `main`, Flutter M1 foundation built and verified across Windows (`azadi_vpn.exe`) and Android (`play` and `direct` debug flavors), with commercial `IRANYekan` public-build fallback tested cleanly.

