# **CURRENT\_STATE.md — Azadi VPN Live Project State**

**Mandatory AI Agent Rule:** Read this file at the start of every coding session, and update it at the end of every completed milestone or significant task so project state never drifts between Antigravity IDE sessions.

* **Last Updated:** `2026-11-28`  
* **Current Phase:** **Milestone 4 (M4) Implemented & Verified (Pending Owner Review & Commit)** — M1 (`ed8787b`), M2 (`e9b9b50`), M3 (`6817bf8`, **Pending Real Device Test**) on `origin/main`; M4 Windows Multi-Core VPN Engine & 8-Icon System Tray Built & Verified Pre-Commit  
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
- [x] **M3 — Android Multi-Core VPN Engine (`VpnService` \+ `libbox` \+ `Aether` \+ `Psiphon` \+ `Tor` \+ `hev-socks5-tunnel`)** (`6817bf8` — **Pending Real Device Test**)  
- [x] **M4 — Windows Multi-Core VPN Engine (`AzadiVpnService.exe` \+ `Wintun` \+ System/Local Proxy \+ 8-Icon Tray)** *(Built & Verified Pre-Commit — Pending Owner Review)*  
- [ ] **M5 — Local Offline Admin Tool, 7-Category Remote Control Plane & Zero-IP Telemetry Worker**  
- [ ] **M6 — Final UI/UX Screen Layouts & Visual Polish** *(Awaiting founder's final UI Layout pass)*  
- [ ] **M7 — Full QA, Leak Testing & Google Play / Windows Release**

# **3\. Immediate Next Action (For AI Agent)**

1. Await founder review of the **Milestone 4 (M4)** verification report before committing and pushing M4 to `origin/main`.  
2. **Pending Real Device Test (Android):** Once a physical Android phone is connected via USB Debugging (`adb devices`), install the M3 build and verify live `Aether MASQUE`, `Aether WG`, `Psiphon`, `Tor (Lyrebird)`, DNS/IPv6 leak checks, and Iran Smart Route (`.ir` bypass).  
3. **Optional Owner-Approved Elevated Wintun Check (Windows):** Run live `TUN` mode via one-time UAC elevation (Settings -> **Install Windows Service**) on desktop to observe `Wintun` interface traffic live if desired beyond the tested unprivileged IPC boundary.  
4. Begin **Milestone 5 (M5 — Local Offline Admin Tool, 7-Category Remote Control Plane & Zero-IP Telemetry Worker)** upon founder go-ahead.

# **4\. Known Deferred Items & Open Blockers**

* **Zero Deferred Design Assets:** All visual, sonic, splash, Android mobile, and Windows desktop UI/UX specs are 100% locked and stored in `assets/`.  
* **Pending Real Device Test (No Build Blockers):** M1 (`ed8787b`), M2 (`e9b9b50`), and M3 (`6817bf8`) are on `origin/main`; M4 passes `setup_windows_cores.ps1 -VerifyOnly` (7/7), `flutter analyze` (0 issues), `flutter test` (34/34), `flutter build windows --debug` / `--release` (`azadi_vpn.exe` + `AzadiVpnService.exe`), live `Aether MASQUE` (`QUIC -> H2 + Fragment` `HTTP 204`), live `sing-box` `Local Proxy` / `System Proxy` + Smart Route, 8-icon GDI+ `HICON` & live `WM_SETTINGCHANGE` theme switching, `--minimized`, single-instance restore, and `WM_CLOSE` hide-to-tray. Live Android hardware tests and elevated Windows `Wintun` driver attachment (when invoked from an unprivileged shell without UAC) are tracked as hardware/elevation checks.

