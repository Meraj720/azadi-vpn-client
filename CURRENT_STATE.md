# **CURRENT\_STATE.md — Azadi VPN Live Project State**

**Mandatory AI Agent Rule:** Read this file at the start of every coding session, and update it at the end of every completed milestone or significant task so project state never drifts between Antigravity IDE sessions.

* **Last Updated:** `2026-11-28`  
* **Current Phase:** **Milestone 3 (M3) Completed (`Pending Real Device Test`)** — M2 (`e9b9b50`) Pushed on `main`; M3 Ready & Audited; Planning **Milestone 4 (M4 — Windows VPN + 8-Icon Tray)**  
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

- [x] **M1 — Project Scaffold, Theme, Fonts, 48 Icons, Audio Engine & Localization** (`ed8787b`)  
- [x] **M2 — Animated Squircle Connect Button, 1.7s Splash Screen & Riverpod State Machine** (`e9b9b50`)  
- [x] **M3 — Android Multi-Core VPN Engine (`VpnService` \+ `libbox` \+ `Aether` \+ `Psiphon` \+ `Tor` \+ `hev-socks5-tunnel`)** *(Completed — **Pending Real Device Test**)*  
- [ ] **M4 — Windows Multi-Core VPN Engine (`AzadiVpnService.exe` \+ `Wintun` \+ 8-Icon Tray)**  
- [ ] **M5 — Local Offline Admin Tool, 7-Category Remote Control Plane & Zero-IP Telemetry Worker**  
- [ ] **M6 — Final UI/UX Screen Layouts & Visual Polish** *(Awaiting founder's final UI Layout pass)*  
- [ ] **M7 — Full QA, Leak Testing & Google Play / Windows Release**

# **3\. Immediate Next Action (For AI Agent)**

1. **Pending Real Device Test (Android):** Once a physical Android phone is connected via USB Debugging (`adb devices`), install the M3 build and verify live `Aether MASQUE`, `Aether WG`, `Psiphon`, `Tor (Lyrebird)`, DNS/IPv6 leak checks, and Iran Smart Route (`.ir` bypass).  
2. Propose and await founder approval on the **Milestone 4 (M4 — Windows Multi-Core VPN Engine, Privileged Service, Named Pipe IPC & 8-Icon System Tray)** plan before writing Windows/Dart code.

# **4\. Known Deferred Items & Open Blockers**

* **Zero Deferred Design Assets:** All visual, sonic, splash, Android mobile, and Windows desktop UI/UX specs are 100% locked and stored in `assets/`.  
* **Pending Real Device Test (No Build Blockers):** M1 (`ed8787b`) and M2 (`e9b9b50`) are on `origin/main`; M3 builds cleanly across `play` (`.aab` `221.25 MB`, `.apk` `110.33 MB`), `direct` (`arm64-v8a` `56.83 MB`, `armeabi-v7a` `55.82 MB`), `flutter analyze` (0 issues), `flutter test` (28/28), and `16 KB` ELF / Play manifest audits (`0` `REQUEST_INSTALL_PACKAGES`). Live Android hardware verification (`Aether`, `Psiphon`, `Tor`, DNS/IPv6 leak checks, Smart Route `.ir`) is explicitly tracked as **Pending Real Device Test** until a phone is attached via ADB.

