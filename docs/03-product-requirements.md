# **03 — Product Requirements Document (PRD) — Azadi VPN**

* **Document Path:** `docs/03-product-requirements.md`  
* **Stage:** Stage 3 — Product Requirements (PRD)  
* **Status:** Approved (Locked — Stage 3 Complete)  
* **Target Platforms:** Windows (10/11, x64/ARM64) & Android (API 26+ / Android 8.0+, Google Play ready)  
* **Official Identifiers:** Brand `Azadi VPN` \| Domain `azadivpn.me` \| App ID `me.azadivpn.app`  
  \|---\|

# **1\. Product Scope & Two-Stage Roadmap**

| Release Phase | Core Objective | Network Engine | Monetization & Ecosystem |
| :---- | :---- | :---- | :---- |
| **Stage 1 — v1.0 (MVP Launch)** | Zero-server-cost, flagship free VPN client for Windows & Android | Automatic unified connection: **Turbo** (`Aether MASQUE / WG` \+ `sing-box`), **Global** (`sing-box VLESS + XTLS-Vision + Reality` via signed remote config), \+ Emergency Rescue nodes | Admin-controlled remote ad slots (Image Popup & Video Popup — off by default when no active campaign; optional Donate button linked via remote config); global admin announcements; optional/forced updates |
| **Stage 1 — v1.1+ (Post-MVP)** | Power-user controls & deeper OS integration | Same core \+ refined diagnostics | Per-app Split Tunneling (Android & Windows), Windows WFP Kill Switch, optional BYO config/subscription import (QR / Clipboard) if later approved |
| **Stage 2 — Commercial Expansion** | Tier-1 paid VPN service synced with `azadivpn.me` | Dedicated `sing-box` servers (`VLESS + Reality` & `Hysteria2`) | 5 GB/month free tier \+ 100% crypto subscriptions (NOWPayments / Plisio), user accounts & device management |

# **2\. Core User Experience (Unified 1-Tap Connection)**

* **Single Unified Flow:** Users tap/click the central animated **Squircle** Azadi Tower Connect button (`assets/azadi-connect-button-studio.html`) to establish an encrypted tunnel automatically.  
* **No Mode Clutter:** Explicitly NO "Gaming Mode", NO manual two-mode toggle, and NO complex protocol selection required on the main screen.  
* **Deterministic 4-State Connection Machine:**  
  1. `IDLE` (Disconnected) — Neutral slate icon & tray; ready for 1-tap connect.  
  2. `CONNECTING` (including `RECONNECTING`) — Amber animated state; executes automatic connection & fallback chain (Primary WARP/MASQUE \-\> `sing-box` optimization \-\> Global `VLESS + Reality` / Emergency Rescue) without exposing raw technical jargon.  
  3. `CONNECTED` (Protected) — Persian Turquoise active icon & tray; displays clean session timer (`tabular-nums`), live status pill, and basic connection info.  
  4. `ERROR` — Crimson tactile shake & error tray; shows calm, actionable bilingual error message with instant retry.  
* **Bilingual & Theme Support:** Instant switching between Persian (`IRANYekan`, RTL) and English (`Inter`, LTR), and Dark-First (`Midnight Lapis Navy`) vs. Light (`Joshaghan Marble`) themes.

# **3\. Feature Matrix & Phasing (v1.0 vs. v1.1+ vs. Stage 2\)**

| Feature | v1.0 (MVP) | v1.1+ | Stage 2 | Implementation Notes |
| :---- | :---- | :---- | :---- | :---- |
| **1-Tap Auto VPN Connection (`Aether MASQUE` \+ `sing-box` \+ `Global VLESS Reality` / Rescue)** | Required | Enhanced | \+ Dedicated | Two clean Free modes (`Turbo` & `Global`) + automatic fallback chain; zero manual server hunting needed |
| **Smart Route (Local / Iran Traffic Bypass)** | Required | Required | Required | Clean `sing-box` rule-set toggle (`geoip-ir` / `geosite-ir` \+ LAN direct); low risk, high daily value |
| **Auto-Connect (Startup / Launch)** | Required | Required | Required | Windows startup \+ auto-connect option; Android launch auto-connect \+ deep link to OS Always-on VPN |
| **Android Native Kill Switch Shortcut** | Required | Required | Required | Deep-link to Android OS native *Always-on VPN / Block connections without VPN* (zero hacks, Play-safe) |
| **Global Admin Announcements** | Required | Required | Required | Remote-controlled bilingual broadcast banners/modals from admin |
| **Version Check \+ Optional & Forced Update Gate** | Required | Required | Required | Respects Google Play policy on Play builds (see Section 4.2 & Section 6\) |
| **Remote-Controlled Ad Slots (Image Popup & Video Popup — NO Fixed Banner)** | Required | Required | Free Tier | Image Popup & Video Popup slots independently toggleable by admin via remote config; fixed banners explicitly excluded to keep UI clean; disabled by default |
| **Windows System Tray (Dark/Light 4-State)** | Required | Required | Required | Uses `assets/tray/` 8-icon set with quick Connect/Disconnect/Quit menu |
| **Split Tunneling (Per-App Bypass)** | Deferred | Planned | Included | Deferred to v1.1 to avoid Windows process/WFP edge cases in v1.0 |
| **Windows Hard Kill Switch (WFP Firewall)** | Deferred | Planned | Included | Deferred to v1.1 until core tunnel stability is proven in production |
| **BYO Config / Subscription Import (QR / Clipboard)** | Excluded | Optional | Optional | Not planned for v1.0; architecture keeps core extensible for future decision |
| **Donate Button (Official Support Link)** | Required | Excluded | Excluded | Donate button opens `official_links.donate` from remote config; VIP Affiliate/Bridge remains Excluded |
| **User Accounts, 5 GB Free Tier & Crypto Billing** | Excluded | Excluded | Required | Strictly Stage 2; do not scaffold UI or backend auth in Stage 1 |

# **4\. Admin Remote Control Plane (Zero-Server-Cost JSON Manifest)**

To preserve zero server cost in Stage 1 while giving the founder full operational control across all installed Windows and Android clients, the app fetches a lightweight, signed/verified remote JSON configuration (hosted on azadivpn.me / Cloudflare Pages / GitHub fallback mirror) on startup and periodically in the background.

## **4.1 Global Admin Broadcast Messages (Announcements)**

* **Purpose:** Allow the admin to notify all users globally during network disruptions, ISP blocks, maintenance, or important releases.  
* **Capabilities:**  
  * Bilingual payload (`title.en`, `title.fa`, `body.en`, `body.fa`).  
  * Severity levels: `info` (`#38BDF8`), `warning` (`#F59E0B`), `critical` (`#EF4444`).  
  * Targeting: All platforms, `windows` only, or `android` only; optional version filter.  
  * Display mode: `banner` (top/inline card) or `modal` (dialog), with unique `message_id` so dismissible messages stay dismissed once read, while `persistent: true` messages remain visible until cleared by admin.  
  * Optional CTA link (HTTPS only, opens safely in external browser).

## **4.2 Version Control, Auto-Update & Mandatory Forced Updates**

* **Schema Fields:** `latest_version`, `min_required_version`, `release_notes` (`en`/`fa`), `download_url` (per platform), `play_store_url`.  
* **Optional Update (`current_version < latest_version` AND `current_version >= min_required_version`):**  
  * Displays a non-blocking update prompt showing release notes.  
  * If the user agrees:  
    * **Windows:** Downloads verified signed installer and triggers smooth in-app update.  
    * **Android (Google Play Flavor):** Triggers Google Play's official **Flexible In-App Update API** (or opens the Play Store listing).  
    * **Android (Direct APK Flavor, if distributed outside Play Store):** Opens verified download URL / release page.  
* **Mandatory Forced Update (`current_version < min_required_version`):**  
  * Blocks VPN connection and displays a clean, non-dismissible full-screen **"Update Required"** gate explaining that the current version is deprecated/patched.  
  * **Windows:** Direct button to download & install the mandatory update immediately.  
  * **Android (Google Play Flavor):** Triggers Google Play's official **Immediate In-App Update API** (or blocks usage with a direct button to Google Play).  
* **Offline Fail-Safe:** If the remote config endpoint is unreachable (e.g., blocked before VPN connects), the app MUST NOT lock out the user—it falls back to cached config and retries silently after the VPN connects.

## **4.3 Remote-Controlled Ad & Sponsor Placements**

* **Supported Slot Types (All Independently Toggleable by Admin):**  
  1. **Image Popup Modal (`popup`):** Dismissible promotional image modal with explicit close button and frequency cap (`max_per_day` / `cooldown_hours`).  
  2. **Video Popup Modal (`video`):** Short promotional/sponsor video placement with visible countdown/skip control, mute toggle, and strict frequency cap.  
  3. **UI/UX Cleanliness Guardrail:** Fixed/inline banner ads are NOT used on the Home screen to preserve flagship UI/UX cleanliness.  
* **Operational Guardrails:**  
  * Every slot has an independent `enabled: boolean` flag (default `false` when no active advertiser/campaign exists — zero empty ad boxes shown).  
  * Every ad MUST be clearly badged (`Sponsored` / `حامی پروژه`).  
  * Ads MUST NEVER delay, interrupt, or break an active VPN tunnel, and MUST fail silently if media fails to load.  
  * Design the ad slot interface cleanly so it supports direct admin-configured sponsor media (image/video \+ HTTPS click URL) in Stage 1 without invasive tracking SDKs, while remaining extensible if a Google-Play-compliant ad network is ever added later.

# **5\. Official Website (`azadivpn.me`) Integration & Extensibility**

Even though `azadivpn.me` will launch shortly after or alongside Stage 1, the client MUST be engineered for seamless website coordination from Day 1:

* **Centralized Endpoint Registry:** All remote config, status, release manifest, privacy policy, and support URLs resolve through a single configurable base domain (`https://azadivpn.me/...`) with resilient mirror fallback (for censored networks).  
* **Deep-Link Readiness:** Register `azadivpn://` URI scheme (and Android App Links / HTTPS universal links once website is live) so future website actions (announcements, support guides, and Stage 2 account login / subscription activation) hand off cleanly to the app.  
* **Versioned API Contract (`v1`):** Structure remote JSON schemas with an explicit `schema_version` field so future website/backend upgrades never break older clients.

# **6\. Google Play Store Compliance Requirements (Mandatory)**

Because Azadi VPN will be published on Google Play, AI Agents MUST enforce these hard compliance rules in the Android codebase from Day 1:

1. **Google Play `VpnService` Policy:**  
   * Clearly disclose VPN usage and display a prominent in-app privacy/VPN consent disclosure before requesting Android `VpnService` permission.  
   * NEVER use `VpnService` to intercept, modify, redirect, or monetize traffic/ads from other apps.  
   * Encrypt all user data from device to VPN tunnel endpoint.  
2. **Strict No-Self-Update Rule on Play Builds:**  
   * The Google Play release flavor (`play`) MUST NEVER declare `REQUEST_INSTALL_PACKAGES` and MUST NEVER download/execute external `.apk` files. All Play Store updates MUST use Google Play In-App Updates API or link to the Play Store listing.  
   * If a standalone direct-download APK is also shipped (e.g., via GitHub/website), isolate self-update logic strictly into a separate `direct` build flavor.  
3. **Google Play Better Ads & Data Safety Compliance:**  
   * No unexpected interstitials/videos on app exit or disguising ads as system/Connect buttons.  
   * Zero hidden telemetry or undeclared third-party trackers so the Google Play Data Safety form remains accurate and clean.  
4. **Target SDK & 64-Bit Compliance:**  
   * Target the latest required Android API level, ship Android App Bundle (`.aab`), and include `arm64-v8a` native `sing-box` libraries.

# **7\. Non-Functional Requirements**

* **Performance:** Cold app launch under 2 seconds; UI remains 60fps smooth while tunnel connects in a background isolate/thread.  
* **Resilience Under Censorship:** Remote config fetch must support fallback mirrors and retry automatically *after* VPN connects so initial censorship cannot break announcements or updates.  
* **Privacy:** Zero logging of browsing history, DNS queries, or destination IPs; any opt-in crash/diagnostic export stays strictly local unless explicitly shared by the user.  
* **Maintainability:** Clean modular separation (`ui/`, `core/`, `platform/`, `config/`) per `AGENTS.md`.

