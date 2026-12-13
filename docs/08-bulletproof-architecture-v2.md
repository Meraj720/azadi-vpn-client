# 08 — Bulletproof Anti-Censorship & Control-Plane Architecture (v2.0)

**Status:** Approved Architecture Baseline (Docs-First)  
**Target Phase:** **Phase M6.5 (Pre-Release Bulletproof Hardening)** — executed immediately before **Phase M7 (Packaging, Installers & Store/Direct Release)**  
**Supersedes / Extends:** Updates legacy static-JSON remote config and WARP specs in `04-tech-stack-architecture.md`, `05-security-privacy-threat-model.md`, `06-implementation-roadmap.md`, and `07-admin-operations-guide.md`.  
**Platforms:** Android (`me.azadivpn.app` — Google Play & Direct APK), Windows (Desktop + Tray)  
**License Model:** Public Open-Source Client (`AGPL-3.0`) + Private Control Plane & Infrastructure  
**Document Date:** 2026-12-11  

## 1. Threat Model & Design Principles

Azadi VPN operates in one of the most adversarial network environments globally (Iran DPI & multi-layer censorship). Because the client repository is public (`AGPL-3.0`), security must **never** rely on hiding client source code or hardcoding static secrets.

| Threat Vector | Real-World Failure Mode | Azadi VPN v2.0 Defense |
| :--- | :--- | :--- |
| **Stateful DPI (QUIC v1 Drop & SNI Throttling)** | Standard WARP/WireGuard and default MASQUE SNIs hang or drop on Iranian ISPs. | `Aether v2.4.0+` with QUIC v2 opener, decoupled `--masque-sni`, automatic `--h2` TCP 443 fallback, and `--fragment` on tunnel + enrollment. |
| **Active Probing** | Censor probes VPS ports to detect proxy handshakes and blacklists the IP. | `VLESS + XTLS-Vision + Reality` with `uTLS` fingerprint and genuine TLS 1.3 fallback to clean target domains. |
| **Direct VPS IP Blacklisting** | Censor blocks raw server IPs during crackdowns. | Dual-transport `Global` fallback via `VLESS + XHTTP/WebSocket + TLS` behind Cloudflare CDN with **ECH + TLS Fragmentation**. |
| **Config Harvesting & Leeching** | Scrapers extract plaintext GitHub JSON and share credentials on Telegram/`v2rayNG`, exhausting server bandwidth. | Cloudflare Worker Broker with **Subset Partitioning**, **48h Rotating UUIDs** (12h overlap), and **server-side `7–10 Mbps` Free cap**. |
| **Domain Blocking & MITM Tampering** | `azadivpn.me` gets DNS-poisoned or SNI-blocked; attacker injects malicious config. | Multi-channel discovery (Primary API -> Mirror Worker -> **DoH TXT** -> Local cache) verified by offline **`Ed25519`** signature. |

### Non-Negotiable Product Constraints
- **Zero-Logs & Zero-PII:** No third-party analytics SDKs, no client IP logging on VPS or Worker, no persistent user identifiers.
- **No `--gool` (WARP-on-WARP):** Explicitly excluded to avoid double-encapsulation overhead, latency spikes, and instability.
- **No Third-Party Account Dependency:** Users connect immediately without external accounts (e.g., no Mozilla/Firefox account model).
- **Ad-Free Launch (`v1.0.0`):** `Contains ads = No` on Google Play until 5,000–10,000 active installs.
- **Docs-First Rule:** All implementation PRs in Antigravity IDE must conform strictly to the schemas and contracts in this specification.

## 2. Service Tier Policy & Routing Contract

| Mode / Feature | Free Plan (`v1.0.0`) | Pro Plan (Phase 2) | Bandwidth Cost & Enforcement |
| :--- | :--- | :--- | :--- |
| **Smart Connect** | Enabled (Default) | Enabled (Default) | Per-ISP adaptive selector with remote priority override. |
| **WARP (`Cloudflare WARP`)** | Enabled — Unlimited, **No Speed Cap** | Enabled — Unlimited, **No Speed Cap** | `$0` egress cost via `Aether v2.4.0+` direct Cloudflare edge. |
| **Global (Anti-Sanctions)** | Enabled — Unlimited, **`7–10 Mbps` Cap**, Auto Load-Balanced | Enabled — Unlimited, **Uncapped** | Server-side rate limit + weighted-random assignment for Free. |
| **Manual Country Selection** | Locked (visible in Country Accordion with Pro badge) | Unlocked (Full Country Accordion) | Dedicated clean EU/global nodes with anonymous crypto billing. |

## 3. Pillar 1 — `WARP` Engine (`Aether v2.4.0+`)

The `WARP` mode replaces legacy/unstable WARP wrappers with **CluvexStudio Aether `v2.4.0+`** compiled as a native library/binary (`libaether.so` with **16 KB ELF page alignment** for Android 15+ Google Play compliance, and native Windows binary).

### Mandatory Anti-DPI Configuration
1. **QUIC v2 Opener Packet:** Sent ahead of the HTTP/3 MASQUE handshake to bypass stateful DPI filters that drop QUIC v1 Initial packets.
2. **Decoupled TLS SNI (`--masque-sni`):** Defaults to `www.cloudflare.com` (remotely overridable via Control Plane) instead of throttled `consumer-masque.cloudflareclient.com`.
3. **Automatic TCP 443 HTTP/2 Fallback (`--h2`):** Automatically engages when UDP 443 is blocked or experiences severe packet loss.
4. **Dual-Stage TLS Fragmentation (`--fragment`):** Splits TLS `ClientHello` packets on both the MASQUE TCP stream and the initial WARP device enrollment API (`api.devices.cloudflare.com`).
5. **Obfuscation & Data-Plane Endpoint Sweep (`--noize`):** Performs an endpoint sweep with real end-to-end data-plane validation (never trusting ICMP/TCP ping alone).
6. **Fast Reconnect Cache (`--quick-reconnect`):** Persists the last working gateway in app-private storage (`aether-*-lastconn.toml`).
   - **Cold Connect (First Run / New ISP):** ~15–20 seconds (endpoint sweep + enrollment).
   - **Warm Reconnect (Subsequent Connects):** ~2–4 seconds via cached gateway.
   - **Cache Invalidation Trigger:** Network interface/carrier change or `2` consecutive handshake failures within `5s`.

### Remote-Tunable `warp_profile` Contract
All Aether parameters are injected dynamically from the signed Control Plane response so DPI shifts can be mitigated in minutes via `admin-tool` without releasing a new client binary:

```json
{
  "warp_profile": {
    "engine": "aether",
    "min_version": "2.4.0",
    "masque_sni": "www.cloudflare.com",
    "enable_quic_v2_opener": true,
    "enable_h2_fallback": true,
    "enable_noize": true,
    "fragment": {
      "enabled": true,
      "length": "10-30",
      "interval_ms": "10-20"
    },
    "mtu": 1280,
    "quick_reconnect": true,
    "gool": false
  }
}
```

## 4. Pillar 2 — `Global` Dual-Transport, Load Balancing & Server-Side Speed Cap

`Global` provides clean foreign IPs for anti-sanctions access (AI tools, developer platforms, streaming, banking/international sites) while remaining resilient against extreme censorship.

### Dual-Transport Architecture (`sing-box` Core)
- **Primary Transport (High Speed / Low Latency):** `VLESS + XTLS-Vision + Reality`
  - Randomized `uTLS` browser fingerprints (`chrome`, `firefox`, `safari`).
  - Diverse, rotated clean SNI targets per node (never sharing one SNI across the entire fleet).
  - Real TLS 1.3 handshake fallback so active probes see a legitimate web server.
- **Secondary Fallback Transport (Extreme Censorship / IP Block):** `VLESS + XHTTP/WebSocket + TLS` behind **Cloudflare CDN**
  - Enabled with **ECH (Encrypted Client Hello)** and **TLS ClientHello Fragmentation**.
  - Routes through Cloudflare Anycast IPs; remains reachable even when a VPS's direct IPv4 address is blocked in Iran.

### Weighted-Random Load Balancing (Free Tier)
Free users do not pick individual countries or servers. Instead:
1. The Control Plane Broker assigns each node a capacity `weight` (`0–100`). Setting `weight: 0` drains a node cleanly for maintenance without severing active sessions.
2. The client receives a small subset (2–3 healthy `Global` nodes + 1 `CDN` fallback).
3. On connect, the client runs a fast parallel TLS/TCP probe (`<= 1.5s`) across the subset, discards unreachable nodes, and selects a node using **weighted random selection** biased by `weight` and latency ceiling.

### Server-Side Speed Cap (`7–10 Mbps` for Free Tier)
Speed limits **must be enforced strictly on the VPS** (never client-side only) so modified open-source builds cannot bypass them:
- **Inbound Separation:** Free and Pro users terminate on separate `sing-box` inbounds/ports (or distinct user tags/marks) so Free shaping never affects Pro throughput.
- **Recommended Enforcement (Linux `tc` + `fq_codel` / `htb` or `nftables` per-flow/per-inbound shaping):**
  - Target sustained ceiling: **`8 Mbps`** (burst allowance up to **`10 Mbps`** for snappy web page loads, settling cleanly at **`7–8 Mbps`** for sustained video/downloads).
  - Apply `fq_codel` or `cake` qdisc beneath the rate limiter to prevent bufferbloat and keep latency low during browsing and calls.
  - Keep Free inbound connection count per UUID bounded reasonably (e.g., sensible `conntrack`/socket limits) to protect VPS RAM/CPU during spikes.

## 5. Pillar 3 — Bulletproof Control Plane (Anti-Enumeration & Anti-Leeching)

Static plaintext JSON files hosted on GitHub allow anyone to scrape the entire server fleet in seconds. Azadi VPN v2.0 migrates configuration delivery to a hardened **Cloudflare Worker Broker**.

### Architecture Overview
1. **Admin Pipeline (`admin-tool` -> Cloudflare KV/R2):**
   - Operator manages nodes, weights, `warp_profile`, and `smart_connect_priority` locally in `admin-tool`.
   - `admin-tool` generates the fleet manifest, signs partition payloads with the offline **`Ed25519` Private Key**, and pushes them to Cloudflare KV.
2. **Cloudflare Worker Broker (`https://api.azadivpn.me/v2/config`):**
   - Stateless, zero-log Worker (explicitly disables IP logging).
   - **Subset Partitioning:** Maps each request into a deterministic bucket (using an ephemeral, non-PII client-generated `cohort_id` rotated weekly) and returns only **2–3 `Global` nodes + 1 `CDN` fallback + `warp_profile`**. No single client can enumerate the full server fleet.
   - **Rate Limiting:** Cloudflare edge rate limit per `/24` or ASN anomaly threshold to blunt automated scraping without blocking shared Iranian CGNAT users (never aggressive per-IP bans that hurt mobile CGNAT).

### Rotating UUIDs (Anti-Leeching Without Session Drops)
To neutralize credential leaks to `v2rayNG` or Telegram channels:
- Free-tier UUIDs rotate automatically every **48 hours** (`epoch_duration = 48h`).
- Every VPS runs a **12-hour overlap window**: both `current_uuid` and `previous_uuid` remain valid in `sing-box` during the transition so active users are never disconnected mid-session.
- After the 12-hour grace window, `previous_uuid` is purged from `sing-box` via seamless reload; any leaked config shared externally permanently dies.

### Multi-Channel Alternative Routing (Domain-Block Survival)
If `azadivpn.me` is blocked in Iran, the client executes this deterministic discovery chain (max `4s` per channel):

| Priority | Channel | Purpose | Verification |
| :--- | :--- | :--- | :--- |
| **1** | Primary Broker (`https://api.azadivpn.me/v2/config`) | Normal low-latency fetch | `Ed25519` signature + `revision` check |
| **2** | Mirror Worker (`https://<mirror-alias>.workers.dev/v2/config`) | Survives primary domain block | `Ed25519` signature + `revision` check |
| **3** | **DNS-over-HTTPS (DoH) TXT Discovery** (`1.1.1.1`, `dns.google`, `9.9.9.9`) | Dynamically discovers a brand-new active mirror URL from signed DNS TXT record | Signed TXT payload verified by pinned `Ed25519` public key |
| **4** | Verified Local Signed Cache | Offline / total control-plane blackout survival | Previously verified local file |

### Signed Response Envelope Schema (`v2`)
The client embeds **only** the `Ed25519` public key. Any response with an invalid signature, expired `expires_at` (beyond grace policy), or `revision < local_revision` (anti-rollback) is rejected immediately.

```json
{
  "schema_version": 2,
  "revision": 2026121101,
  "issued_at": "2026-12-11T12:00:00Z",
  "expires_at": "2026-12-13T12:00:00Z",
  "smart_connect_priority": ["warp", "global_reality", "global_cdn"],
  "warp_profile": {
    "engine": "aether",
    "min_version": "2.4.0",
    "masque_sni": "www.cloudflare.com",
    "enable_quic_v2_opener": true,
    "enable_h2_fallback": true,
    "enable_noize": true,
    "fragment": { "enabled": true, "length": "10-30", "interval_ms": "10-20" },
    "mtu": 1280,
    "quick_reconnect": true,
    "gool": false
  },
  "global_subset": [
    {
      "id": "eu-node-a",
      "tier": "free",
      "transport": "vless_reality",
      "weight": 60,
      "host": "203.0.113.10",
      "port": 443,
      "uuid": "<48h-rotating-uuid>",
      "flow": "xtls-rprx-vision",
      "sni": "example-clean-target.com",
      "public_key": "<reality-public-key>",
      "short_id": "<short-id>",
      "utls": "chrome"
    },
    {
      "id": "cdn-fallback-a",
      "tier": "free",
      "transport": "vless_xhttp_cdn",
      "weight": 20,
      "host": "cdn-edge.example.net",
      "port": 443,
      "uuid": "<48h-rotating-uuid>",
      "path": "/v2-stream",
      "ech": true,
      "fragment": { "enabled": true, "length": "15-40", "interval_ms": "10-25" }
    }
  ],
  "signature": "<base64-ed25519-signature-over-canonical-json>"
}
```

## 6. Pillar 4 — Adaptive `Smart Connect` & `Servers` UX

### `Smart Connect` State Machine
1. **Local Network Keying (Zero-PII):** Computes a local-only SHA-256 key from `(interface_type + local_network_identifier)` (never sent over the network) to remember the last working transport on that specific Wi-Fi or mobile carrier.
2. **Fast-Cutoff Cascade:**
   - Step A: Attempt the locally cached winner for this network.
   - Step B: Enforce a strict **`4.5s`** handshake + data-plane verification cutoff (except on cold-start `WARP` initial sweep, which gets up to `20s` with live progress UI).
   - Step C: On failure, cascade automatically down `smart_connect_priority` (remotely controllable via `admin-tool` to shift traffic between `WARP` and `Global` dynamically).
3. **Smart Route Preservation:** Direct `.ir` domain/IP bypass rules remain active across both `WARP` and `Global` modes so Iranian banking and domestic services work seamlessly.

### `Servers` Screen Information Architecture
- **Pinned Free & Core Cards (Top):**
  1. **Smart Connect** (Default badge: *"Fastest automatic path"*).
  2. **WARP** (Custom sleek WARP emblem; subtitle: *"Unlimited • No Speed Limit"*; live status pill during first scan: *"WARP is finding the best path..."*).
  3. **Global** (Globe emblem; subtitle: *"Anti-Sanctions • Auto-Balanced"*).
- **Pro Countries Accordion (Below):**
  - Grouped by country with clean flags and a subtle Pro lock badge for Free users (never cluttered, zero dark patterns).

## 7. Zero-PII Diagnostics & Server Observability (Pre-M7 Requirement)

| Layer | Mechanism | Privacy Guarantee |
| :--- | :--- | :--- |
| **App Crash & ANR** | Google Play Console (Android Vitals) + Microsoft Partner Center | Zero third-party analytics/crash SDKs in client binaries. |
| **In-App Diagnostic Report** | User-initiated export/send (pre-scrubbed bundle: app version, OS, network type, transport attempted, error code, Aether/sing-box exit status) -> `support@azadivpn.me` | Strictly strips IP addresses, UUIDs, Reality keys, SSIDs, and browsing domains before display/send. |
| **VPS Health Metrics** | RAM-only counters (`/dev/shm` or private-tunnel Prometheus exporter) tracking CPU, RAM, active socket count, and aggregate egress Mbps | `0` disk access logs, `0` client IP storage, `0` connection history written to disk. |

## 8. Phased Implementation Roadmap (M6.5 -> M7)

All bulletproof upgrades execute as **Phase M6.5** immediately prior to **Phase M7 (Packaging, Installers & Release)** so `v1.0.0` ships already hardened.

### Phase M6.5 — Bulletproof Anti-Censorship & Control-Plane Upgrade
1. **M6.5-A — Control Plane & Cryptographic Verification:**
   - Sync cross-references in `04`–`07` docs to point to `08-bulletproof-architecture-v2.md`.
   - Deploy Cloudflare Worker Broker + KV schema + `Ed25519` offline signing in `admin-tool`.
   - Implement client v2 config fetcher with 4-channel fallback (Primary -> Mirror -> DoH TXT -> Local Cache) and signature/anti-rollback verifier.
2. **M6.5-B — `Aether v2.4.0+` Upgrade (`WARP` Mode):**
   - Integrate `Aether v2.4.0+` (`16 KB` ELF aligned `.so` on Android + Windows binary).
   - Wire `warp_profile` remote flags, `--quick-reconnect` cache, and live status pill during initial scan.
3. **M6.5-C — `Global` Dual-Transport, Load Balancing & Server Hardening:**
   - Update Production Server Hardening Template with `VLESS + Reality` + `CDN/ECH` fallback, 48h UUID rotation (12h overlap), `tc` `7–10 Mbps` Free shaping, and RAM-only health metrics.
   - Implement client weighted-random node selector with parallel fast probe.
4. **M6.5-D — `Smart Connect` Engine & `Servers` UI Polish:**
   - Implement per-network local memory, `4.5s` cutoff cascade, remote `smart_connect_priority`, and updated `Servers` screen cards.
5. **M6.5-E — Zero-PII Diagnostics & Live Iran ISP QA Matrix:**
   - Verify in-app Diagnostic Report scrubber & destination.
   - Run live QA across Irancell, MCI (Hamrah-e Aval), Rightel, and fixed broadband (cold WARP, warm ~3s WARP, Global Reality, Global CDN fallback, `.ir` Smart Route, `7–10 Mbps` cap verification, `WakeLock=0`, `~6 MB` Windows Tray RAM).

### Phase M7 — Packaging, Installers, Signing & Public Release (`v1.0.0`)
Executed strictly after **M6.5-E** passes all gates:
- Windows release build, installer packaging, and SHA-256 release checksums.
- Android release builds: Google Play AAB (`play` flavor, `REQUEST_INSTALL_PACKAGES=0`, `Contains ads = No`, `16 KB` ELF aligned) and Direct APK (`direct` flavor).
- GitHub Release (`v1.0.0`) publishing, `verify-release.sh` checksum verification, and updating `azadivpn.me/download` live release links.
