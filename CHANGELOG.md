# **Changelog — Azadi VPN**

All notable changes to **Azadi VPN** (Windows & Android) will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

# **\[Unreleased\]**

## **Added**

* **Milestone 3 (M3) — Android Multi-Core VPN Engine & Google Play Compliance (Pending Real Device Test):**
  * **Reproducible Multi-Core Packaging (`scripts/setup_android_cores.ps1`, `scripts/SHA256SUMS`, `.gitignore`, `THIRD_PARTY_NOTICES.md`):** Built pinned `SagerNet/sing-box v1.14.5` (`libbox.aar`, `arm64-v8a` & `armeabi-v7a`, `-libname=box`, 16 KB ELF aligned), staged pinned `CluvexStudio/Aether v2.4.0` binaries (`libaether.so` MASQUE/WG + Arti Tor, `liblyrebird.so`, `libpsiphon.so` with `useLegacyPackaging = true` for Android 10+ W^X), staged pinned `heiher/hev-socks5-tunnel 2.20.0`, and bundled verified `Chocolate4U/Iran-sing-box-rules` (`geoip-ir.srs`, `geosite-ir.srs`) while keeping heavy `.aar`/`.so` artifacts out of Git.
  * **Android Native `VpnService` & Failover Runtime (`app/android/app/src/main/kotlin/me/azadivpn/app/vpn/`):** Added `AzadiVpnService` (`foregroundServiceType="specialUse"`, `PROPERTY_SPECIAL_USE_FGS_SUBTYPE`, `addDisallowedApplication("me.azadivpn.app")`, dual-stack IPv4/IPv6 with IPv6 leak guard, encrypted DoH `1.1.1.1` DNS leak protection + `AndroidLocalDnsTransport`, `ConnectivityManager.NetworkCallback` Wi-Fi <-> Cellular handoff recovery, `hev-socks5-tunnel` API 29+ fallback, deterministic `tunFd` and subprocess cleanup on disconnect/`onRevoke()`/`onDestroy()`), `LocalCoreProcessManager` (API 29+ Aether gating with Android 8/9 skip, outside-Git `BuildConfig` Psiphon creds, public Tor bridges via Lyrebird), `HealthProber` (real HTTP 204 over local SOCKS5), `VpnBridgeHandler`, and `build.gradle.kts` ABI stripping (`arm64-v8a` & `armeabi-v7a` only).
  * **Dart Orchestration, Smart Route & Play Compliance UI (`app/lib/`):** Added `EndpointConstants`, `SingBoxConfigBuilder`, `CoreOrchestrator` (parallel health probing & fallback chain across Aether MASQUE -> Aether WireGuard -> Psiphon -> Tor -> Emergency Rescue Nodes), `AndroidVpnBridge` / `AndroidVpnEngineAdapter`, bilingual `VpnDisclosureDialog` prior to `VpnService.prepare()`, Smart Route toggle (`.ir` / Iran GeoIP direct bypass), Android OS Always-on VPN / Kill Switch settings shortcut, updated localizations (`app_en.arb` / `app_fa.arb`), and 9 new unit/widget tests in `app/test/m3_orchestrator_and_config_test.dart`.

* **Milestone 2 (M2) — 4-State Connect Button, 1.7s Portal Awakening Splash & Riverpod VPN State Machine (`app/`):**
  * Implemented the Riverpod 4-state VPN connection machine (`IDLE`, `CONNECTING`, `CONNECTED`, `ERROR`) in `core/vpn/` (`VpnController`, `VpnSessionState`, `VpnEngineAdapter`) with automated audio triggers (`tap` only when canceling `CONNECTING -> IDLE`, `connected` on connect, `disconnected` strictly on `CONNECTED -> IDLE`, `error` on failure) and non-mocked release guard (`UnconfiguredVpnEngineAdapter`).
  * Implemented shared Azadi Tower + wordmark vector geometry and painter (`AzadiTowerVector`, `AzadiWordmarkVector`, `AzadiTowerRenderer`, `parseSvgPathData`) powering the locked Squircle (`rx="112"` on `512x512`) 4-state `AzadiConnectButton` (idle breathing + hover halo, amber 6-step tunnel cascade + crown pulse + climbing rib glow + dual orbiting comets + sonar ripples, spring-locked Persian Turquoise connected state, error shake + shockwave, and `disableAnimations` reduced-motion fallback).
  * Implemented the 1.7s Portal Awakening splash sequence (`AzadiSplashOverlay`) across Android (`androidx.core:core-splashscreen:1.0.1` immediate `setKeepOnScreenCondition { false }` handoff + `values-v31` styles) and Windows (native C++ `MethodChannel("me.azadivpn.app/window")` supporting default `in-window-seamless` `960x640` and centered borderless `floating-card` `460x312` expanding to `960x640`), plus Settings toggles (`WindowsSplashMode`, `skipSplashScreen`) and `audio.splashChime` sync.
  * Added `kDebugMode`-only `M2DebugControllerBar` for direct state jumps, 2.5s connect/error simulations, and 1.7s splash replay.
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

