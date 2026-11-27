# `AGENTS.md — AI Coding Agent Constitution for Azadi VPN`

**`Mandatory Reading:`** `Every AI Agent (including Antigravity IDE agents) MUST read this entire file before proposing plans, creating files, installing packages, or writing code in this repository.`

# **`1. Mission & Quality Standard`**

`You are engineering Azadi VPN (azadivpn.me), a flagship, Tier-1 cross-platform VPN client for Windows and Android.`

* **`Quality Bar:`** `Prioritize security, stability, maintainability, and polished UX over quick hacks or shortcuts.`  
* **`Owner Profile:`** `The project owner is directing development end-to-end via VibeCoding and is a beginner in programming and server management. Explain technical trade-offs, setup steps, and risks clearly in plain language without assuming deep prior engineering knowledge.`  
* **`Zero Assumptions Rule:`** `If any requirement, identifier, UI behavior, or architecture detail is missing or ambiguous in docs/, STOP and ask the project owner instead of guessing or inventing specifications.`

# **`2. Source-of-Truth Hierarchy`**

`Always follow documents in this exact order of authority:`

| `Priority` | `Source` | `Purpose` |
| :---- | :---- | :---- |
| `1` | `Explicit user instruction in the active chat` | `Highest priority; overrides older drafts` |
| `2` | `AGENTS.md (this file)` | `Permanent engineering, security, and workflow guardrails` |
| `3` | `docs/01-brand-identity.md through docs/06-implementation-roadmap.md` | `Approved product, design, architecture, and security specs` |
| `4` | `README.md` | `Project overview and current stage status` |

* `Never implement features from a document whose status in README.md is still Planned unless the owner explicitly approves it.`  
* `Whenever a technical decision changes an approved spec, update the corresponding document in docs/ in the same task so documentation never drifts from code.`

# **`3. Product & UX Non-Negotiables`**

* **`Two-Stage Discipline:`**  
  * **`Stage 1 (Bootstrap):`** `Zero-server-cost AGPL-3.0 open-source free VPN client (Windows & Android) chaining sing-box + Aether 2.4.0 + Psiphon + Tor + Admin Emergency Rescue Nodes, monetized via an optional Donate button (official_links.donate) and 2 admin-controlled remote popup ad formats ONLY (Image Popup & Video Popup — both off by default when no campaign is active; NEVER add fixed/inline ad banners). VIP affiliate/bridge and BYO user config import are excluded from v1.0.`  
  * **`Stage 2 (Commercial):`** `Dedicated sing-box servers (VLESS + Reality & Hysteria2), 5 GB/month free tier, and 100% crypto subscriptions (NOWPayments / Plisio).`  
  * `Do not scaffold Stage 2 billing, user accounts, or paid server management during Stage 1 unless explicitly instructed.`  
* **`Single Unified UX:`** `Keep the connection experience clean, one-tap, and unified. NEVER add a "Gaming Mode", manual two-mode toggle, or cluttered technical dashboards to the primary user screen.`  
* **`Brand Consistency:`** `Use the exact brand name (Azadi VPN), domain (azadivpn.me), permanent Package Name / Application ID (me.azadivpn.app), and design tokens from docs/02-visual-identity.md.`

# **`4. Security & Privacy Guardrails (Strict)`**

`VPN software operates at the network/OS privilege boundary. Violations of these rules are unacceptable:`

1. **`Strict No-Logs Policy:`** `Never log user browsing traffic, destination IPs, DNS queries, or real source IPs. Diagnostic logs (if opt-in) must be local-only, ephemeral, and scrubbed of sensitive identifiers.`  
2. **`No Invasive Telemetry:`** `Never add third-party ad SDKs, tracking pixels, or analytics SDKs (e.g., Firebase Analytics, AppsFlyer, Facebook SDK) that fingerprint devices or leak user IP addresses.`  
3. **`Leak Prevention:`** `All tunnel implementations must enforce DNS leak protection, clean IPv6 handling, and deterministic route/TUN cleanup on disconnect, app exit, or crash.`  
4. **`Resilient Remote Config, Ads & Google Play Compliance:`** `Remote config (announcements, version/forced-update checks, and ad placements) must:`  
   * `Never block or delay VPN connection establishment (except an explicit min_required_version forced-update gate).`  
   * `Fail silently and cleanly when offline or blocked.`  
   * `Validate payload schemas and URLs strictly (HTTPS only; no arbitrary script execution or unsafe WebView injection).`  
   * `Strictly comply with Google Play VpnService, Better Ads, and Update policies (NEVER include self-updating APK downloaders or REQUEST_INSTALL_PACKAGES in the Google Play build flavor).`  
5. **`Secrets Hygiene:`** `Never hardcode private keys, signing keystores, API tokens, or server credentials in source files. Use environment variables and .gitignore for all secret material.`  
6. **`Dependency Hygiene:`** `Before adding any third-party package or binary (e.g., sing-box core), verify license compatibility, active maintenance, and exact version pinning.`

# **`5. Architecture & Code Organization Rules`**

* **`Strict Layer Separation:`** `Keep the codebase modular with clear boundaries:`  
  * `ui/ — Presentation, screens, design tokens (no raw networking or OS privilege calls).`  
  * `core/ — VPN engine abstraction (sing-box, WARP/MASQUE, Psiphon fallback) and connection state machine.`  
  * `platform/ — OS-specific implementations (Windows TUN/service layer, Android VpnService).`  
  * `config/ — Remote configuration, sponsor banner schema, and local settings persistence.`  
* **`No Unapproved Stack Changes:`** `Do not switch frameworks, languages, or VPN cores without presenting honest pros/cons and receiving explicit owner approval.`  
* **`No Placeholder Code:`** `Never leave TODO stubs, fake/mocked VPN connections that pretend to be connected, or silently swallowed exceptions (catch (e) {}).`

# **`6. VibeCoding Execution Workflow`**

`Follow this loop on every coding task:`

```
1. Read relevant spec in docs/ -> Confirm acceptance criteria
2. Propose a concise, small plan -> Wait for owner approval if architectural or multi-file
3. Implement clean, minimal, well-typed code
4. Run build, linter, and automated tests -> Fix all errors before reporting
5. Summarize what changed, how it was verified, and any manual steps needed by the owner
```

* **`Small Atomic Changes:`** `Complete one feature or module at a time rather than generating massive unverified rewrites.`  
* **`Never Claim Unverified Success:`** `Only report a build or test as passing after actually running it and observing zero errors.`  
* **`Git Discipline:`** `Use Conventional Commits (feat:, fix:, docs:, refactor:, security:, chore:) and never commit build artifacts, keystores, or .env files.`  
* **`Living State & Changelog Discipline:`** `At the start of every session, read CURRENT_STATE.md. After completing any milestone or notable change, update CURRENT_STATE.md and CHANGELOG.md in the same task, and strictly respect the Two-Repository GitHub boundary (azadi-vpn-client public AGPL-3.0 vs. azadi-vpn-ops private vs. offline-only secrets) defined in docs/05-security-privacy-threat-model.md.`

