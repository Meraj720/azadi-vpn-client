# Third-Party Notices — Azadi VPN

This document tracks third-party open-source packages, fonts, and components
integrated into the **Azadi VPN** client (`AGPL-3.0`).

---

## Fonts

* **Inter** (`Inter-VariableFont_opsz,wght.ttf`) — SIL Open Font License 1.1 (`SIL OFL 1.1`)
* **Vazirmatn** (Open-source Persian fallback typeface) — SIL Open Font License 1.1 (`SIL OFL 1.1`)
  *(Note: Commercial `IRANYekan` binaries are excluded from public source commits per FontIran licensing and loaded locally when present.)*

## Flutter & Dart Dependencies (`app/pubspec.yaml`)

* `flutter` & `flutter_localizations` — BSD-3-Clause
* `material_ui` (`^1.1.0`) — MIT
* `flutter_riverpod` (`^3.5.0`) — MIT
* `shared_preferences` (`^2.5.6`) — MIT
* `flutter_svg` (`^2.5.1`) — MIT
* `audioplayers` (`^6.8.1`) — MIT
* `intl` (`^0.20.3`) — MIT
* `tray_manager` (`^0.9.1`) — MIT
* `win32` (`^6.4.0`) — BSD-3-Clause
* `ffi` (`^2.2.0`) — BSD-3-Clause
* `path_provider` (`^2.1.6`) — BSD-3-Clause
* `flutter_lints` (`^6.0.0`, dev) — MIT

*(VPN core upstream notices — `sing-box`, `Aether`, `psiphon-tunnel-core`, `Tor` / `Lyrebird`, `Wintun`, `hev-socks5-tunnel` — are maintained below as integrated.)*

## Windows Multi-Core VPN Engines (Milestone 4)

* **sing-box (`sing-box.exe`, `v1.14.5`)** — `github.com/SagerNet/sing-box` — GNU General Public License v3.0 (`GPL-3.0`)
* **Aether (`v2.4.0`, `aether.exe`)** — `github.com/CluvexStudio/Aether` — GNU Affero General Public License v3.0 (`AGPL-3.0`), integrating Cloudflare `Quiche` (`BSD-2-Clause`) and `Arti` Tor client (`MIT`/`Apache-2.0`)
* **Lyrebird (`pt/lyrebird.exe`, bundled via Aether `v2.4.0`)** — `gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird` — `BSD-3-Clause` / `GPL-3.0`
* **Psiphon (`pt/psiphon-tunnel-core.exe`, bundled via Aether `v2.4.0`)** — `github.com/Psiphon-Labs/psiphon-tunnel-core` — GNU General Public License v3.0 (`GPL-3.0`)
* **Wintun (`0.14.1`, `wintun.dll`)** — `wintun.net` (WireGuard) — GNU General Public License v2.0 (`GPL-2.0`, WHQL-signed driver)

## Android Multi-Core VPN Engines (Milestone 3)

* **sing-box (`libbox.aar`, `v1.14.5`)** — `github.com/SagerNet/sing-box` — GNU General Public License v3.0 (`GPL-3.0`) with upstream SagerNet notices (`sing-box` / `gVisor` / `quic-go` / `wireguard-go`)
* **Aether (`v2.4.0`, `libaether.so`)** — `github.com/CluvexStudio/Aether` — GNU Affero General Public License v3.0 (`AGPL-3.0`), integrating Cloudflare `Quiche` (`BSD-2-Clause`) and `Arti` Tor client (`MIT`/`Apache-2.0`)
* **Lyrebird (`liblyrebird.so`, bundled via Aether `v2.4.0`)** — `gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird` — `BSD-3-Clause` / `GPL-3.0` (obfs4, Snowflake, WebTunnel, meek_lite)
* **Psiphon (`libpsiphon.so`, `psiphon-tunnel-core` ConsoleClient, bundled via Aether `v2.4.0`)** — `github.com/Psiphon-Labs/psiphon-tunnel-core` — GNU General Public License v3.0 (`GPL-3.0`)
* **hev-socks5-tunnel (`2.20.0`, `hev-socks5-tunnel.aar`)** — `github.com/heiher/hev-socks5-tunnel` — MIT License
* **Iran-sing-box-rules (`geoip-ir.srs`, `geosite-ir.srs`)** — `github.com/Chocolate4U/Iran-sing-box-rules` — Open-source GeoIP/Geosite rule-sets
* **AndroidX Core KTX & SplashScreen** — Apache License 2.0
