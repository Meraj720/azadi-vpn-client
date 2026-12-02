# **02 — Visual Identity Specification (Azadi VPN)**

* **Document Path:** `docs/02-visual-identity.md`  
* **Stage:** Stage 2 — Visual Identity  
* **Status:** Approved — 100% Complete & Locked (All Brand, Splash, Sound, Android & Windows UI Assets Finalized)  
* **Visual Reference Studio:** Visual Reference Studios: `assets/azadi-color-studio.html`, `assets/azadi-icon-kit.html`, `assets/azadi-connect-button-studio.html`, `assets/azadi-splash-studio.html`, `assets/azadi-sound-studio.html`  
* **Design Architecture:** Dark-First Architecture — Persian Marble (`Joshaghan Marble`) & Persian Turquoise (`فیروزه نیشابور`) on Midnight Lapis Navy

# **1\. Official Brand Assets Registry**

AI Agents MUST use these exact vector asset paths from `assets/` and NEVER redraw, approximate, recolor, or substitute the logo, wordmarks, or state icons programmatically.

## **1.1 App Icon & VPN Connection State Icons (`assets/icons/`)**

| VPN Connection State | Asset Path | Visual Semantics | Usage Context |
| :---- | :---- | :---- | :---- |
| **Primary App Icon / Connected** | `assets/icons/azadi-vpn-icon.svg` | Azadi Tower with illuminated Persian Turquoise tunnel (`#07444E` \-\> `#ECFEFF`) | App launcher icon (Windows/Android), Connected state, Tray/Notification active icon |
| **Idle / Disconnected** | `assets/icons/azadi-icon-state-idle.svg` | Azadi Tower with neutral muted slate-blue tunnel | Disconnected / standby state in UI & Windows system tray |
| **Connecting / Reconnecting** | `assets/icons/azadi-icon-state-connecting.svg` | Azadi Tower with warm amber/gold illuminated tunnel | Handshake / connecting / reconnecting state |
| **Error / Kill Switch** | `assets/icons/azadi-icon-state-error.svg` | Azadi Tower with crimson/red illuminated tunnel | Connection error, blocked network, or Kill Switch active state **Web Favicon (Small Scale)** `assets/icons/azadi-favicon.svg` Simplified high-legibility Azadi Tower icon optimized for 16px–32px browser tabs Official website (azadivpn.me), web dashboard, browser bookmarks  |

## **1.2 Official Wordmarks (`assets/wordmarks/`)**

| Variant | Asset Path | Usage Context |
| :---- | :---- | :---- |
| **Wordmark — Dark Theme** | `assets/wordmarks/azadi-wordmark-dark.svg` | Dark UI headers, dark splash screens, dark marketing banners (`AZADI` in Joshaghan Marble \+ `VPN` in `#2DD4BF`) |
| **Wordmark — Light Theme** | `assets/wordmarks/azadi-wordmark-light.svg` | Light UI headers, light website sections, light print/docs (`AZADI` in `#090E1C` \+ `VPN` in `#0D9488`/`#0F766E`) |

## **1.3 Official Lockups (`assets/lockups/`)**

| Variant | Asset Path | Usage Context |
| :---- | :---- | :---- |
| **Horizontal Lockup — Dark** | `assets/lockups/azadi-lockup-horizontal-dark.svg` | Desktop window header, website navbar, wide social banners |
| **Vertical Lockup — Dark** | `assets/lockups/azadi-lockup-vertical-dark.svg` | Splash screen, onboarding hero, About modal, app store feature cards **Light-Theme Lockup Composition** `assets/icons/azadi-vpn-icon.svg` \+ `assets/wordmarks/azadi-wordmark-light.svg` No standalone light lockup SVG is used; in Light UI contexts, compose `assets/icons/azadi-vpn-icon.svg` paired alongside `assets/wordmarks/azadi-wordmark-light.svg`.  |

## **1.4 System Tray & Status Bar Icons (`assets/tray/`)**

Windows system tray (and Android status/notification bar where applicable) MUST automatically select the **Dark Taskbar** or **Light Taskbar** tray icon set based on the OS taskbar theme, and switch dynamically across all 4 VPN states:

| VPN Connection State | Dark Taskbar Asset (assets/tray/) | Light Taskbar Asset (assets/tray/) | Visual Semantics |
| :---- | :---- | :---- | :---- |
| **Idle / Disconnected** | `assets/tray/tray-idle.svg` | `assets/tray/tray-light-idle.svg` | Neutral muted Azadi Tower silhouette |
| **Connecting / Reconnecting** | `assets/tray/tray-connecting.svg` | `assets/tray/tray-light-connecting.svg` | Azadi Tower with amber connecting badge |
| **Connected / Protected** | `assets/tray/tray-connected.svg` | `assets/tray/tray-light-connected.svg` | Azadi Tower with emerald checkmark & signal badge |
| **Error / Kill Switch** | `assets/tray/tray-error.svg` | `assets/tray/tray-light-error.svg` | Azadi Tower with crimson exclamation badge |

**Note for Windows Build:** Convert/bundle these SVGs into crisp multi-resolution .ico (16x16, 24x24, 32x32) or render via native DPI-aware tray icon loader so edges stay sharp at 100%, 125%, 150%, and 200% Windows scaling.

# **2\. Visual Balance Rule (60–30–10 Architecture)**

All Azadi VPN interfaces (Windows, Android, and Web) MUST enforce the **60–30–10** color distribution:

* **60% Dominant Canvas (Secondary Navy):** Primary app background, cards, and breathing room (`#090E1C` / `#111C35` in Dark-First UI; `#FCF9F4` in Light Marble UI).  
* **30% Structure & Readability (Joshaghan Marble & Neutrals):** Headings, monument body, `AZADI` wordmark, server list typography (`#FCF9F4` / `#94A3B8` on dark; `#090E1C` / `#475569` on light).  
* **10% Action & Focus (Primary Persian Turquoise):** Reserved strictly for the primary Connect CTA, active state accents, links, and the `VPN` accent to guide user focus immediately (`#14B8A6` / `#2DD4BF` on dark; `#0F766E` / `#0D9488` on light).

# **3\. Official Brand Color System (Design Tokens)**

All tokens below are locked and extracted directly from `assets/azadi-color-studio.html`.

## **3.1 Primary — Persian Turquoise (`--azadi-primary-*`)**

| Token | HEX | Role & Usage |
| :---- | :---- | :---- |
| `primary-50` | `#F0FDFA` | Pure highlight, light informational card background |
| `primary-100` | `#ECFEFF` | Tunnel end light (Step 6\) and soft light-theme badges |
| `primary-200` | `#5EEAD4` | Icon inner rim glow and horizon reflection |
| `primary-300` | `#2DD4BF` | **Dark Accent** — `VPN` wordmark in dark mode, CTA hover, connection rings |
| `primary-400` | `#14B8A6` | **Dark CTA** — Primary Connect button in dark mode (MUST pair with `#060A15` text) |
| `primary-500` | `#0D9488` | **Core Brand** — Crown windows, core brand reference, `VPN` in light mode |
| `primary-600` | `#0F766E` | **Light CTA** — Primary button & standard links in light mode (pair with `#FFFFFF` text) |
| `primary-700` | `#0B5F66` | Pressed button state and crown window depth |
| `primary-800` | `#084C49` | Deep muqarnas vault shadow at arch apex |
| `primary-900` | `#07444E` | Tunnel mouth (Step 1\) and deep featured dark cards |

## **3.2 Secondary — Midnight Lapis Navy (`--azadi-navy-*`)**

| Token | HEX | Role & Usage |
| :---- | :---- | :---- |
| `navy-950` | `#060A15` | Deepest canvas (footer, modal backdrop, high-contrast text on `#14B8A6`/`#2DD4BF` dark CTA buttons) |
| `navy-900` | `#090E1C` | **Dark Canvas** — Primary app background in dark mode; `AZADI` text in light mode |
| `navy-800` | `#111C35` | **Card Surface** — Elevated cards, server list rows, sidebar |
| `navy-700` | `#1A294B` | Server row hover state, input fields, lower icon sky gradient |
| `navy-600` | `#263B66` | Dark-mode borders and dividers |
| `navy-500` | `#334E82` | Focus rings and inactive secondary icons |

## **3.3 Monument Neutral — Joshaghan Marble (`--azadi-marble-*`)**

| Token | HEX | Role & Usage |
| :---- | :---- | :---- |
| `marble-50` | `#FFFFFF` | Tower top highlight, dark-mode headings, light-mode elevated cards |
| `marble-100` | `#FCF9F4` | **Light Canvas** — `AZADI` text in dark mode; primary light-mode website/app background |
| `marble-200` | `#F2EAE0` | Tower marble base; light-mode secondary surfaces (inputs, recessed sections) |
| `marble-300` | `#E6DDD0` | Tower side-wing highlight; light-mode borders |
| `marble-400` | `#C8BAA6` | Tower side-wing shadow; warm decorative accents |
| `marble-500` | `#9E8E78` | Muted warm text and print guidelines |

## **3.4 UI Text Neutrals & VPN Semantic Status Colors**

| Token | HEX | Role & Usage |
| :---- | :---- | :---- |
| `text-light-sub` | `#94A3B8` | Secondary text (latency, country labels, subtitles) in dark mode |
| `text-dark-sub` | `#475569` | Body paragraphs and descriptions in light mode |
| `text-muted` | `#64748B` | Disabled text, placeholders, tertiary labels |
| `status-connected` | `#10B981` | Connected & protected state, fast latency (`<80ms`) |
| `status-connecting` | `#F59E0B` | Connecting / reconnecting state, medium latency, warning badge |
| `status-error` | `#EF4444` | Disconnected / connection error / Kill Switch active |
| `status-info` | `#38BDF8` | Protocol badges (`WARP`, `MASQUE`, `VLESS`, `Hysteria2`, `Smart Route`) |

## **3.5 Six-Step Tunnel Depth Scale (`--azadi-tunnel-*`)**

Used for connecting ring animations, depth rings behind the Connect button, and bandwidth/speed visualizations:

| Step | Token | HEX |
| :---- | :---- | :---- |
| Step 1 (Mouth) | `tunnel-1` | `#07444E` |
| Step 2 | `tunnel-2` | `#0A616A` |
| Step 3 | `tunnel-3` | `#0D7B7D` |
| Step 4 | `tunnel-4` | `#129A94` |
| Step 5 | `tunnel-5` | `#34D3C2` |
| Step 6 (Core Light) | `tunnel-6` | `#ECFEFF` |

# **4\. Official Brand Gradients**

| Gradient Name | Token | CSS Definition | Usage |
| :---- | :---- | :---- | :---- |
| **Hero Sky Gradient** | `--azadi-grad-sky` | `linear-gradient(142deg, #090E1C 0%, #111C35 50%, #1A294B 100%)` | Icon backdrop, splash screen, website hero |
| **Ambient Portal Glow** | `--azadi-grad-glow` | `radial-gradient(circle at 50% 68%, rgba(15, 118, 110, 0.38) 0%, rgba(30, 58, 138, 0.14) 55%, rgba(9, 14, 28, 0) 100%)` | Soft ambient halo behind main Connect button and logo |
| **Primary CTA (Dark UI)** | `--azadi-grad-cta-dark` | `linear-gradient(135deg, #2DD4BF 0%, #14B8A6 55%, #0D9488 100%)` | Dark-mode Connect CTA (MUST use `#060A15` text) |
| **Primary CTA (Light UI)** | `--azadi-grad-cta-light` | `linear-gradient(135deg, #0D9488 0%, #0F766E 55%, #0B5F66 100%)` | Light-mode primary CTA (MUST use `#FFFFFF` text) |
| **Joshaghan Marble** | `--azadi-grad-marble` | `linear-gradient(180deg, #FFFFFF 0%, #FCF9F4 52%, #F2EAE0 100%)` | Azadi Tower body and dark-mode hero typography |
| **Shaded Marble Wing** | `--azadi-grad-wing` | `linear-gradient(180deg, #E6DDD0 0%, #C8BAA6 100%)` | Secondary warm surfaces and shaded wings |

# **5\. Mandatory Contrast & Accessibility Rules (WCAG 2.1)**

1. **Dark-Mode CTA Contrast Rule:** Text on bright turquoise buttons (`#14B8A6` or `#2DD4BF`) MUST be `#060A15` (Midnight Navy 950\) — NEVER white — to maintain \>8:1 (`AAA`) contrast.  
2. **Light-Mode CTA Contrast Rule:** Text on deep turquoise buttons (`#0F766E`) MUST be `#FFFFFF` (pure white).  
3. **Dark-Mode Body & Subtext:** Primary headings use `#FCF9F4` on `#090E1C`; secondary labels use `#94A3B8` on `#111C35`.  
4. **Light-Mode Body & Subtext:** Primary headings use `#090E1C` on `#FCF9F4`; body copy uses `#475569` on `#FFFFFF`.

# **6\. Typography System**

## **6.1 Official Font Families & Asset Paths (`assets/fonts/`)**

| Language / Role | Font Family | Format | Exact Repository Path(s) |
| :---- | :---- | :---- | :---- |
| **English (LTR UI & Headings)** | `Inter` | Variable TTF (`opsz`, `wght` 100–900) | `assets/fonts/inter/Inter-VariableFont_opsz,wght.ttf` |
| **Persian (RTL UI & Headings)** | `IRANYekan` | Static TTF (8 weights) | `assets/fonts/iranyekan/IRANYekan*.ttf` (see table below) |
| **Technical Metrics & Timers** | Monospace (`JetBrains Mono` / system monospace) | System / Bundled | Used with `tabular-nums` for session timers (`01:42:18`), latency (`48 ms`), IP addresses, and protocol tags |

## **6.2 IRANYekan Weight Mapping (`assets/fonts/iranyekan/`)**

| CSS / UI Weight | Weight Name | Exact File Path | Recommended Usage |
| :---- | :---- | :---- | :---- |
| `100` | Thin | `assets/fonts/iranyekan/IRANYekanThin.ttf` | Rarely used; large decorative display text only |
| `300` | Light | `assets/fonts/iranyekan/IRANYekanLight.ttf` | Subtle secondary captions |
| `400` | Regular | `assets/fonts/iranyekan/IRANYekanRegular.ttf` | Standard body text, settings descriptions, paragraphs |
| `500` | Medium | `assets/fonts/iranyekan/IRANYekanMedium.ttf` | Navigation labels, server list rows, input labels |
| `700` | Bold | `assets/fonts/iranyekan/IRANYekanBold.ttf` | Section headings, primary CTA button labels, status pills |
| `800` | ExtraBold | `assets/fonts/iranyekan/IRANYekanExtraBold.ttf` | Hero titles, splash headings |
| `900` | Black | `assets/fonts/iranyekan/IRANYekanBlack.ttf` | High-impact marketing / splash display |
| `950` | ExtraBlack | `assets/fonts/iranyekan/IRANYekanExtraBlack.ttf` | Display headlines only |

## **6.3 Type Scale, Direction & Implementation Rules for AI Agents**

* **Automatic Locale Font Switching:** When app locale is `en` (LTR), set primary font family to `Inter`; when locale is `fa` (RTL), set primary font family to `IRANYekan` with `Inter` as Latin fallback for mixed English/number strings.  
* **Line-Height Calibration:** Use `1.4`–`1.5` line-height for English (`Inter`) body text, and `1.65`–`1.75` line-height for Persian (`IRANYekan`) body text to preserve clean vertical rhythm and diacritic/glyph clearance.  
* **Tabular Numerals (**`tabular-nums`): Always apply `tabular-nums` to live session timers, upload/download speeds, and latency figures (`ms`) so digits never shift horizontally as values update.  
* **Variable Font Note (**`Inter`): `Inter-VariableFont_opsz,wght.ttf` supports both optical size (`opsz`) and continuous weight (`wght: 100..900`). Ensure the chosen cross-platform framework registers the variable weight axes properly (or generates static weight slices if a specific legacy OS target requires them).  
* **Open-Source Licensing Guardrail (**`IRANYekan`): `IRANYekan` is a commercial Persian typeface. Before pushing Stage 1 to a **public** open-source repository (GitHub), verify font licensing terms and exclude commercial `.ttf` binaries from public Git commits (via `.gitignore` \+ local/CI build assets) if the license prohibits public source redistribution.

# **7\. Production UI Icon Kit v1.0 (`assets/azadi-icon-kit.html`)**

Azadi VPN uses a dedicated, self-contained library of **48 custom UI icons** in the locked **Pure Technical Monoline** style. AI Agents MUST import icons exclusively from `assets/azadi-icon-kit.html` (via its built-in SVG Sprite, AI Manifest JSON, or CSS tokens) and NEVER mix third-party icon packs (such as Material Icons, FontAwesome, or Lucide) into the app UI.

## **7.1 Geometry & Optical Stroke Matrix**

* **Grid:** `24×24` `viewBox`, `20×20` live area (`2px` trim padding), `fill="none"`, `stroke="currentColor"`, `stroke-linecap="round"`, `stroke-linejoin="round"`.  
* **Optical Stroke Weight Rules:**

| Icon Size | Default Stroke | Active Stroke (`+0.25px` Boost) | Primary Platform / Usage |
| :---- | :---- | :---- | :---- |
| `16px` | `2.0px` | `2.0px` | Windows System Tray popovers, compact badges |
| `20px` | `1.75px` | `2.0px` | Windows desktop sidebar & toolbar |
| `24px` | `1.75px` | `2.0px` | Android Material 3 navigation & list rows |
| `32px+` | `1.5px` | `1.75px` | Empty states & large hero cards |

## **7.2 Locked Icon Color Mapping**

| State / Role | Dark Mode (Default) | Light Mode (Marble) |
| :---- | :---- | :---- |
| **Default (Inactive)** | `#94A3B8` (`text-light-sub`) | `#475569` (`text-dark-sub`) |
| **Hover** | `#FCF9F4` (`marble-100`) | `#090E1C` (`navy-900`) |
| **Active** | `#2DD4BF` (`primary-300`) | `#0F766E` (`primary-600`) |
| **Pressed** | `#14B8A6` (`primary-400`) | `#0B5F66` (`primary-700`) |
| **On Primary CTA** | `#060A15` (`navy-950` on `#14B8A6`) | `#FFFFFF` (`marble-50` on `#0F766E`) |
| **Disabled** | `#334E82` (`navy-500`) | `#9E8E78` (`marble-500`) |

## **7.3 48-Icon Catalog Coverage & RTL Mirroring Rules**

* **Categories (48 Total):** Brand DNA & VPN Core (8), Servers & Live Telemetry (8), Navigation & UI Primitives (15), Settings & Preferences (10), Donate / Pro / Support / Windows Tray (7).  
* **Brand DNA Icons (4):** `home-portal`, `kill-switch`, `protocol-key`, `pro-crown`.  
* **Mandatory RTL-Mirrored Icons (**`transform: scaleX(-1)` in Persian `dir="rtl"`): `smart-route`, `split-tunnel`, `chevron-forward`, `arrow-back`, `external-link`, `logout`, `support-chat`, `share-referral`. All other 40 icons remain symmetrical in RTL.

# **8\. Connect Button Motion & State Choreography (`assets/azadi-connect-button-studio.html`)**

The primary Connect button embeds the live animated Azadi Tower SVG with exterior atmospheric aura and concentric rings. AI Agents MUST replicate the exact 4-state choreography defined in `assets/azadi-connect-button-studio.html`:

| VPN State | Visual Palette | Core Motion Choreography |
| :---- | :---- | :---- |
| **Idle (Disconnected)** | Neutral slate-blue tunnel (`#1E293B` \-\> `#CBD5E1`) | Slow ambient breathing (`5.5s`), subtle dashed outer halo (`#64748B`, shifts to `#2DD4BF` on hover) |
| **Connecting / Reconnecting** | Warm amber/gold tunnel (`#5C2409` \-\> `#FFFBEB`) | 6-step staggered tunnel cascade (`1.35s`), crown windows pulsing center-outward, energy climbing tower ribs & wings (`1.2s`), dual orbiting border comets (`1.6s`), expanding exterior radar waves (`2.0s`) |
| **Connected (Protected)** | Persian Turquoise tunnel (`#07444E` \-\> `#ECFEFF`) | Spring-lock monument settle (`0.6s`), turquoise border lock-in seal (`0.72s`), one-shot confirmation shockwave (`0.9s`), calm breathing halo (`4.2s`) |
| **Error / Kill Switch** | Crimson tunnel (`#4C0E18` \-\> `#FEE2E2`) | Horizontal tactile shake (`0.48s`), one-shot red error shockwave (`0.75s`), pulsing dashed red alert ring & heartbeat (`1.8s`) |

* **Finalized Button Geometry & Circular Aura (Locked):** `Squircle` (`rx="112"` on `512×512` viewBox, 100% tower scale, matching `azadi-vpn-icon.svg` for seamless brand continuity). Do NOT implement the Circle button variant from the comparison studio. Behind the button, render an unclipped **circular soft `RadialGradient` aura** (`340px–360px` diameter on desktop hero stages, 8 Gaussian stops fading monotonically to `0.0` at the outer edge with zero `MaskFilter.blur`, cached inside `RepaintBoundary` and animated on GPU via `Transform.scale` + `Opacity` in `0.24–0.34` Dark / calibrated Light across `IDLE` `5.5s`, `CONNECTING` `1.8s`, `CONNECTED` `4.2s`, and `ERROR` `1.8s`).  
* **Reduced Motion Accessibility:** Honor OS `prefers-reduced-motion: reduce` by collapsing continuous animations to instant, calm color/state transitions.

# **9\. Official Splash Screen Specification (`assets/azadi-splash-studio.html`)**

Both Android and Windows MUST implement the locked **1.7s (`1700ms`) Portal Awakening** choreography (`cubic-bezier(0.22, 1, 0.36, 1)`) using exact brand SVGs, `IRANYekan` (FA RTL) / `Inter` (EN LTR) / `JetBrains Mono` (`tabular-nums`), and `v1.0.0 • NO-LOGS • ENCRYPTED` trust footer:

* **Android (Material Design 3 / Android 12+ `SplashScreen` API):**  
  * `windowSplashScreenBackground`: `#090E1C` (Dark) / `#FCF9F4` (Light)  
  * `windowSplashScreenAnimatedIcon`: Animated Azadi Tower Squircle within Android 12+ `288dp` safe circle  
  * `windowSplashScreenBrandingImage`: `azadi-wordmark-dark.svg` / `azadi-wordmark-light.svg` (`200×80dp` branding zone)  
  * `windowSplashScreenAnimationDuration`: `1700`  
* **Windows 11 / Windows 10 (Desktop Runner):**  
  * **Default Mode (`in-window-seamless`):** Full-window seamless boot (`1140×740` default, `960×640` minimum, `#090E1C` native backing brush) transitioning smoothly into the Home screen.  
  * **User-Selectable Mode (`floating-card`):** Compact floating splash (`460×312`, `22px` radius) selectable in Settings (`appearance.windowsSplashMode`).  
  * **Invisible GPU Warm-up (`WS_EX_LAYERED` + `LWA_ALPHA = 0`):** Cold launch renders invisibly on GPU (`1800ms` Win32 safety deadline with clean `KillTimer` across all 4 startup modes) while caching static tower/wordmark `RepaintBoundary` layers, registering `IRANYekan`/`Inter` fonts, preloading `azadi-splash.wav`, revealing cleanly (`LWA_ALPHA = 255`, stripping `WS_EX_LAYERED`), and settling 3 calm DWM frames before starting audio + `1700ms` motion together.  
* **Reduced Motion:** Collapse continuous animation to a calm `150ms` static fade when `prefers-reduced-motion` is enabled.

# **10\. Sonic Identity & Sound System (`assets/azadi-sound-studio.html`)**

Azadi VPN uses a cohesive **6-sound harmonic suite** (`D Major 9 / Lydian` palette, Profile A: **Turquoise Crystal**, 48 kHz 16-bit Stereo PCM WAV — convert to OGG Vorbis `128kbps` on Android for APK size efficiency):

| Sound ID | Asset File | Duration | Trigger Event |
| :---- | :---- | :---- | :---- |
| `splash` | `azadi-splash.wav` | `1.65s` | Cold app launch synced with 1.7s Splash animation |
| `connected` | `azadi-connected.wav` | `0.85s` | Tunnel verified & `CONNECTED` lock |
| `disconnected` | `azadi-disconnected.wav` | `0.52s` | Manual disconnect (`IDLE`) |
| `error` | `azadi-error.wav` | `0.58s` | Connection error / Kill Switch alert |
| `notification` | `azadi-notification.wav` | `0.62s` | In-app / OS toast & update alerts |
| `tap` | `azadi-tap.wav` | `0.12s` | Subtle UI toggle & server switch micro-interaction |

## **10.1 Mandatory Audio UX & Default Appearance Rules**

* **Fresh First-Launch Defaults (Windows & Android):**  
  * `appearance.themeMode`: **`ThemeMode.system`** (automatically follows OS Dark / Light theme while preserving full Dark/Light switcher in Settings).  
  * `appearance.localeCode`: **`en`** (English LTR by default, switchable anytime to `fa` RTL with Persian digits).  
* **User Audio Controls in Settings:** Expose clear toggles so users can enable/mute sounds at any time:  
  1. `audio.connectionAndAlerts` (default: **`true`**) — Connection, disconnection, error, and notification sounds.  
  2. `audio.splashChime` (default: **`true`**) — Startup splash chime synced with the 1.7s Portal Awakening animation.  
  3. `audio.tactileClicks` (default: **`false`**) — Subtle UI toggle/switch clicks.  
* **Zero Interruption:** On Android, use `SoundPool` with `AUDIOFOCUS_NONE` so background music/podcasts are NEVER paused. On both Android and Windows, strictly respect OS Silent / Do Not Disturb / Focus Assist modes.

# **11\. Android Mobile UI/UX Layouts (`assets/ui-layouts/android/`)**

Finalized interactive HTML/CSS prototypes exported from Google Stitch cover all **3 primary mobile tabs** (`Home`, `Servers`, `Settings`) across **both languages** (`EN` LTR & `FA` RTL with Persian digits) and **both themes** (`Dark` & `Light`) — **12 screens total**:

| Theme | Folder Path | Included Screens |
| :---- | :---- | :---- |
| **Dark Theme (Default)** | `assets/ui-layouts/android/dark/` | `azadi_vpn_home_mobile_en.html`, `azadi_vpn_home_mobile_fa.html`, `azadi_vpn_servers_mobile_en.html`, `azadi_vpn_servers_mobile_fa.html`, `azadi_vpn_settings_mobile_en.html`, `azadi_vpn_settings_mobile_fa.html` |
| **Light Theme (Marble)** | `assets/ui-layouts/android/light/` | `azadi_vpn_home_mobile_en_light.html`, `azadi_vpn_home_mobile_fa_light.html`, `azadi_vpn_servers_mobile_en_light.html`, `azadi_vpn_servers_mobile_fa_light.html`, `azadi_vpn_settings_mobile_en_light.html`, `azadi_vpn_settings_mobile_fa_light.html` |

## **11.1 Mandatory Stage 1 (v1.0) Alignment Rules for AI Agents**

The Stitch HTML files are the visual source of truth for spacing, card geometry, typography, and component layout. When translating them into Flutter for **Stage 1 v1.0**, AI Agents MUST apply these PRD alignment adjustments (per `docs/03-product-requirements.md`):

* **Home Screen:** Keep the **Donate** button exactly as designed in Stitch (linked to `official_links.donate` from `remote-config.json`). Replace prototype placeholder `VLESS Reality` / `Frankfurt #04` labels with live active Stage 1 transport/engine state (`Auto` / `Aether MASQUE` / `Psiphon` / `Tor`). Reserve a clean, non-intrusive top slot for **Admin Announcements** only — do NOT add any fixed ad banner to the Home screen (only Image Popup and Video Popup ad modals are used, and only when enabled by admin).  
* **Servers Screen:** Keep the designed `Custom` tab and `+ Add Custom Config` modal (QR / Clipboard / Subscription) gated behind a feature flag (`custom_configs_enabled: false`) in v1.0 so it stays hidden until approved for a future release.  
* **Settings Screen:**  
  * Hide or disable `Split Tunneling` in v1.0 (deferred to v1.1).  
  * Expand `Sound Effects` into the 3 locked toggles from Section 10 (`audio.connectionAndAlerts`, `audio.splashChime`, `audio.tactileClicks`).  
  * Include an **Anonymous Diagnostics** toggle (Zero-IP analytics & scrubbed crash reporting) and a **Check for Updates** row.  
  * Change the `About Azadi VPN` subtitle from `"No-Logs Audited"` to `"No-Logs • Open Source"` (`بدون ثبت لاگ • متن‌باز`) until an independent third-party audit is actually completed (per `docs/01-brand-identity.md`).

# **12\. Windows Desktop UI/UX Layouts (`assets/ui-layouts/windows/`)**

Finalized interactive HTML/CSS prototypes exported from Google Stitch cover all **7 desktop views & modals** (`Home`, `Servers`, `Settings`, `Logs`, `About`, `System Tray Popover`, and `Close Confirmation Modal`) across **both languages** (`EN` LTR & `FA` RTL with Persian digits) and **both themes** (`Dark` & `Light`) — **28 screens total**:

| Theme | Folder Path | Included Screens (EN & FA) |
| :---- | :---- | :---- |
| **Dark Theme (Default)** | `assets/ui-layouts/windows/dark/` | `azadi_vpn_home_desktop_{en,fa}.html`, `azadi_vpn_servers_desktop_{en,fa}.html`, `azadi_vpn_settings_desktop_{en,fa}.html`, `azadi_vpn_logs_desktop_{en,fa}.html`, `azadi_vpn_about_desktop_{en,fa}.html`, `azadi_vpn_system_tray_popover_{en,fa}.html`, `azadi_vpn_close_confirmation_modal_{en,fa}.html` |
| **Light Theme (Marble)** | `assets/ui-layouts/windows/light/` | `azadi_vpn_home_desktop_{en,fa}_light.html`, `azadi_vpn_servers_desktop_{en,fa}_light.html`, `azadi_vpn_settings_desktop_{en,fa}_light.html`, `azadi_vpn_logs_desktop_{en,fa}_light.html`, `azadi_vpn_about_desktop_{en,fa}_light.html`, `azadi_vpn_system_tray_popover_{en,fa}_light.html`, `azadi_vpn_close_confirmation_modal_{en,fa}_light.html` |

## **12.1 Mandatory Stage 1 (v1.0) Alignment Rules for Desktop AI Agents**

When translating the Windows Stitch HTML prototypes into Flutter Desktop for **Stage 1 v1.0**, AI Agents MUST apply these exact spec alignments:

* **Core Engine & License Labels (`Logs` & `About`):** Replace prototype dummy strings (`Xray-core v24.11.21`, `MIT Open Source`, `v1.4.2`, `VLESS Reality`) with our real locked metadata: **Core Engine:** `sing-box + Aether 2.4.0 (Psiphon / Tor fallback)`, **License:** `AGPL-3.0 Open Source`, **Version:** `v1.0.0`, and live active Stage 1 transport (`Auto` / `Aether MASQUE` / `Psiphon` / `Tor`).  
* **Sidebar `Routing` Item & Exact Stitch Icons:** Because `Smart Route` is already on Home/Settings and per-app `Split Tunneling` is deferred to v1.1, omit the standalone `Routing` sidebar link in v1.0. Use exact Stitch `<svg>` contours for `Logs`, `About`, `Account`, and `Collapse` (RTL-mirrored in Persian), with `150ms` hover states and `SystemMouseCursors.click` across all interactive controls.  
* **Home, Live Telemetry Units & System Tray Popover:** Keep `TUN` as the default mode, with `System Proxy` and `Local Proxy` cleanly supported via `sing-box`. Display real byte throughput units (**`KB/s`**, **`MB/s`**, **`GB/s`**) matching cumulative byte totals (NOT `Mbps` bits). Keep the **Donate** button (`official_links.donate`) and the `Free Plan / Pro coming soon` sidebar card intact. Reserve a top dismissible slot for **Admin Announcements** only (NO fixed ad banner; only Image Popup & Video Popup modals when enabled by admin). Dismiss the `372×560` Tray Popover cleanly on outside click via `WM_ACTIVATE(WA_INACTIVE)`.  
* **Window Close Confirmation & `closeButtonBehavior` (`azadi_vpn_close_confirmation_modal_*`):** Persist `windows.closeButtonBehavior` (`askEveryTime` default, `minimizeToTray`, `quitCompletely`) in `Settings → General`. When `askEveryTime` is active, clicking the desktop `×` button opens the `448px` **Close Azadi VPN?** modal displaying live tunnel status & active Stage 1 node/transport (never `Frankfurt #04`), two radio cards (`Minimize to System Tray [Recommended]` vs `Quit Azadi VPN completely`), and the `"Remember my choice and don't ask again"` checkbox.  
* **Local `Logs` Screen Privacy Guardrail:** Per `docs/05-security-privacy-threat-model.md`, keep logs strictly **in-memory, local-only, and scrubbed of user destination domains/IPs** (show only engine lifecycle, Wintun status, and sanitized events).  
* **Settings Screen:** Keep `Launch on Startup`, `Skip Splash Screen` (plus `appearance.windowsSplashMode`: In-Window vs. Floating Card), `Close Button Behavior`, expand `Sound Effects` into the 3 locked toggles from Section 10, include **Anonymous Diagnostics** (Zero-IP telemetry opt-out toggle), and keep `Custom` config import hidden behind `custom_configs_enabled: false` in v1.0.