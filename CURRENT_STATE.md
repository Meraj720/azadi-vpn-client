# **CURRENT\_STATE.md — Azadi VPN Live Project State**

**Mandatory AI Agent Rule:** Read this file at the start of every coding session, and update it at the end of every completed milestone or significant task so project state never drifts between Antigravity IDE sessions.

* **Last Updated:** `2026-12-22`  
* **Current Phase:** **v1.0.0 (`1.0.0+4`) Public Release & Stability Polish Ready** — Verified on physical Android (`Xiaomi 2201116PG`) & Windows hardware + latest fixes (`m7_9` & `m7_10`): (1) **Android Quick Settings Tile (`TileService`):** Added battery-free `ACTIVE_TILE` (`AzadiQuickSettingsTileService`) with lock-screen `unlockAndRun` protection, instant headless connect/disconnect via immediate `ACTION_TILE_CONNECT` foreground promotion + atomic `quick_tile_last_payload.json` persistence, live EN/FA subtitle sync, one-time post-first-successful-connection prompt (`android.quickSettingsTilePromptShown`) using Android 13+ `StatusBarManager.requestAddTileService()` (with Android 8–12 manual guide fallback), and a persistent Mobile Settings entry (`mobile_settings_quick_tile_row`), (2) Eliminated Windows/Android rapid Connect-button lag, freeze & ANR via an instant 0ms-UI Desired-State Reconciler (`80ms` native-launch coalescing + non-blocking Android/Windows teardown), (3) Locked identical `AzadiLatencyCapsule` height across Idle, Connected & Refreshing states on Windows & Android, and (4) Eliminated the legacy Win32 GDI classic title-bar flash when closing/hiding a maximized Windows window. Verified `flutter analyze` (`0` issues), `flutter test --concurrency=2` (`190/190`), Windows Release (`azadi_vpn.exe`), and Android `:app:compilePlayDebugKotlin` & `:app:compileDirectDebugKotlin` (`BUILD SUCCESSFUL`).
* **Target Version:** `v1.0.0` (Stage 1 Bootstrap MVP, hardened via `Phase M6.5`)  
* **Active Platforms:** Windows (10/11, x64/ARM64) & Android (API 26+, Google Play `play` flavor \+ `direct` flavor)

# **1\. Documentation & Asset Readiness**

| Component | Status | Notes |
| :---- | :---- | :---- |
| `README.md` & `AGENTS.md` | **Approved** | Master index & mandatory AI coding constitution |
| `docs/01-brand-identity.md` | **Approved** | `Azadi VPN`, `azadivpn.me`, `me.azadivpn.app`, EN/FA taglines & 13 slogans locked |
| `docs/02-visual-identity.md` | **Approved (Synced 2026-11-29)** | Icons, 8 Tray SVGs, Wordmarks, Lockups, Inter \+ IRANYekan, 5 HTML Studios, Android UI (12 Stitch HTML screens), Windows UI (28 Stitch HTML screens incl. Close Modal), System/EN/Audio defaults, `KB/s`–`MB/s` units, & circular `340–360px` Aura — all synced. |
| `docs/03-product-requirements.md` | **Approved** | Stage 1 MVP scope, 2 remote popup ad formats (off by default), announcements, optional/forced updates, Play Store rules |
| `docs/04-tech-stack-architecture.md` | **Approved** | Flutter \+ Riverpod, `sing-box` \+ `Aether 2.5.0` (`v2.4.0+`) \+ Global `VLESS + Reality` (`global_nodes`) \+ Emergency Rescue Nodes, Cloudflare Pages \+ Local Admin Tool \+ Zero-IP Worker |
| `docs/05-security-privacy-threat-model.md` | **Approved** | Zero-Logs, DNS/IPv6 leak guard, Offline Ed25519 Dual-Key, Two-Repo GitHub boundary (`AGPL-3.0` public vs private ops) |
| `docs/06-implementation-roadmap.md` | **Approved** | 7 VibeCoding Milestones (M1–M7), QA matrix & release checklists (extended with `M6.5` in `docs/08`) |
| `docs/07-admin-operations-guide.md` | **Approved** | Founder non-technical runbook for all 7 remote controls & emergencies (v2 KV & DoH ops in `docs/08`) |
| `docs/08-bulletproof-architecture-v2.md` | **Approved** | Official v2.0 pre-release hardening baseline (`M6.5-A`–`M6.5-E` -> `M7`): Worker Broker, `Aether v2.4.0+`, `Global` dual-transport & `Smart Connect` |
| `docs/09-live-iran-qa-checklist.md` | **Approved** | Pre-M7 live Iran ISP QA matrix (Irancell, MCI, Rightel, Fixed Broadband across 7 scenarios) |

# **2\. Milestone Progress Tracker**

- [x] **M1 — Project Scaffold, Theme, Fonts, 48 Icons, Audio Engine & Localization** (`ed8787b`)  
- [x] **M2 — Animated Squircle Connect Button, 1.7s Splash Screen & Riverpod State Machine** (`e9b9b50`)  
- [x] **M3 — Android Multi-Core VPN Engine (`VpnService` \+ `libbox` \+ `Aether` \+ `Global VLESS Reality` \+ `hev-socks5-tunnel`)** (`6817bf8` \+ Android Step 1, Step 3 & Step 4-A sync — **Live Connected Phone Profiled**)  
- [x] **M4 — Windows Multi-Core VPN Engine (`AzadiVpnService.exe` \+ `Wintun` \+ System/Local Proxy \+ `sing-box VLESS Reality` \+ 8-Icon Tray)** (`a15d551` \+ Step 4-B Tray RAM trim)  
- [x] **M5 — Local Offline Admin Tool, Remote Control Plane & Zero-IP Telemetry Worker** (`3e9a70a`)  
- [x] **M6 — Final UI/UX Screen Layouts & Visual Polish (`Desktop 960×640 + 372×560 Tray Popover` & `Android 3-Tab Mobile`)** (`9e09e76`)  
- [x] **M6.5-A — v2.0 Control Plane, Worker Broker `/v2/config`, Offline `Ed25519` KV Signing & 4-Channel Client Fetcher** *(Completed `2026-12-13` — committed `1b65fdb`)*  
- [x] **M6.5-B — `Aether v2.4.0+` (`v2.5.0`) Upgrade (`WARP` Mode)** *(Completed `2026-12-13` — committed `d05578b`)*  
- [x] **M6.5-C — `Global` Dual-Transport, Load Balancing & Server Hardening** *(Completed `2026-12-13` — committed `2af0a27`)*  
- [x] **M6.5-D — `Smart Connect` Engine & `Servers` UI Polish** *(Completed `2026-12-13` — committed `27c0a24`)*  
- [x] **M6.5-E — Zero-PII Diagnostics & Live Iran ISP QA Matrix** *(Completed `2026-12-13` — committed & pushed)*  
- [ ] **M7 — Full QA, Leak Testing & Google Play / Windows Release**

# **3\. Immediate Next Action (For AI Agent)**

1. **Stage 1 Architecture Finalized (Complete & Verified):**
   * **Step 1:** Orphan core process cleanup (`cores/`-scoped Win32 sweep + per-core `JobObject`), automatic free loopback port fallback (`socksPort`, `mixedPort`, `clashApiPort`), strict end-to-end 204 Tunnel-Ready Gates (prior to WinINET System Proxy and post-Wintun startup), Windows TUN `mixed` stack with auto `gvisor` fallback, IPv6 TUN capture-and-reject, and 100% clean teardown (`CTRL_BREAK_EVENT` + `TerminateJobObject` + `FlushWindowsDnsCache` + WinINET guard).
   * **Step 2:** Fixed `.ir` Smart Route (`{"action":"sniff"}`, `auto_detect_interface: true`, `185.51.200.2` UDP `dns-direct` without empty `direct` detour per `sing-box 1.14.5`, `.ir` suffix + `geosite-ir`/`geoip-ir` rules), restored proven Step 1 `aether.exe` defaults, raised timeouts (`>= 18s`) with fast child-exit abort + stderr/exit-code diagnostics in Logs, added `AzadiVpnService.exe` version/path sync, removed Tor completely, and decluttered `Servers` & `Settings`.
   * **Step 3, Complete Psiphon Removal & Global `VLESS + XTLS-Vision + Reality`:** Removed all `Psiphon` & `Tor` code, models, UI, setup scripts, Android/Windows runners, and binaries (`app/windows/cores/pt/`); kept **Turbo (`Anti-Filter`)** on fast direct `Aether MASQUE` (`SingBoxConfigBuilder` + `aether.exe`); implemented **Global (`Anti-Sanction & AI`)** directly via `sing-box 1.14.5` `VLESS + XTLS-Vision + Reality` nodes (`vpn_routing.global_nodes` / `emergency_nodes` from Ed25519-signed `remote-config.json` or optional git-ignored `%LOCALAPPDATA%\AzadiVPN\global_node_override.json`) with ZERO hardcoded IPs/UUIDs/Reality keys and fast fail-over feedback (`vpnErrorGlobalNodeUnavailable`) when no Global node is active yet; added DNS flush, 25s Smart Reconnect watchdog, `Rescan Gateway`, atomic `.tmp` -> rename geo-rules updater, Named Pipe retries, and `CountryFlagIcon` vectors.  
2. **Android Leak/Handoff Testing (Active Next):** Android Step 3 Mobile UI polish and Step 4-A battery/CPU/RAM optimizations (`MobileHomeScreen` 1s clock & `VpnController` 25s health watchdog pause in Android background, blocking `Process.waitFor()` core watchdog, and `imageCache.clear()` on `paused/hidden`; verified live on `Xiaomi 2201116PG` with `0` WakeLocks, `~5% -> 0%` background CPU, and stable `tun0` after 30s background) are complete; complete remaining live DNS/IPv6 leak checks (`dnsleaktest.com`, `ipleak.net`) and Wi-Fi <-> Cellular handoff checks before M7 release signing.  
3. **Founder Offline Backup & Ops Repo Deployed:** Keep offline Ed25519 private keys (`F:\AzadiVPN-Offline-Keys\ed25519_private.key` and `ed25519_backup_private.key`) backed up to encrypted USB storage; `admin-tool/`, `cloudflare-worker/`, and `server-ops/` are initialized and synced in private `azadi-vpn-ops` while remaining git-ignored in `azadi-vpn-client`, and `.github/workflows/core-update-monitor.yml` monitors `sing-box`, `Aether`, and `hev-socks5-tunnel` weekly (Alert-Only).  
4. **Milestone 7 (M7 — Full QA, Leak Testing & Google Play / Windows Release):** **M7.1 Offline Release Signing & Security Vault Complete** (`F:\AzadiVPN-Offline-Vault\` + PKCS12 4096-bit `azadi-upload-keystore.jks` + strict `-PrequireReleaseSigning=true` Gradle guard) and **M7.2 Release Packaging Complete** (all 6 signed/release packages — `AzadiVPN-1.0.0-android-arm64-v8a.apk`, `AzadiVPN-1.0.0-android-armeabi-v7a.apk`, `AzadiVPN-1.0.0-android-universal.apk`, `AzadiVPN-1.0.0-play.aab`, `AzadiVPN-Portable-1.0.0-x64.zip`, `AzadiVPN-Setup-1.0.0-x64.exe` — plus `SHA256SUMS.txt` staged outside Git in `C:\Users\MERAJ\Desktop\AzadiVPN-Release-v1.0.0\`). Complete final live Iran ISP leak/handoff QA before publishing.

# **4\. Known Deferred Items & Open Blockers**

* **Windows Service Rebuild Status:** `app/windows/service/core_runner.cpp` (`M6.5-B` & `Aether 2.5.0` multi-SNI / QUIC-only `--noize` updates) was compiled cleanly via Visual Studio Build Tools 2022 (`MSVC 17.14`) into `app/build/windows/x64/runner/Release/AzadiVpnService.exe`; on machines running a prior elevated `AzadiVpnService`, stop the older service (`sc stop AzadiVpnService`) before overwriting or starting the new binary.

* **Live Hardware QA Status:** Windows desktop live QA is signed off, including Step 4-B release profiling (`0.000%` steady Idle CPU, `AzadiVpnService.exe 2.84 MB / 0% CPU`, `azadi_vpn.exe WorkingSet64` trimmed `-96.1%` from `156.67 MB` open to `6.11 MB` hidden in System Tray with lag-free restore). Android Step 1 (Smart Connect/Turbo/Global core sync, `sing-box 1.14.5` `.ir` Smart Route, full-speed Irancell mobile data, and fast Split Tunneling with real app icons), Step 3 (Stitch mobile UI polish, Back/Resume VPN state hydration, Adaptive/Splash vector clipping & notification icon), and Step 4-A (Idle `93–96 MB` PSS, Connected `256 MB` PSS, `libaether.so` `15–17 MB` RSS, `0` WakeLocks, and `tun0` stable after 30s background) are verified live on physical hardware (`Xiaomi 2201116PG`, Android 13); remaining DNS/IPv6 leak tests and Wi-Fi <-> Cellular handoff checks are next.  
* **Ops Cloud Deploy Pending:** Live Cloudflare Pages/Worker deployment belongs in private `azadi-vpn-ops`. Remaining release signing and installers belong to Milestone 7 (M7).
