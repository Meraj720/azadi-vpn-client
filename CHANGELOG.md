# **Changelog — Azadi VPN**

All notable changes to **Azadi VPN** (Windows & Android) will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

# **\[Unreleased\]**

## **Added**

* **Milestone 1 (M1) — Foundation, Design System, Icons, Audio & Bilingual Scaffold (`app/`):**
  * Scaffolded Flutter application (`me.azadivpn.app`) across modular `config/`, `core/`, `platform/`, and `ui/` layers with Android `play` (`tools:node="remove"` on `REQUEST_INSTALL_PACKAGES`) and `direct` product flavors (`minSdk = 26`, `targetSdk = 36`, `compileSdk = 36`) plus Windows runner support.
  * Added repository security `.gitignore` (blocking keystores/keys/secrets, commercial `IRANYekan` `.ttf` files, `assets/ui-layouts/`, and build artifacts), official GNU `AGPL-3.0` `LICENSE`, `THIRD_PARTY_NOTICES.md`, and local Git repository on `main`.
  * Implemented exact Dark (*Midnight Azadi*) and Light (*Light Marble*) color tokens/gradients (`AzadiColors`, `AzadiPaletteExtension`, `AzadiTheme`), typography (`Inter` variable font with `tnum`, runtime `AzadiFontLoader` for 8 `IRANYekan` weights with bundled open-source `Vazirmatn` SIL OFL 1.1 fallback), and bilingual `en` (LTR) / `fa` (RTL) ARB localization.
  * Implemented the custom 48-icon Pure Technical Monoline SVG engine (`AzadiIcons`, `AzadiIcon`) with optical stroke widths and 8 RTL-mirrored icons, plus official Azadi Tower Android `mipmap-*` and 7-frame Windows `.ico` launcher icons.
  * Implemented the 6-effect sonic system (`SoundEffectManager` Kotlin `SoundPool` with `AUDIOFOCUS_NONE` and Ringer/DND checks over `res/raw/azadi_*.ogg`, Windows Win32 Focus Assist/mute check over `audioplayers`, and `audio.{connectionAndAlerts,splashChime,tactileClicks}` settings persistence).
* **Project Foundation:** Initialized `Azadi VPN Project` documentation suite (`README.md`, `AGENTS.md`, `CURRENT_STATE.md`, `CHANGELOG.md`, and `docs/01` through `docs/07`).  
* **Stage 1 Brand Identity (Locked):** Finalized `Azadi VPN`, official domain `azadivpn.me`, permanent Application ID `me.azadivpn.app`, primary taglines (`Azadi Means Digital Freedom` / `دروازه‌ای به آزادی دیجیتال`), and 13-slogan campaign library.  
* **Stage 2 Visual & Sonic Identity (Locked):** Finalized brand SVGs (`icons/`, 8 dark/light `tray/` icons, `wordmarks/`, `lockups/`), typography (`Inter` Variable TTF \+ `IRANYekan` 8 static weights), Color Studio, 48-icon Pure Technical Monoline kit, animated `Squircle` 4-state Connect Button, 1.7s Android/Windows Splash Screen studio, and 6-sound Sonic Identity studio.  
* **Stage 3–7 Specs (Locked):** Finalized PRD, Flutter \+ Riverpod \+ chained `sing-box`/`Aether 2.4.0`/`Psiphon`/`Tor`/`Emergency Rescue` architecture, Cloudflare Pages \+ Offline Ed25519 Local Admin Tool \+ Zero-IP Telemetry Worker, 5-layer Anti-Hack Security Model, Two-Repo GitHub boundary (`AGPL-3.0` public client vs. private ops), 7-milestone VibeCoding roadmap, and Admin Operations Runbook.

# **\[1.0.0\] — Planned (Stage 1 Bootstrap MVP)**

## **Planned**

* Unified 1-tap VPN client for Windows (Setup \+ Portable) and Android (Google Play `.aab` `play` flavor \+ `direct` `.apk` flavor).  
* Automatic multi-core anti-censorship orchestration (`Aether 2.4.0` MASQUE/WireGuard \+ `Psiphon` \+ `Tor` \+ Iran-Access Emergency Rescue Nodes) over `sing-box` TUN \+ Smart Route.  
* Remote-controlled Admin Plane (Announcements, Optional/Forced Updates, 3 independently toggleable Ad Slots, Dynamic Engine Priority, Feature Flags, Mirrors) and Privacy-First Zero-IP Analytics & Scrubbed Crash Diagnostics.

