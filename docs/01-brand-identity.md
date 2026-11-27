# **01 — Brand Identity Specification (Azadi VPN)**

* **Document Path:** `docs/01-brand-identity.md`  
* **Stage:** Stage 1 — Brand Identity  
* **Status:** Approved (Locked — Stage 1 Complete)  
* **Applies To:** Windows Client, Android Client, Official Website (`azadivpn.me`), Store Listings, Open-Source Repositories

# **1\. Immutable Brand & Technical Identifiers**

AI Agents MUST treat the following identifiers as permanent, locked constants across all platforms, build configurations, installers, and documentation. Never alter me.azadivpn.app once builds begin, as changing an Application ID breaks OS upgrade paths and app-store identity.

| Identifier | Finalized Value | Usage Scope |
| :---- | :---- | :---- |
| **Official Brand Name** | `Azadi VPN` | App title, website, legal/license headers, store listings, marketing |
| **App Launcher / Tray Label** | `Azadi VPN` | Windows Start Menu / system tray, Android app drawer |
| **Official Domain** | `azadivpn.me` | Website, remote config endpoints, official links, support & transparency pages |
| **Permanent Package Name / Application ID** | `me.azadivpn.app` | Android `applicationId`, Windows MSIX/AppUserModelID, OS service namespace |
| **Custom Deep-Link URI Scheme** | `azadivpn://` | OAuth/donation/config callbacks (if needed in Stage 1 or Stage 2\) |
| **Primary Tagline (English)** | `Azadi Means Digital Freedom` | Global onboarding, website hero, GitHub/store subtitle, About screen |
| **Primary Tagline (Persian)** | `دروازه‌ای به آزادی دیجیتال` | Persian onboarding, localized UI hero, Persian store & community materials |

# **2\. Brand Positioning & Core Pillars**

Azadi VPN is positioned as a **Tier-1, flagship digital freedom and privacy brand**—combining engineering rigor, quiet elegance, and effortless usability. It must never look or sound like a generic "free proxy" app.

* **Uncompromising Digital Freedom:** Built to provide resilient, open internet access even under restrictive network conditions.  
* **Flagship Prestige & Restraint:** Calm, confident, minimalist presentation—no loud gimmicks, no clutter, no intrusive pop-ups.  
* **Single Unified Experience:** One clean, intelligent connection flow for every user—explicitly prohibiting "Gaming Mode" or manual two-mode toggles.  
* **Transparent & Trustworthy:** Open-source Stage 1 client, strict no-logs architecture, and honest, non-intrusive sponsor disclosures.

# **3\. Approved Slogan & Copywriting Library**

Use the **Primary Taglines** (`Azadi Means Digital Freedom` / `دروازه‌ای به آزادی دیجیتال`) for core product touchpoints. The following 13 approved slogans (from the founder's master `Slogans.TXT` list) are authorized for marketing campaigns, store screenshots, landing page sections, and social announcements. AI Agents must select only from this approved list rather than inventing new taglines.

| \# | English Slogan | Persian Slogan | Recommended Context |
| :---- | :---- | ----- | :---- |
| 1 | Your Gateway to the Open Web | دروازه‌ای به اینترنت آزاد | Website hero / App Store short description |
| 2 | Where Freedom Rises | طلوعِ اینترنت آزاد | Launch announcement / campaign visual |
| 3 | The Web, As It Should Be | اینترنت، آن‌گونه که باید باشد | Product philosophy / About page |
| 4 | Built to Stand. Made to Free | پایدار مثل سنگ، آزاد مثل نور | Reliability & anti-censorship messaging |
| 5 | Solid Security. Pure Freedom | نماد آزادی، مسیرِ امنِ اتصال | Security & encryption feature card |
| 6 | Freedom, Encrypted | آزادی، رمزنگاری‌شده | Minimalist badge / footer / splash micro-copy |
| 7 | Gateway to Digital Freedom | دروازه آزادی دیجیتال | Compact header / social bio |
| 8 | Your Gateway to Digital Freedom | طلوعِ آزادی دیجیتال | Onboarding / welcome banner |
| 9 | The Dawn of Digital Freedom | دروازه‌ای به آزادی دیجیتال | Primary Persian tagline source / brand campaign |
| 10 | Built for Digital Freedom | ساخته‌شده برای آزادی دیجیتال | Open-source repository / developer docs |
| 11 | Defending Digital Freedom | نگهبانِ آزادی دیجیتال | Privacy & no-logs transparency section |
| 12 | Digital Freedom Without Borders | آزادی دیجیتال، بدون مرز | Cross-platform / global reach section |
| 13 | Azadi Means Digital Freedom | معنای واقعیِ آزادی دیجیتال | Primary English tagline / flagship brand statement |

# **4\. Voice, Tone & Localization Rules (EN & FA)**

## **4.1 English Voice**

* **Attributes:** Calm, clear, dignified, technically credible, concise.  
* **UI Micro-Copy:** Use plain, direct labels (`Connect`, `Connected`, `Disconnect`, `Reconnecting...`, `Protected`). Avoid hype or exaggerated promises.

## **4.2 Persian Voice**

* **Attributes:** Modern, natural, respectful, crisp Persian with full RTL layout support.  
* **Typography & Orthography:** Always use proper Persian half-space (`نیم‌فاصله`, e.g., `دروازه‌ای`, `ساخته‌شده`, `رمزنگاری‌شده`, `آن‌گونه`) and avoid stiff word-for-word translations from English.

## **4.3 Copywriting Do's and Don'ts for AI Agents**

| Area | DO (Approved) | DON'T (Forbidden) |
| :---- | :---- | :---- |
| **Connection States** | `Disconnected`, `Connecting...`, `Connected`, `Reconnecting...` | `Turbo Boost On!`, `Super Fast Mode`, `Hacked Bypass` |
| **Mode Naming** | Single unified connection (no mode picker on main screen) | `Gaming Mode`, `Streaming Mode`, `Pro Mode Toggle` |
| **Error Messages** | Calm, actionable plain language explaining what happened and how to retry | Raw stack traces shown to end users, or silent failures |
| **Sponsor Banners (Stage 1\)** | Subtle, clearly labeled (`Sponsor` / `حامی پروژه`), respectful of user focus | Deceptive "Download/Connect" fake buttons, flashing ads, pop-up interstitials |
| **Privacy Claims** | Accurate, verifiable statements (`No traffic logs`, `Open-source client`) | Exaggerated absolutes (`100% Untraceable`, `Unbreakable Forever`) |

# **5\. Implementation Requirements for AI Coding Agents**

1. **Single Source of Brand Constants:** Define `APP_NAME`, `APP_DOMAIN`, `APPLICATION_ID`, and `URI_SCHEME` in one central constants module referenced by both Windows and Android build files—never hardcode brand strings across UI views.  
2. **Localization-First Architecture:** All user-facing copy (including primary taglines and UI labels) must be stored in structured localization files (`en`, `fa`) from Day 1, with automatic RTL/LTR direction switching when Persian is active.  
3. **Identifier Verification:** Before the first release build, verify that Android `applicationId` equals `me.azadivpn.app` and Windows installer/service metadata matches `Azadi VPN` and `azadivpn.me`.

