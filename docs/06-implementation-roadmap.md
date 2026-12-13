# **06 — VibeCoding Implementation Roadmap & Release Checklist — Azadi VPN**

* **Document Path:** `docs/06-implementation-roadmap.md`  
* **Stage:** Stage 6 — Implementation Plan, QA & Release  
* **Status:** Approved (Locked — Stage 6 Complete; **Extended with `Phase M6.5` in `docs/08-bulletproof-architecture-v2.md`**)  
* **Target IDE:** Antigravity IDE (AI-Assisted VibeCoding)  
* **Prerequisite Reading:** `AGENTS.md` \+ `docs/01` through `docs/05` \+ `docs/08-bulletproof-architecture-v2.md`

> [!NOTE]
> **v2.0 Pre-Release Phase Order (`M6.5` -> `M7`):** [`docs/08-bulletproof-architecture-v2.md`](08-bulletproof-architecture-v2.md) is the official v2.0 reference for the hardened **Control Plane**, **`Aether v2.4.0+` WARP engine**, **`Global` dual-transport architecture**, and **`Phase M6.5` (`M6.5-A` through `M6.5-E`)**, which MUST be completed immediately after `M6` and strictly prior to **`M7` (Packaging, Installers & Release)**.

# **1\. Pre-Coding Setup Checklist (Local Environment)**

Before running Milestone 1 in Antigravity IDE, verify these local prerequisites:

* **Flutter SDK (Stable Channel)** installed with both **Android** (Android Studio / SDK / NDK) and **Windows** (Visual Studio C++ Desktop workload) targets passing `flutter doctor`.  
* **Go Toolchain** installed (only if compiling `libbox.aar` / `sing-box` locally; alternatively use pinned official `sing-box` release artifacts with SHA-256 verification).  
* **Google Drive Export Converted to `.md`:** Ensure `README.md`, `AGENTS.md`, and `docs/01`–`06` are saved as plain `.md` files inside the local project directory alongside `assets/`.  
* **Deferred Visual Assets Reminder:** Windows/Android Splash Screens (`azadi-splash-studio.html`) and 6-sound Sonic Identity (`azadi-sound-studio.html`) are now **locked**. Only final **UI/UX Screen Layouts** for Home, Settings, and About remain deferred to Milestone 6; use clean minimal structural layouts during Milestones 1–5.

# **2\. Phased VibeCoding Milestones (Execute Strictly One Milestone at a Time)**

AI Agents MUST complete, build, and verify each milestone before starting the next.

| Milestone | Scope & Deliverables | Acceptance Criteria (Done When...) |
| :---- | :---- | :---- |
| **M1 — Project Scaffold, Theme, Audio & Assets** | Initialize Flutter project (`me.azadivpn.app`), configure `play` & `direct` Android flavors, set up `.gitignore` security exclusions, wire Dark/Light tokens (`assets/azadi-color-studio.html`), register `Inter` \+ `IRANYekan` fonts, generate 48-icon widget wrapper (`assets/azadi-icon-kit.html`), configure EN (LTR) / FA (RTL) localization, bundle 6 audio assets (`assets/azadi-sound-studio.html`, converted to `.ogg` on Android / `.wav` on Windows), and implement 3 user audio toggles in Settings (`AUDIOFOCUS_NONE` on Android, Focus Assist respect on Windows) | App builds cleanly on both Windows & Android; Dark/Light and EN/FA (RTL) toggle instantly with exact brand colors, fonts, and zero third-party icons |
| **M2 — Animated Squircle Connect Button, Splash Screen & State Machine** | Build Riverpod `VpnController` (`IDLE`, `CONNECTING`, `CONNECTED`, `ERROR`) \+ live animated **Squircle** Azadi Tower Connect button (`assets/azadi-connect-button-studio.html`) \+ `prefers-reduced-motion` support \+ implement locked **1.7s Portal Awakening Splash Screen** (`assets/azadi-splash-studio.html`: Android 12+ `SplashScreen` API \+ Windows default `in-window-seamless` & optional `floating-card` mode) | All 4 button animations match the studio choreography at 60fps; temporary debug state switcher verifies transitions cleanly (removed before release) |
| **M3 — Android Multi-Core VPN Engine (`VpnService` \+ `libbox` \+ `Aether`)** | Integrate pinned `libbox.aar` (+ `hev-socks5-tunnel` fallback), `Aether 2.4.0` (MASQUE H3/H2 \+ WireGuard), Kotlin `AzadiVpnService` with `addDisallowedApplication("me.azadivpn.app")` self-exclusion and IPv4/IPv6 dual-stack \+ smart MTU tuning, prominent Play-compliant VPN disclosure dialog, Smart Route (`geoip-ir`/`geosite-ir`), Global `VLESS + Reality` \+ Emergency Rescue `sing-box` node runner, and OS Always-on VPN / Kill Switch shortcut | Real Android device connects in 1 tap via `Aether MASQUE` (Turbo) or signed `VLESS + Reality` (Global), passes DNS/IPv6 leak checks, and cleans up `VpnService` cleanly on disconnect |
| **M4 — Windows Multi-Core VPN Engine (Wintun Service \+ 8-Icon Tray)** | Build elevated `AzadiVpnService.exe` \+ ACL-hardened Named Pipe IPC \+ `sing-box` (`Wintun`) chained to `Aether 2.4.0` (Turbo), direct `VLESS + XTLS-Vision + Reality` (Global), and Emergency Rescue `sing-box` nodes \+ Auto-Connect on startup \+ taskbar-aware 8-icon System Tray (`assets/tray/`) | Real Windows 10/11 machine connects in 1 tap without daily UAC prompts, switches all 8 dark/light tray icons across all 4 states, and cleanly restores routes on exit/crash |
| **M5 — Local Offline Admin Tool, 7-Category Remote Control Plane & Zero-IP Telemetry** | Build (a) the private **Local Graphical Admin Tool** (`admin-tool/`, runs offline on the founder's PC to edit all 7 control categories visually and sign `remote-config.json` \+ `remote-config.sig` with the offline Ed25519 key for **Cloudflare Pages** deployment), (b) the client's `remote_config_service.dart` (Dual Public Key Ed25519 verification, Iran-Access mirrors & post-VPN retry, Announcements, Optional/Forced Update Gate with Google Play In-App Updates API vs Windows verified installer, 3 Ad Slots off by default, Dynamic Engine Priority, Clean WARP Endpoints & Emergency Rescue Nodes, Feature Flags, and Official Links), and (c) the **Zero-IP Cloudflare Worker** (`cloudflare-worker/`) \+ client `telemetry_service.dart` (anonymous active stats, engine success/failure rates, ad impressions/clicks, and scrubbed crash reports with Settings opt-out toggle). | Admin edits & signs config offline via the graphical tool and publishes to Cloudflare Pages; clients verify dual-key Ed25519 signatures, reject tampered JSON, enforce `min_required_version`, switch fallback priority remotely, and submit strictly IP-stripped anonymous metrics & scrubbed crash traces. |
| **M6 — Final Visual Polish (Splash & UI Layout)** | Apply finalized UI/UX screen layouts, spacing, and visual polish across Home, Settings, and About screens once delivered by the founder | Visual QA passes against founder's approved Splash Screens, WCAG 2.1 AAA CTA contrast, and unified single-experience UX (zero Gaming Mode clutter) |
| **M7 — QA, Leak Testing & Store/Desktop Release** | Run full QA & Leak Testing Matrix (Section 3), remove all debug flags, audit Android `play` manifest permissions, sign release builds, and publish | Zero critical bugs, zero DNS/IPv6 leaks, Google Play `.aab` passes pre-launch report, Windows installer signed & verified |

**Session Discipline:** After completing each milestone, update `CURRENT_STATE.md` and `CHANGELOG.md` before starting the next milestone.

# **3\. Mandatory QA & Security Verification Matrix**

Run every test below on real Windows and Android hardware before shipping v1.0:

| Test Area | Verification Method | Pass Criteria |
| :---- | :---- | :---- |
| **DNS Leak Test** | Connect VPN \-\> run `dnsleaktest.com` / `ipleak.net` extended test | Zero ISP DNS servers exposed for international queries |
| **IPv6 Leak Test** | Connect VPN on dual-stack Wi-Fi/5G \-\> check `ipleak.net` | No real ISP IPv6 address leaked outside tunnel |
| **Smart Route Verification** | Enable Smart Route \-\> test local `.ir` site \+ international IP check | Local traffic routes direct; international traffic exits through VPN |
| **Fallback Resilience** | Simulate blocked primary `Aether MASQUE` endpoint | App transitions smoothly across the full chain (`Aether MASQUE H3` \-\> `H2` \-\> `H2+Fragment` \-\> `WireGuard` \-\> `Emergency Rescue Nodes`) without crashing or hanging |
| **Network Handoff** | Switch Wi-Fi \<-\> Mobile Data (Android) or Sleep \-\> Wake (Windows) | Tunnel reconnects cleanly without stuck routes or dead internet |
| **Crash / Force-Quit Recovery** | Force-kill UI process on Windows & swipe-close app on Android | Tunnel either remains stable in foreground/service or tears down cleanly with internet restored |
| **Offline Startup Resilience** | Launch app with `azadivpn.me` blocked/unreachable | App opens normally, uses cached config, connects VPN, then silently fetches fresh config |
| **Forced Update Gate** | Point test manifest `min_required_version` above current version | VPN connection is blocked and non-dismissible Update Required gate displays properly |
| **Play Store Permission Audit** | Inspect merged `AndroidManifest.xml` of `play` release `.aab` | ZERO `REQUEST_INSTALL_PACKAGES`; only minimal required permissions (`INTERNET`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_SPECIAL_USE`, `POST_NOTIFICATIONS`) |

| Offline Admin Tool, Ed25519 & Zero-IP Telemetry Check | Publish test announcement, forced update, and emergency node via Local Admin Tool to Cloudflare Pages; serve tampered JSON; inspect outbound telemetry payload | Clients accept valid Ed25519-signed config, reject tampered JSON, and outbound `/api/v1/metrics` payloads contain zero IPs, zero usernames, and zero browsing data. |
| :---- | :---- | :---- |

# **4\. Release Checklists**

## **4.1 Google Play Release Checklist (`play` Flavor)**

1. Confirm `applicationId` equals `me.azadivpn.app` and `versionCode` / `versionName` are incremented.  
2. Build signed `.aab` (`flutter build appbundle --flavor play --release`) with `arm64-v8a` & `armeabi-v7a` native libs.  
3. Verify prominent in-app `VpnService` privacy disclosure is shown before OS VPN permission prompt.  
4. Complete Google Play Console **Data Safety**, **Ads Declaration** (accurate to active ad setup), and **`VpnService` Declaration** forms.  
5. Publish Privacy Policy live at `https://azadivpn.me/privacy`.  
6. Roll out to **Internal Testing** \-\> **Closed Testing** \-\> **Production**.

## **4.2 Windows Release Checklist**

1. Build release binary (`flutter build windows --release`) \+ bundle `AzadiVpnService.exe`, `sing-box`, `Wintun`, and `assets/`.  
2. Package into signed Windows installer (MSIX or Inno Setup `.exe` yielding `AzadiVPN-Setup-x64.exe`) with Authenticode certificate, and produce a portable package (`AzadiVPN-Portable-x64.zip`).  
3. Compute installer `SHA-256` hash and publish it in the Ed25519-signed `remote-config.json`.  
4. Verify clean install, upgrade over previous version, and clean uninstall (confirming `AzadiVpnService` and Wintun adapter are completely removed on uninstall).

