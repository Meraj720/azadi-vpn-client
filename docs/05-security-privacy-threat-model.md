# **05 — Security, Privacy & Threat Model — Azadi VPN**

* **Document Path:** `docs/05-security-privacy-threat-model.md`  
* **Stage:** Stage 5 — Security, Privacy, Signing & Licensing  
* **Status:** Approved (Locked — Stage 5 Complete; **v2.0 Anti-Censorship & Control-Plane Hardening in `docs/08-bulletproof-architecture-v2.md`**)  
* **Applies To:** Windows Client, Android Client (`play` & `direct` flavors), Cloudflare Pages / Worker Broker Control Plane & Local Admin Tool (`azadivpn.me`)

> [!NOTE]
> **v2.0 Pre-Release Reference (`Phase M6.5`):** [`docs/08-bulletproof-architecture-v2.md`](08-bulletproof-architecture-v2.md) is the official v2.0 reference for the hardened **Control Plane** (Zero-Log Cloudflare Worker Broker `/v2/config`, Subset Partitioning, 48h rotating UUIDs with 12h overlap, 4-channel fallback with `Ed25519`-signed DoH TXT discovery, and anti-rollback `revision` checks), the **`WARP` engine (`Aether v2.4.0+`)**, the **`Global` dual-transport architecture**, and the **`M6.5` (`M6.5-A`–`M6.5-E`)** phase order prior to **`M7`**.

---

# **1\. Strict No-Logs & Privacy Architecture**

Azadi VPN is engineered as a **zero-traffic-logging** client. AI Agents MUST enforce these hard privacy boundaries:

| Data Category | Policy | Storage / Transmission |
| :---- | :---- | :---- |
| **Browsing History, Destination IPs, DNS Queries** | **NEVER collected** | Never logged to disk, never sent over network |
| **Real User IP Address** | **NEVER collected** | Never included in remote config requests or local logs |
| **Third-Party Analytics / Ad Trackers** | **PROHIBITED** | Zero Firebase Analytics, AppsFlyer, Facebook SDK, or device-fingerprinting SDKs |
| **User Preferences (Theme, Locale, Smart Route, Dismissed Announcement IDs)** | **Local-only** | Stored locally via `shared_preferences` on device only |
| **Opt-In Diagnostic Logs (Troubleshooting)** **Anonymous Operational Metrics & Scrubbed Crash Reports** **Zero-IP, Zero-PII, Transparent Settings Toggle (`Anonymous Diagnostics`)** Sent to `azadivpn.me/api/v1/metrics` (Cloudflare Worker strips client IP before storage); contains ONLY platform, app version, engine success/failure code, ad impression/click counts, and scrubbed crash stack traces (all IPs, domains, and Windows local usernames stripped before leaving device). ZERO Google Analytics, Firebase, or third-party ad/tracker SDKs.  | **Ephemeral & Local-only** | In-memory ring buffer scrubbed of IPs/domains; exported only when user explicitly clicks Share/Copy |

---

# **2\. Network & Leak Prevention Requirements**

## **1\. DNS Leak Prevention**

* All non-bypassed DNS queries MUST route exclusively through the encrypted `sing-box` tunnel (using encrypted DNS / DoH/DoT inside the tunnel).  
* When **Smart Route** is enabled, only explicitly matched local rules (`geoip-ir` / `geosite-ir` / private LAN CIDR ranges) resolve via direct/local DNS; all international domains resolve strictly inside the tunnel.

## **2\. IPv6 Leak Prevention**

* If the active Stage 1 public transport (e.g., WARP/MASQUE) does not provide full IPv6 tunnel routing on a given network, `sing-box` MUST explicitly route/drop unencrypted IPv6 traffic (or reject IPv6 leaks) rather than letting IPv6 bypass the IPv4 tunnel silently.

## **3\. Deterministic Route & TUN Teardown**

* **Android:** `AzadiVpnService` MUST cleanly close the `ParcelFileDescriptor` (`tunFd`), stop `libbox`, and release the foreground service on user disconnect, `onRevoke()`, or service termination.  
* **Windows:** `AzadiVpnService.exe` MUST trap process exit, UI disconnect, and system sleep/shutdown signals to cleanly tear down the Wintun adapter and restore original system routes/DNS—preventing "no internet after crash" states.

## **4\. Network Switch Resilience (Wi-Fi \<-\> Mobile Data)**

* Automatically detect OS connectivity changes and cleanly rebind sockets (`CONNECTED` \-\> `RECONNECTING` \-\> `CONNECTED`) without leaking plaintext packets during transition.

---

# **3\. Threat Model & Mitigations**

| Threat / Attack Vector | Risk Level | Mandatory Mitigation |
| :---- | :---- | :---- |
| **MITM Tampering on `remote-config.json`** (e.g., ISP injecting fake forced-update URL or malicious ad link) | **Critical** |  Sign `remote-config.json` offline using the Local Admin Tool with an **Ed25519 private key**; embed **Dual Public Key Rotation** (primary \+ backup public key) inside the app binary so rotating keys never breaks older clients. Reject any config with a missing or invalid signature and fall back to last verified cache. Cryptographic on-device signature verification also ensures safe distribution via Iran-Access Mirrors (even domestic infrastructure mirrors cannot alter a single byte).  |
| **Malicious / Tampered Windows Update Installer** | **Critical** | Verify installer **SHA-256 checksum** (from the Ed25519-signed `remote-config.json`) AND Windows Authenticode signature before executing any update. |
| **Unsafe Ad / Announcement URLs or Script Injection** | **High** | Enforce strict `https://` allowlist on all `cta_url`, `click_url`, `image_url`, and `video_url` fields. Render sponsor images/videos with native Flutter widgets only—NEVER load untrusted HTML/JavaScript inside a privileged WebView. |
| **Windows Local Privilege Escalation via VPN Service** | **High** | Restrict the Named Pipe / IPC channel between `AzadiVpnService.exe` (SYSTEM) and the Flutter UI using strict Windows ACLs and validate all incoming `sing-box` config parameters so the service cannot execute arbitrary OS commands or write arbitrary files. |
| **Accidental Exposure of Signing Keys / Secrets** | **Critical** | Never store `.jks`, `.keystore`, `.pfx`, Ed25519 private keys, or `key.properties` inside the Git repository or Google Drive project folder. |
| **Google Play Rejection (`VpnService` / Self-Update Violation)** **Compromise of Cloudflare, GitHub, Domain Registrar (Porkbun), or Google Play Account**   **Critical**   Because `remote-config.json` is signed **offline** with an Ed25519 private key that never leaves the founder's machine (plus encrypted offline USB backup), even a compromised Cloudflare/GitHub account cannot forge valid updates or announcements. Mandatory **App-based 2FA / Passkeys (never SMS)** and **Registrar Domain Lock** on Porkbun, Cloudflare, GitHub, and Google Play Console. **Exposure of Global VLESS Reality / Emergency Rescue Nodes or Build Secrets** **High** Never hardcode Global (`VLESS + Reality`) / Emergency `sing-box` node credentials or private keys in source code or public Git history. Inject test overrides only via git-ignored local files (`global_node_override.json`); distribute production `global_nodes` and rescue configs dynamically via the Ed25519-signed `remote-config.json`.  | **High** | Strictly isolate `play` build flavor: zero `REQUEST_INSTALL_PACKAGES`, zero external APK downloader, mandatory in-app VPN consent screen prior to `VpnService.prepare()`. |

---

# **4\. Build Signing, Keystore & Secrets Hygiene**

## **Android (Google Play)**

* Generate a dedicated release Upload Keystore (`upload-keystore.jks`) locally on a secure machine with offline encrypted backup, and enable **Play App Signing** in Google Play Console.  
* Read keystore paths/passwords exclusively from git-ignored `android/key.properties` or CI secrets.

## **Windows**

* Package installers (MSIX or Inno Setup `.exe`) and `AzadiVpnService.exe` with Authenticode code signing before public distribution to minimize Windows SmartScreen warnings.

## **Mandatory `.gitignore` Entries (AI Agent Must Verify on Day 1\)**

* `*.jks`, `*.keystore`, `*.p12`, `*.pfx`, `*.pem`, `*.key`  
* `android/key.properties`, `.env`, `.env.*`  
* `assets/fonts/iranyekan/*.ttf` *(see Section 5 below)*

---

# **5\. Open-Source Licensing (AGPL-3.0) & Commercial Asset Boundary**

* **Client License (AGPL-3.0):** Because the client integrates **`Aether`** (**AGPL-3.0**) alongside **`sing-box`** (**GPL-3.0** with extra terms), **`Wintun`** (**GPL-2.0**), and **`hev-socks5-tunnel`** (**MIT**), the public Azadi VPN client repository MUST be licensed under **AGPL-3.0** with a complete `LICENSE` file and `THIRD_PARTY_NOTICES.md` crediting every upstream core while retaining independent `Azadi VPN` branding.  
* **Private Admin Panel & Future Stage 2 Backend:** The `admin-tool/` and `cloudflare-worker/` (and future Stage 2 commercial billing/server backend) live in a separate **private** repository and do not ship inside the client binary.  
* **Commercial Font Guardrail (IRANYekan):**  
  * `Inter` (**SIL OFL 1.1**) may be freely committed to the public repository.  
  * `IRANYekan` is a commercial Persian typeface (FontIran). AI Agents MUST keep `assets/fonts/iranyekan/*.ttf` in `.gitignore` so commercial font binaries are never exposed in public Git history; bundle them locally / via private CI secrets for official signed releases (per license terms), with an open-source fallback (`Vazirmatn` or system sans-serif) for public source builds.

## **5.1 Two-Repository GitHub Strategy (Public vs. Private vs. Offline)**

To satisfy `AGPL-3.0` transparency while protecting operational security, commercial assets, and private keys, split Git hosting strictly into **two separate repositories** plus **offline-only secrets**:

| Storage Tier | Repository / Location | Exact Contents Allowed |
| :---- | :---- | :---- |
| **Public GitHub Repo** | `azadi-vpn-client` (`AGPL-3.0`) | Flutter client source (`app/`), `README.md`, `AGENTS.md`, `CHANGELOG.md`, `LICENSE`, `THIRD_PARTY_NOTICES.md`, free assets (`icons/`, `tray/`, `wordmarks/`, `lockups/`, `Inter` font, audio files, public build docs) |
| **Private GitHub Repo** | `azadi-vpn-ops` (Private) | Local Graphical Admin Tool (`admin-tool/`), Zero-IP Telemetry Worker (`cloudflare-worker/`), `azadivpn.me` website & Cloudflare Pages source, private strategy docs, and private release-build copy of commercial `IRANYekan` `.ttf` fonts (if licensed for private CI) |
| **Strictly Offline / CI Secrets** | **NEVER in any Git repo or Google Drive** | `ed25519_private.key`, Android `upload-keystore.jks` & `key.properties`, Windows `.pfx` code-signing cert, 2FA recovery codes, and sensitive Iran-Access Emergency Rescue node credentials (store offline on encrypted USB \+ GitHub Encrypted Secrets only where required for automated signing) |

