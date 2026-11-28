# **CURRENT\_STATE.md — Azadi VPN Live Project State**

**Mandatory AI Agent Rule:** Read this file at the start of every coding session, and update it at the end of every completed milestone or significant task so project state never drifts between Antigravity IDE sessions.

* **Last Updated:** `2026-11-28`  
* **Current Phase:** **Milestone 5 (M5) Implemented & Verified (Pending Owner Review & Commit)** — M1 (`ed8787b`), M2 (`e9b9b50`), M3 (`6817bf8`, **Pending Real Device Test**), M4 (`a15d551`) on `origin/main`; M5 Remote Control Plane, Offline Flutter Admin GUI & Zero-IP Telemetry Worker Built & Verified Pre-Commit  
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
- [x] **M4 — Windows Multi-Core VPN Engine (`AzadiVpnService.exe` \+ `Wintun` \+ System/Local Proxy \+ 8-Icon Tray)** (`a15d551`)  
- [x] **M5 — Local Offline Admin Tool, Remote Control Plane & Zero-IP Telemetry Worker** *(Built & Verified Pre-Commit — Pending Owner Review)*  
- [ ] **M6 — Final UI/UX Screen Layouts & Visual Polish** *(Awaiting founder's final UI Layout pass)*  
- [ ] **M7 — Full QA, Leak Testing & Google Play / Windows Release**

# **3\. Immediate Next Action (For AI Agent)**

1. Await founder review of the **Milestone 5 (M5)** verification report before committing and pushing public client changes (`app/`, `CURRENT_STATE.md`, `CHANGELOG.md`, `.gitignore`) to `origin/main` (strictly keeping git-ignored `admin-tool/`, `cloudflare-worker/`, and offline private keys out of the public `azadi-vpn-client` repository).  
2. **Founder Offline Backup & Ops Repo Deployment:** Back up offline Ed25519 private keys (`F:\AzadiVPN-Offline-Keys\ed25519_private.key` and `ed25519_backup_private.key`) to encrypted USB storage, and push `admin-tool/` + `cloudflare-worker/` strictly to the private `azadi-vpn-ops` repository.  
3. **Pending Real Device Test (Android):** Once a physical Android phone is connected via USB Debugging (`adb devices`), verify live M3 + M5 behavior (`Aether MASQUE`, `Aether WG`, `Psiphon`, `Tor (Lyrebird)`, DNS/IPv6 leak checks, Smart Route `.ir` bypass, and `play` vs `direct` update UX).  
4. **Optional Owner-Approved Elevated Wintun Check (Windows):** Run live `TUN` mode via one-time UAC elevation (Settings -> **Install Windows Service**) on desktop to observe `Wintun` interface traffic live if desired beyond the tested unprivileged IPC boundary.  
5. Begin **Milestone 6 (M6 — Final UI/UX Screen Layouts & Visual Polish)** upon founder approval and M5 commit.

# **4\. Known Deferred Items & Open Blockers**

* **Zero Deferred Design Assets:** All visual, sonic, splash, Android mobile, and Windows desktop UI/UX specs are 100% locked and stored in `assets/`.  
* **Pending Real Device Test & Ops Cloud Deploy (No Build Blockers):** M1 (`ed8787b`), M2 (`e9b9b50`), M3 (`6817bf8`), and M4 (`a15d551`) are on `origin/main`; M5 passes `flutter analyze` (0 issues in `app/` & `admin-tool/`), `flutter test` (`43/43` in `app/`, `1/1` in `admin-tool/`), real offline E2E Ed25519 signature/tamper verification across both generated keys, `node --check cloudflare-worker/src/worker.js`, `flutter build windows --release` (`azadi_admin_tool.exe` + `azadi_vpn.exe` + `AzadiVpnService.exe`), `flutter build appbundle --flavor play --release` (`REQUEST_INSTALL_PACKAGES` verified `0`), and `flutter build apk --flavor direct --split-per-abi --release`. Live Android hardware testing, live Cloudflare Pages/Worker deployment (`azadi-vpn-ops`), and elevated Windows `Wintun` traffic capture remain tracked outside local unprivileged build verification.

