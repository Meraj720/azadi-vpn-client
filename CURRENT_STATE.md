# **CURRENT\_STATE.md — Azadi VPN Live Project State**

**Mandatory AI Agent Rule:** Read this file at the start of every coding session, and update it at the end of every completed milestone or significant task so project state never drifts between Antigravity IDE sessions.

* **Last Updated:** `2026-12-07`  
* **Current Phase:** **Android Phase — Step 1 Complete (Full Core Parity with Windows, `sing-box 1.14.5` Smart Route, Real Per-App Split Tunneling with Icons & Mobile Connection Logs — Verified Live on Irancell)** — Next: Android Leak/Handoff Checks & Mobile UI Polish (Step 2/3) & M7  
* **Target Version:** `v1.0.0` (Stage 1 Bootstrap MVP)  
* **Active Platforms:** Windows (10/11, x64/ARM64) & Android (API 26+, Google Play `play` flavor \+ `direct` flavor)

# **1\. Documentation & Asset Readiness**

| Component | Status | Notes |
| :---- | :---- | :---- |
| `README.md` & `AGENTS.md` | **Approved** | Master index & mandatory AI coding constitution |
| `docs/01-brand-identity.md` | **Approved** | `Azadi VPN`, `azadivpn.me`, `me.azadivpn.app`, EN/FA taglines & 13 slogans locked |
| `docs/02-visual-identity.md` | **Approved (Synced 2026-11-29)** | Icons, 8 Tray SVGs, Wordmarks, Lockups, Inter \+ IRANYekan, 5 HTML Studios, Android UI (12 Stitch HTML screens), Windows UI (28 Stitch HTML screens incl. Close Modal), System/EN/Audio defaults, `KB/s`–`MB/s` units, & circular `340–360px` Aura — all synced. |
| `docs/03-product-requirements.md` | **Approved** | Stage 1 MVP scope, 2 remote popup ad formats (off by default), announcements, optional/forced updates, Play Store rules |
| `docs/04-tech-stack-architecture.md` | **Approved** | Flutter \+ Riverpod, `sing-box` \+ `Aether 2.4.0` \+ Global `VLESS + Reality` (`global_nodes`) \+ Emergency Rescue Nodes, Cloudflare Pages \+ Local Admin Tool \+ Zero-IP Worker |
| `docs/05-security-privacy-threat-model.md` | **Approved** | Zero-Logs, DNS/IPv6 leak guard, Offline Ed25519 Dual-Key, Two-Repo GitHub boundary (`AGPL-3.0` public vs private ops) |
| `docs/06-implementation-roadmap.md` | **Approved** | 7 VibeCoding Milestones (M1–M7), QA matrix & release checklists |
| `docs/07-admin-operations-guide.md` | **Approved** | Founder non-technical runbook for all 7 remote controls & emergencies |

# **2\. Milestone Progress Tracker**

- [x] **M1 — Project Scaffold, Theme, Fonts, 48 Icons, Audio Engine & Localization** (`ed8787b`)  
- [x] **M2 — Animated Squircle Connect Button, 1.7s Splash Screen & Riverpod State Machine** (`e9b9b50`)  
- [x] **M3 — Android Multi-Core VPN Engine (`VpnService` \+ `libbox` \+ `Aether` \+ `Global VLESS Reality` \+ `hev-socks5-tunnel`)** (`6817bf8` \+ Android Step 1 sync — **Live Irancell & Filtered Wi-Fi Verified**)  
- [x] **M4 — Windows Multi-Core VPN Engine (`AzadiVpnService.exe` \+ `Wintun` \+ System/Local Proxy \+ `sing-box VLESS Reality` \+ 8-Icon Tray)** (`a15d551`)  
- [x] **M5 — Local Offline Admin Tool, Remote Control Plane & Zero-IP Telemetry Worker** (`3e9a70a`)  
- [x] **M6 — Final UI/UX Screen Layouts & Visual Polish (`Desktop 960×640 + 372×560 Tray Popover` & `Android 3-Tab Mobile`)** (`9e09e76`)  
- [ ] **M7 — Full QA, Leak Testing & Google Play / Windows Release**

# **3\. Immediate Next Action (For AI Agent)**

1. **Stage 1 Architecture Finalized (Complete & Verified):**
   * **Step 1:** Orphan core process cleanup (`cores/`-scoped Win32 sweep + per-core `JobObject`), automatic free loopback port fallback (`socksPort`, `mixedPort`, `clashApiPort`), strict end-to-end 204 Tunnel-Ready Gates (prior to WinINET System Proxy and post-Wintun startup), Windows TUN `mixed` stack with auto `gvisor` fallback, IPv6 TUN capture-and-reject, and 100% clean teardown (`CTRL_BREAK_EVENT` + `TerminateJobObject` + `FlushWindowsDnsCache` + WinINET guard).
   * **Step 2:** Fixed `.ir` Smart Route (`{"action":"sniff"}`, `auto_detect_interface: true`, `185.51.200.2` UDP `dns-direct` without empty `direct` detour per `sing-box 1.14.5`, `.ir` suffix + `geosite-ir`/`geoip-ir` rules), restored proven Step 1 `aether.exe` defaults, raised timeouts (`>= 18s`) with fast child-exit abort + stderr/exit-code diagnostics in Logs, added `AzadiVpnService.exe` version/path sync, removed Tor completely, and decluttered `Servers` & `Settings`.
   * **Step 3, Complete Psiphon Removal & Global `VLESS + XTLS-Vision + Reality`:** Removed all `Psiphon` & `Tor` code, models, UI, setup scripts, Android/Windows runners, and binaries (`app/windows/cores/pt/`); kept **Turbo (`Anti-Filter`)** on fast direct `Aether MASQUE` (`SingBoxConfigBuilder` + `aether.exe`); implemented **Global (`Anti-Sanction & AI`)** directly via `sing-box 1.14.5` `VLESS + XTLS-Vision + Reality` nodes (`vpn_routing.global_nodes` / `emergency_nodes` from Ed25519-signed `remote-config.json` or optional git-ignored `%LOCALAPPDATA%\AzadiVPN\global_node_override.json`) with ZERO hardcoded IPs/UUIDs/Reality keys and fast fail-over feedback (`vpnErrorGlobalNodeUnavailable`) when no Global node is active yet; added DNS flush, 25s Smart Reconnect watchdog, `Rescan Gateway`, atomic `.tmp` -> rename geo-rules updater, Named Pipe retries, and `CountryFlagIcon` vectors.  
2. **Android Leak/Handoff Testing & Mobile UI Polish (Active Next):** Complete remaining live DNS/IPv6 leak checks (`dnsleaktest.com`, `ipleak.net`), Wi-Fi <-> Cellular handoff checks, and founder-directed Android mobile UI polish (Step 3), after which release artifacts and signing proceed in M7.  
3. **Founder Offline Backup & Ops Repo Deployment:** Keep offline Ed25519 private keys (`F:\AzadiVPN-Offline-Keys\ed25519_private.key` and `ed25519_backup_private.key`) backed up to encrypted USB storage, and push `admin-tool/` + `cloudflare-worker/` strictly to the private `azadi-vpn-ops` repository.  
4. **Milestone 7 (M7 — Full QA, Leak Testing & Google Play / Windows Release):** Obtain founder approval on the M7 plan (Inno Setup `AzadiVPN-Setup-1.0.0-x64.exe`, Portable `.zip`, Android `key.properties` signing & final QA matrix) and execute release packaging.

# **4\. Known Deferred Items & Open Blockers**

* **Live Hardware QA Status:** Windows desktop live QA is signed off. Android Step 1 (Smart Connect/Turbo/Global core sync, `sing-box 1.14.5` `.ir` Smart Route, full-speed Irancell mobile data, and fast Split Tunneling with real app icons) is verified live on physical hardware (`Xiaomi 2201116PG`, Android 13); remaining DNS/IPv6 leak tests, Wi-Fi <-> Cellular handoff, and Mobile UI polish are next.  
* **Ops Cloud Deploy Pending:** Live Cloudflare Pages/Worker deployment belongs in private `azadi-vpn-ops`. Remaining release signing and installers belong to Milestone 7 (M7).
