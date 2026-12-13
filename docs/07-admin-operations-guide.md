# **07 — Admin Operations Guide (Runbook) — Azadi VPN**

| Key Attribute | Value |
| :---- | :---- |
| **Document Path** | `docs/07-admin-operations-guide.md` |
| **Stage** | Operations & Control Plane Runbook |
| **Status** | Approved (Locked; **v2.0 Worker Broker & KV Operations in `docs/08-bulletproof-architecture-v2.md`**) |
| **Audience** | Project Founder / Admin (non-technical step-by-step playbook) & AI Agent building `admin-tool/` |

> [!NOTE]
> **v2.0 Control Plane & Architecture Reference:** [`docs/08-bulletproof-architecture-v2.md`](08-bulletproof-architecture-v2.md) is the official v2.0 reference for the **Control Plane** (offline `Ed25519` KV partition signing in `admin-tool/`, Cloudflare Worker Broker `/v2/config`, Subset Partitioning, DoH TXT mirror discovery), the **`WARP` engine (`Aether v2.4.0+`)**, the **`Global` dual-transport architecture**, and the **`M6.5` (`M6.5-A`–`M6.5-E`)** phase sequence prior to **`M7`**.

---

# **1\. Golden Rules Before Making Any Remote Change**

1. **Never Edit `remote-config.json` Manually by Hand:** Always use the **Local Graphical Admin Tool** (`admin-tool/`) on your computer so JSON syntax is validated and signed automatically.  
2. **Never Share or Upload Your Ed25519 Private Key:** Your `ed25519_private.key` stays strictly offline on your computer (with 1 encrypted USB backup). Never upload it to GitHub, Google Drive, or Cloudflare.  
3. **Every Change Takes Effect Safely:** Clients cache the last verified config and re-check on launch, every `ttl_seconds` (default 1 hour), and immediately after connecting to the VPN.

---

# **2\. Standard Publishing Workflow (4 Steps)**

Whenever you want to publish a message, update, ad campaign, or emergency route:

1. **Open Local Admin Tool:** Launch `admin-tool/` locally in your browser/desktop app.  
2. **Make Your Changes Visually:** Edit only the section you need (see Sections 3–7 below) and review the live preview.  
3. **Sign Offline:** Click **Generate & Sign** and select your local `ed25519_private.key`. The tool outputs two verified files:  
   * `remote-config.json`  
   * `remote-config.sig`  
4. **Publish to Cloudflare Pages (+ Mirror if active):** Upload/push both files to your private `azadi-vpn-ops` repository. Cloudflare Pages deploys them automatically to `https://azadivpn.me/api/v1/remote-config.json` within \~30 seconds. If an Iran-Access Mirror is active, copy the exact same two files to the Mirror.

---

# **3\. Step-by-Step Playbooks for All 7 Admin Controls**

## **3.1 Sending a Global Admin Announcement**

* Open **Announcements** tab in `admin-tool/`.  
* Assign a **new unique ID** (e.g., `ann-2026-002`) — reusing an old ID will keep the message hidden for users who previously dismissed it.  
* Enter both **English** and **Persian** title & body.  
* Choose **Severity**:  
  * `info` (Blue) — General news or tips.  
  * `warning` (Amber) — Temporary slowdown or maintenance notice.  
  * `critical` (Red) — Severe ISP outage or urgent action needed.  
* Set `persistent: true` only for critical notices that should stay visible until you turn `enabled: false`.

## **3.2 Releasing an Optional vs. Mandatory Forced Update**

* **Before publishing any forced update:** Confirm the new build is already live on **Google Play** (for Android) and uploaded to `azadivpn.me/download/windows` with its verified `SHA-256` checksum (for Windows). Never lock users out before the update is downloadable\!  
* **Optional Update:** Increase `latest_version` (e.g., `1.0.0` \-\> `1.1.0`) while keeping `min_required_version` at `1.0.0`. Users see a polite prompt and can update when ready.  
* **Mandatory Forced Update:** Increase **both** `latest_version` and `min_required_version` to the patched version (e.g., `1.0.2`). All older installs will be locked on the "Update Required" gate until updated (Google Play In-App Update on Play builds; verified installer on Windows).

## **3.3 Managing the 2 Popup Ad & Sponsor Formats (Image Popup & Video Popup)**

* ONLY 2 popup formats exist (`popup` for Image Popup and `video` for Video Popup — both `enabled: false` by default; no fixed banner is ever shown on the Home screen).  
* When launching a campaign:  
  1. Assign a new `campaign_id` (e.g., `camp-2026-11-partnerA`) so Zero-IP analytics tracks impressions & clicks cleanly.  
  2. Host banner image / short video on HTTPS (`azadivpn.me/media/...`).  
  3. Set responsible frequency caps (`cooldown_hours: 24`, `max_per_day: 1`, `skip_after_seconds: 5` for video) to protect brand prestige and Google Play compliance.  
  4. Always verify `click_url` starts with `https://` and test on both Dark & Light themes before publishing.

## **3.4 Changing Engine Priority & Updating Clean WARP Endpoints**

* Under **VPN Routing**, reorder `engine_priority` (default: `aether_masque`, `aether_wg`, `emergency_nodes`) if an ISP temporarily blocks one transport, and manage `global_nodes` (`VLESS + XTLS-Vision + Reality` for Global Anti-Sanction & AI mode).  
* Paste newly verified clean Cloudflare IP:port pairs into `clean_warp_endpoints` whenever needed — clients pick them up without an app update.

## **3.5 Iran-Access / National Intranet Blackout Emergency Playbook**

When severe nationwide blackouts ("Iran-Access") occur:

1. Enable `feature_flags.emergency_rescue_enabled = true`.  
2. Add working rescue `sing-box` nodes (`VLESS + Reality` / Trojan / CDN) into `vpn_routing.emergency_nodes` (or `vpn_routing.global_nodes`) and move `emergency_nodes` higher in `engine_priority` if `Aether` routes are completely blocked.  
3. Publish a `warning`/`critical` bilingual announcement explaining that Emergency Mode is active.  
4. Upload the signed `remote-config.json` \+ `.sig` to **both** `azadivpn.me` (Cloudflare Pages) **and** your active Iran-Access Mirror(s).  
5. Once normal connectivity returns, set `emergency_rescue_enabled = false` and clear temporary rescue nodes.

## **3.6 Feature Flags, Mirrors & Official Links**

* Use `feature_flags` to instantly disable a misbehaving feature (e.g., `smart_route_enabled`) without waiting for an app store review.  
* Update `official_links` (`website`, `donate`, `privacy_policy`, `support`, `telegram`) anytime a URL changes — all installed apps update automatically.

---

# **4\. Reviewing Privacy-First Analytics & Crash Diagnostics**

Check your Cloudflare Worker Dashboard (azadivpn.me/api/v1/metrics) \+ Google Play Console \+ Cloudflare Web Analytics weekly:

* **Health Check:** Watch `vpn_connect_result` success rate per engine (`aether_masque`, `aether_wg`, `global_reality`). A sudden drop signals an ISP block — respond via Section 3.4 or 3.5.  
* **Bug Triage:** Inspect `crash_report` counts (scrubbed stack traces) and Google Play ANR/Crash reports; prioritize fixes in the next patch release.  
* **Sponsor Reporting:** Export `ad_event` impression and click totals by `campaign_id` to share transparent performance reports with advertisers.

---

# **5\. Account Security & Key Rotation Checklist**

* **4 Critical Accounts (Mandatory App 2FA / Passkeys — NEVER SMS):**  
  1. Domain Registrar (**Porkbun** — enable **Domain Transfer Lock**).  
  2. **Cloudflare** (DNS, Pages, Workers).  
  3. **GitHub** (owns both public `azadi-vpn-client` and private `azadi-vpn-ops`).  
  4. **Google Play Console** (enable **Play App Signing**).  
* **Offline Backups:** Keep encrypted backups of `ed25519_private.key`, `upload-keystore.jks`, and 2FA recovery codes on an offline USB drive stored securely.  
* **Key Rotation (Dual Public Key Plan):** If you ever suspect `ed25519_private.key` is compromised, switch to signing with your backup keypair (already embedded as Public Key \#2 in clients), ship an app update introducing a new Public Key \#3, and retire the compromised key.

