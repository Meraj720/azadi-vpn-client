# **04 — Tech Stack & System Architecture — Azadi VPN**

* **Document Path:** `docs/04-tech-stack-architecture.md`  
* **Stage:** Stage 4 — Tech Stack & Architecture  
* **Status:** Approved (Locked — Stage 4 Complete; **v2.0 Control Plane & Hardening Extensions in `docs/08-bulletproof-architecture-v2.md`**)  
* **Target Platforms:** Windows (10/11, x64/ARM64) & Android (API 26+, Google Play `.aab` `play` flavor \+ optional `direct` `.apk` flavor)  
* **Client Open-Source License:** `AGPL-3.0` (aligned with `Aether` and `sing-box`; independent `Azadi VPN` branding with full upstream credits)

> [!NOTE]
> **v2.0 Pre-Release Reference (`Phase M6.5`):** [`docs/08-bulletproof-architecture-v2.md`](08-bulletproof-architecture-v2.md) is the authoritative v2.0 specification for the **Control Plane** (Cloudflare Worker Broker `/v2/config`, KV Subset Partitioning, 4-channel fallback with DoH TXT discovery, and canonical `Ed25519`-signed v2 envelope), the **`WARP` engine (`Aether v2.4.0+`)**, the **`Global` dual-transport architecture** (`VLESS + XTLS-Vision + Reality` + Cloudflare CDN `VLESS + XHTTP/WS + TLS + ECH`), and the **`M6.5` (`M6.5-A`–`M6.5-E`)** hardening sequence executed before **`M7`**.

# **1\. Locked Flagship Tech Stack**

1. 

| Layer | Locked Technology | Rationale |
| :---- | :---- | :---- |
| **Cross-Platform App Framework** | **Flutter (Dart 3.x, Impeller Engine)** | Single codebase for Windows & Android; 60/120fps rendering for the animated Squircle Azadi Tower button, Persian `IRANYekan` RTL, and 48 Pure Technical Monoline SVGs; proven in flagship cross-platform `sing-box` clients |
| **State Management** | **Riverpod** | Compile-safe, testable, deterministic 4-state VPN machine (`IDLE`, `CONNECTING`, `CONNECTED`, `ERROR`) |
| **TUN & Routing Gateway Core** | **`sing-box` (Go) — `libbox.aar` on Android (+ `hev-socks5-tunnel` lightweight fallback) & `sing-box` \+ `Wintun` on Windows** | System-wide TUN capture, zero-leak DNS, Smart Route (`geoip-ir` / `geosite-ir`), TLS Fragmentation, Stage 1 Emergency Rescue `VLESS/Trojan` configs, and zero-rewrite Stage 2 dedicated servers (`VLESS + Reality` & `Hysteria2`) |
| **Stage 1 Primary Free Core** | **`Aether` (v2.4.0+)** | High-resilience free public-network core supporting `MASQUE` (HTTP/3 QUIC & HTTP/2 TCP — default), `WireGuard`, `WARP-in-MASQUE`, `MASQUE-in-MASQUE`, and smart gateway scanning |
| **Stage 1 Global / Rescue Core** | **`sing-box` Direct `VLESS + XTLS-Vision + Reality` (`global_nodes`) & Signed `emergency_nodes`** | Zero-hardcoded anti-sanction & AI access path (delivered via Ed25519-signed `remote-config.json`), invoked for Global mode and emergency rescue |
| **Android Platform Layer** | **Kotlin (`VpnService`) \+ Google Play `in_app_update` API** | Native `VpnService` foreground service, strict `play` vs `direct` build flavor separation |
| **Windows Platform Layer** | **Elevated Windows Service (`AzadiVpnService.exe`) \+ `Wintun` \+ `tray_manager`** | Runs privileged TUN adapter in background without daily UAC prompts; auto-switches 8 dark/light tray icons (`assets/tray/`) |
| **Admin Remote Control Plane & Web Host** | **Cloudflare Pages (Free) on `azadivpn.me` \+ Local Offline Graphical Admin Tool** | Zero server cost, near-zero attack surface (no PHP/MySQL server to hack), handles massive traffic & DDoS free, and keeps the Ed25519 private signing key 100% offline on the founder's machine |
| **Privacy-First Analytics & Crash Diagnostics** | **Cloudflare Worker (`azadivpn.me/api/v1/metrics`, Zero-IP/Zero-PII) \+ Cloudflare Web Analytics \+ Google Play Console** | Accurate operational visibility (active users, engine success/failure rates, ad impressions/clicks, and scrubbed crash stack traces) with zero IP storage, zero device fingerprinting, and zero third-party ad/tracker SDKs |

# **2\. Chained Multi-Core VPN Architecture**

Inspired by proven multi-core censorship-circumvention architectures (`8vpn` / `Se7en Pro`), Azadi VPN uses a clean **chained modular pipeline** hidden behind a single unified 1-tap `Squircle` Connect button:

2. 

```
Device Apps -> OS TUN (Android VpnService / Windows Wintun) -> sing-box (DNS + Smart Route + TLS Frag)
    ├── Stage 1 Turbo Path:        -> Local SOCKS5 -> Aether 2.4.0 (MASQUE H3/H2 -> WireGuard) -> Open Internet
    ├── Stage 1 Global Path:       -> sing-box Direct -> VLESS + XTLS-Vision + Reality (from signed remote config) -> Open Internet
    ├── Stage 1 Iran-Access Rescue:-> sing-box Direct -> Admin Emergency Rescue Nodes (VLESS/Trojan/CDN) -> Open Internet
    └── Stage 2 Commercial Path:   -> sing-box Direct -> Dedicated Azadi VPN Servers (VLESS+Reality / Hysteria2) -> Open Internet
```

## **2.1 Automatic Orchestration & Fallback Rules**

3. 1\. User taps the **Squircle** Connect button \-\> State moves `IDLE` \-\> `CONNECTING`.  
4. 2\. `VpnController` follows the admin-configurable `engine_priority` list (default: `aether_masque` \-\> `aether_wg` \-\> `emergency_nodes`) for Turbo, or signed `global_nodes` (`global_reality`) directly in Global mode.  
5. 3\. Each transport runs a fast connectivity probe (HTTPS 204 check within 6–8 seconds). If a transport fails or times out, the orchestrator advances automatically to the next transport without exposing technical jargon or requiring manual mode switching.  
6. 4\. On verified connectivity \-\> `CONNECTED` (updates tray/notification, starts `tabular-nums` timer, triggers silent post-VPN `remote-config.json` refresh if initial fetch was blocked).  
7. **5\. Android TUN Fallback:** If `libbox.aar` ever fails to initialize on an edge-case Android device, fall back cleanly to `hev-socks5-tunnel` for Stage 1 SOCKS5 routes.

# **3\. Repository & Codebase Structure**

* 

```
Azadi VPN Project/
├── README.md & AGENTS.md
├── docs/                           # 01–06 specifications
├── assets/                         # Brand SVGs, Tray icons, Fonts, 3 HTML studios
├── app/                            # Flutter Windows & Android client (AGPL-3.0)
│   ├── lib/
│   │   ├── main.dart
│   │   ├── app.dart
│   │   ├── config/                 # settings/, remote config schemas & persistence
│   │   ├── core/
│   │   │   ├── audio/              # sound_effect.dart, audio_service.dart
│   │   │   ├── constants/          # brand_constants.dart, asset_paths.dart, endpoint_constants.dart
│   │   │   ├── vpn/                # vpn_state.dart, vpn_controller.dart, core_orchestrator.dart, singbox_config_builder.dart
│   │   │   ├── remote_config/      # remote_config_models.dart, remote_config_service.dart (Ed25519), announcement_service.dart, update_service.dart, ad_manager.dart, telemetry_service.dart
│   │   │   └── l10n/               # EN (LTR, Inter) & FA (RTL, IRANYekan / Vazirmatn fallback)
│   │   ├── platform/               # audio/, android_vpn_bridge.dart, windows_vpn_bridge.dart, tray_service.dart
│   │   └── ui/                     # theme/, icons/ (48 kit), widgets/ (Squircle button, announcements, forced update, popup_ad_dialog.dart, video_ad_modal.dart), screens/
│   ├── android/                    # Kotlin VpnService, SoundEffectManager, libbox.aar, play & direct flavors
│   └── windows/                    # Audio channel, Elevated AzadiVpnService.exe, Wintun, Named Pipe IPC
├── admin-tool/                     # Private Local Graphical Admin Tool (Offline Ed25519 signing utility)
└── cloudflare-worker/              # Lightweight Zero-IP metrics & scrubbed crash intake worker
```

# **4\. Platform-Specific Integration Details**

## **4.1 Android (`app/android/`)**

* **Build Flavors (Mandatory for Google Play):**  
  * `play`: Published as `.aab` (`arm64-v8a`, `armeabi-v7a`). Uses Google Play **In-App Updates API** (`Flexible` optional / `Immediate` forced). ZERO `REQUEST_INSTALL_PACKAGES` permission.  
  * `direct`: Optional standalone `.apk` for GitHub / `azadivpn.me`.  
* **Foreground Service & Consent:** `AzadiVpnService` (`VpnService`, `foregroundServiceType="specialUse"`), prominent bilingual privacy/VPN disclosure before `VpnService.prepare()`, deterministic cleanup on `onRevoke()`/`onDestroy()`.  
* **Mandatory Self-Exclusion & Loop Prevention:** `AzadiVpnService` MUST call `VpnService.Builder.addDisallowedApplication("me.azadivpn.app")` so the core's own outbound sockets (Aether / `sing-box` / Global VLESS+Reality) never loop back into the TUN interface.  
* **Network Resilience & Audio Focus:** Support IPv4/IPv6 dual-stack with smart MTU tuning and automatic reconnect on Wi-Fi \<-\> Mobile Data handoff. Play UI/status audio (`assets/azadi-sound-studio.html`) via `SoundPool` with `AUDIOFOCUS_NONE` so user music/podcasts are never interrupted. For `direct` flavor releases, publish split per-ABI APKs (`arm64-v8a`, `armeabi-v7a`) plus a `universal` APK alongside the Google Play `.aab`.

## **4.2 Windows (`app/windows/`)**

* **Privilege Separation:** Unprivileged Flutter UI communicates via ACL-hardened Named Pipe with elevated `AzadiVpnService.exe` (installed once during setup via Inno Setup / MSIX), avoiding daily UAC prompts.  
* **System Tray:** Auto-detects Windows Light/Dark taskbar (`SystemUsesLightTheme`) and switches dynamically across all 8 icons in `assets/tray/`.  
* **Dual Distribution (Setup \+ Portable):** Ship both a signed Inno Setup / MSIX installer (`AzadiVPN-Setup-x64.exe`, which registers `AzadiVpnService.exe` once with zero daily UAC prompts) and a clean portable zip (`AzadiVPN-Portable-x64.zip`) for power users.  
* **Splash & Audio Integration:** Support both `in-window-seamless` (default `960×640`) and `floating-card` (`460×312`) splash modes via Settings (`appearance.windowsSplashMode`), and strictly respect Windows Focus Assist / Mute when playing sounds from `assets/azadi-sound-studio.html`.

# **5\. Cloudflare Pages Remote Control Plane, Local Admin Tool & v1 JSON Contract**

The founder uses the **Local Graphical Admin Tool** offline on their computer to edit all 7 categories visually, sign `remote-config.json` offline with **Ed25519** (verified by **Dual Public Keys** embedded in the client for safe Key Rotation), and publish to **Cloudflare Pages (`https://azadivpn.me/api/v1/remote-config.json`)** plus optional Iran-Access Mirror(s).

* 

```json
{
  "schema_version": 1,
  "updated_at": "2026-11-23T00:00:00Z",
  "ttl_seconds": 3600,
  "mirrors": [
    "https://azadivpn.me/api/v1/remote-config.json",
    "https://backup-mirror.example/api/v1/remote-config.json"
  ],
  "official_links": {
    "website": "https://azadivpn.me",
    "privacy_policy": "https://azadivpn.me/privacy",

    "support": "https://azadivpn.me/support",
    "donate": "https://azadivpn.me/donate",
    "telegram": ""
  },
  "feature_flags": {
    "smart_route_enabled": true,
    "emergency_rescue_enabled": false
  },
  "vpn_routing": {
    "engine_priority": ["aether_masque", "aether_wg", "emergency_nodes"],
    "clean_warp_endpoints": [],
    "global_nodes": [],
    "emergency_nodes": []
  },
  "app_version": {
    "android": {
      "latest_version": "1.0.0",
      "min_required_version": "1.0.0",
      "play_store_url": "https://play.google.com/store/apps/details?id=me.azadivpn.app",
      "direct_download_url": "https://azadivpn.me/download/android",
      "release_notes": { "en": "Initial release.", "fa": "نسخه اولیه." }
    },
    "windows": {
      "latest_version": "1.0.0",
      "min_required_version": "1.0.0",
      "download_url": "https://azadivpn.me/download/windows",
      "sha256": "",
      "release_notes": { "en": "Initial release.", "fa": "نسخه اولیه." }
    }
  },
  "announcements": [
    {
      "id": "ann-2026-001",
      "enabled": false,
      "platforms": ["windows", "android"],
      "severity": "info",
      "display_mode": "banner",
      "persistent": false,
      "title": { "en": "", "fa": "" },
      "body": { "en": "", "fa": "" },
      "cta_label": { "en": "", "fa": "" },
      "cta_url": ""
    }
  ],
  "ads": {
    "popup": {
      "enabled": false,
      "campaign_id": "",
      "platforms": ["windows", "android"],
      "image_url": "",
      "title": { "en": "", "fa": "" },
      "body": { "en": "", "fa": "" },
      "cta_label": { "en": "", "fa": "" },
      "click_url": "",
      "cooldown_hours": 24,
      "max_per_day": 1
    },
    "video": {
      "enabled": false,
      "campaign_id": "",
      "platforms": ["windows", "android"],
      "video_url": "",
      "poster_url": "",
      "skip_after_seconds": 5,
      "click_url": "",
      "cooldown_hours": 24,
      "max_per_day": 1
    }
  }
}
```

## **5.1 Privacy-First Telemetry & Crash Event Schema**

The `telemetry_service.dart` module sends ONLY anonymous, IP-stripped events to `https://azadivpn.me/api/v1/metrics`:

* `app_active`: platform, app\_version, os\_major, locale  
* `vpn_connect_result`: engine, success/error\_code, duration\_ms\_bucket  
* `ad_event`: campaign\_id, slot\_type, impression/click  
* `crash_report`: scrubbed exception type, stack trace with all usernames/IPs/domains stripped  
* Because `sing-box` is already the system-wide TUN core, Stage 2 commercial expansion (`VLESS + Reality` / `Hysteria2` dedicated servers, 5 GB/month free tier, and NOWPayments/Plisio crypto subscriptions) plugs directly into `core/vpn/` and `endpoint_constants.dart` with zero rewrite of the UI or platform TUN layer.

