# **CURRENT\_STATE.md — Azadi VPN Live Project State**

**Mandatory AI Agent Rule:** Read this file at the start of every coding session, and update it at the end of every completed milestone or significant task so project state never drifts between Antigravity IDE sessions.

* **Last Updated:** `2026-12-03`  
* **Current Phase:** **M1–M6 + Windows Desktop Final QA & Visual Polish Complete & Pushed (`origin/main`)** — Next: Android UI Polish & Milestone 7 (M7)  
* **Target Version:** `v1.0.0` (Stage 1 Bootstrap MVP)  
* **Active Platforms:** Windows (10/11, x64/ARM64) & Android (API 26+, Google Play `play` flavor \+ `direct` flavor)

# **1\. Documentation & Asset Readiness**

| Component | Status | Notes |
| :---- | :---- | :---- |
| `README.md` & `AGENTS.md` | **Approved** | Master index & mandatory AI coding constitution |
| `docs/01-brand-identity.md` | **Approved** | `Azadi VPN`, `azadivpn.me`, `me.azadivpn.app`, EN/FA taglines & 13 slogans locked |
| `docs/02-visual-identity.md` | **Approved (Synced 2026-11-29)** | Icons, 8 Tray SVGs, Wordmarks, Lockups, Inter \+ IRANYekan, 5 HTML Studios, Android UI (12 Stitch HTML screens), Windows UI (28 Stitch HTML screens incl. Close Modal), System/EN/Audio defaults, `KB/s`–`MB/s` units, & circular `340–360px` Aura — all synced. |
| `docs/03-product-requirements.md` | **Approved** | Stage 1 MVP scope, 2 remote popup ad formats (off by default), announcements, optional/forced updates, Play Store rules |
| `docs/04-tech-stack-architecture.md` | **Approved** | Flutter \+ Riverpod, `sing-box` \+ `Aether 2.4.0` \+ `Psiphon` \+ `Tor` (`Lyrebird`) \+ Emergency Rescue Nodes, Cloudflare Pages \+ Local Admin Tool \+ Zero-IP Worker |
| `docs/05-security-privacy-threat-model.md` | **Approved** | Zero-Logs, DNS/IPv6 leak guard, Offline Ed25519 Dual-Key, Two-Repo GitHub boundary (`AGPL-3.0` public vs private ops) |
| `docs/06-implementation-roadmap.md` | **Approved** | 7 VibeCoding Milestones (M1–M7), QA matrix & release checklists |
| `docs/07-admin-operations-guide.md` | **Approved** | Founder non-technical runbook for all 7 remote controls & emergencies |

# **2\. Milestone Progress Tracker**

- [x] **M1 — Project Scaffold, Theme, Fonts, 48 Icons, Audio Engine & Localization** (`ed8787b`)  
- [x] **M2 — Animated Squircle Connect Button, 1.7s Splash Screen & Riverpod State Machine** (`e9b9b50`)  
- [x] **M3 — Android Multi-Core VPN Engine (`VpnService` \+ `libbox` \+ `Aether` \+ `Psiphon` \+ `Tor` \+ `hev-socks5-tunnel`)** (`6817bf8` \+ post-M6 real-device `SOCKS5h`/Aether H2 fix — **Live YouTube/Instagram Connect Verified on Xiaomi Android 13**)  
- [x] **M4 — Windows Multi-Core VPN Engine (`AzadiVpnService.exe` \+ `Wintun` \+ System/Local Proxy \+ 8-Icon Tray)** (`a15d551`)  
- [x] **M5 — Local Offline Admin Tool, Remote Control Plane & Zero-IP Telemetry Worker** (`3e9a70a`)  
- [x] **M6 — Final UI/UX Screen Layouts & Visual Polish (`Desktop 960×640 + 372×560 Tray Popover` & `Android 3-Tab Mobile`)** (`9e09e76`)  
- [ ] **M7 — Full QA, Leak Testing & Google Play / Windows Release**

# **3\. Immediate Next Action (For AI Agent)**

1. **Windows Desktop Complete & Verified (`origin/main`):** Real Windows `TUN` (`Wintun`), `System Proxy`, `Local Proxy`, Tray Popover/Quit, Close Confirmation Modal, Splash GPU warm-up (zero frame-0 flash & zero L-shaped resize flash), `WM_NCACTIVATE`/`WM_NCPAINT` Alt+Tab frameless fix, `34×34` square window controls, `silentInTray`/`openWindow` startup registry selector, smooth `AnimatedScale` hover/press, locked `38×38` sidebar logo + `24px` wordmark, and `2x` supersampled `FilterQuality.medium` mipmapping are all live-tested and pushed.  
2. **Android UI Polish & Leak Checks (Active Next):** Apply founder-reported Android mobile UI fixes and complete live DNS/IPv6 leak checks (`dnsleaktest.com`, `ipleak.net`), `.ir` Smart Route bypass, and Wi-Fi <-> Cellular handoff checks (then delete temporary `/sdcard/Download/AzadiVPN-v1.0.0-arm64.apk`).  
3. **Founder Offline Backup & Ops Repo Deployment:** Keep offline Ed25519 private keys (`F:\AzadiVPN-Offline-Keys\ed25519_private.key` and `ed25519_backup_private.key`) backed up to encrypted USB storage, and push `admin-tool/` + `cloudflare-worker/` strictly to the private `azadi-vpn-ops` repository.  
4. **Milestone 7 (M7 — Full QA, Leak Testing & Google Play / Windows Release):** Obtain founder approval on the M7 plan (Inno Setup `AzadiVPN-Setup-1.0.0-x64.exe`, Portable `.zip`, Android `key.properties` signing & final QA matrix) and execute release packaging.

# **4\. Known Deferred Items & Open Blockers**

* **Live Hardware QA Status:** Windows desktop live QA is signed off. Real Android connection (`libbox` \+ `Aether MASQUE HTTP/2` on filtered Wi-Fi, opening YouTube & Instagram) is verified on physical hardware (`Xiaomi 2201116PG`, Android 13); founder-observed Android mobile UI adjustments are the next immediate task.  
* **Ops Cloud Deploy Pending:** Live Cloudflare Pages/Worker deployment belongs in private `azadi-vpn-ops`. Remaining release signing and installers belong to Milestone 7 (M7).
