/// Categories for the locked 48-icon Pure Technical Monoline kit.
enum AzadiIconCategory {
  brand,
  network,
  ui,
  settings,
  growth,
}

/// Identifiers for all 48 official Azadi VPN icons from `assets/azadi-icon-kit.html`.
enum AzadiIconId {
  // 1. Brand DNA & VPN Core (8)
  homePortal,
  shieldProtected,
  killSwitch,
  protocolKey,
  smartConnect,
  smartRoute,
  splitTunnel,
  tunMode,

  // 2. Servers, Network & Telemetry (8)
  serversGlobe,
  pingSignal,
  speedChart,
  download,
  upload,
  dnsServer,
  systemProxy,
  ipLocation,

  // 3. Navigation & UI Primitives (15)
  chevronForward,
  chevronDown,
  arrowBack,
  close,
  check,
  plus,
  search,
  refreshPing,
  copy,
  clipboardPaste,
  trash,
  qrImport,
  externalLink,
  eye,
  eyeOff,

  // 4. Settings, Status & Preferences (10)
  settings,
  autoConnect,
  starFavorite,
  lockSecure,
  alertTriangle,
  infoCircle,
  bell,
  themeMoon,
  themeSun,
  language,

  // 5. Donate, Pro Account, Support & Windows (7)
  donateHeart,
  proCrown,
  userAccount,
  logout,
  supportChat,
  shareReferral,
  trayWindow,
}

class AzadiIconSpec {
  const AzadiIconSpec({
    required this.id,
    required this.slug,
    required this.category,
    required this.labelEn,
    required this.labelFa,
    required this.brandDna,
    required this.rtlMirror,
    required this.svgBody,
  });

  final AzadiIconId id;
  final String slug;
  final AzadiIconCategory category;
  final String labelEn;
  final String labelFa;
  final bool brandDna;
  final bool rtlMirror;
  final String svgBody;
}

/// Registry of all 48 locked Pure Technical Monoline icons extracted verbatim
/// from `assets/azadi-icon-kit.html`.
abstract final class AzadiIcons {
  static const Map<AzadiIconId, AzadiIconSpec> registry = {
    // === 1. BRAND DNA & VPN CORE (8) ===
    AzadiIconId.homePortal: AzadiIconSpec(
      id: AzadiIconId.homePortal,
      slug: 'home-portal',
      category: AzadiIconCategory.brand,
      labelEn: 'Home Portal',
      labelFa: 'خانه (پورتال آزادی)',
      brandDna: true,
      rtlMirror: false,
      svgBody:
          '<path d="M4 19.4V10.6C4 9.8 4.4 9 5 8.5L10.7 3.8C11.5 3.15 12.5 3.15 13.3 3.8L19 8.5C19.6 9 20 9.8 20 10.6V19.4C20 20.3 19.3 21 18.4 21H5.6C4.7 21 4 20.3 4 19.4Z"/><path d="M9 21V16C9 13.8 10.4 12.1 12 11.4C13.6 12.1 15 13.8 15 16V21"/>',
    ),
    AzadiIconId.shieldProtected: AzadiIconSpec(
      id: AzadiIconId.shieldProtected,
      slug: 'shield-protected',
      category: AzadiIconCategory.brand,
      labelEn: 'Shield Protected',
      labelFa: 'محافظت‌شده',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M12 2.8L4.8 5.65C4.32 5.84 4 6.3 4 6.82V11.8C4 16.55 7.42 20.08 11.55 21.28C11.84 21.37 12.16 21.37 12.45 21.28C16.58 20.08 20 16.55 20 11.8V6.82C20 6.3 19.68 5.84 19.2 5.65L12 2.8Z"/><path d="M8.8 12.2L11 14.4L15.4 9.7"/>',
    ),
    AzadiIconId.killSwitch: AzadiIconSpec(
      id: AzadiIconId.killSwitch,
      slug: 'kill-switch',
      category: AzadiIconCategory.brand,
      labelEn: 'Kill Switch',
      labelFa: 'کیل سوییچ',
      brandDna: true,
      rtlMirror: false,
      svgBody:
          '<rect x="3" y="3" width="18" height="18" rx="5"/><path d="M8.6 9.4A4.6 4.6 0 1 0 15.4 9.4"/><path d="M12 7.2V12.1"/>',
    ),
    AzadiIconId.protocolKey: AzadiIconSpec(
      id: AzadiIconId.protocolKey,
      slug: 'protocol-key',
      category: AzadiIconCategory.brand,
      labelEn: 'Protocol Key',
      labelFa: 'پروتکل و رمزنگاری',
      brandDna: true,
      rtlMirror: false,
      svgBody:
          '<circle cx="12" cy="12" r="9.2"/><path d="M10.45 11.55A2.4 2.4 0 1 1 13.55 11.55L14.15 16.25C14.2 16.66 13.86 17 13.45 17H10.55C10.14 17 9.8 16.66 9.85 16.25Z"/>',
    ),
    AzadiIconId.smartConnect: AzadiIconSpec(
      id: AzadiIconId.smartConnect,
      slug: 'smart-connect',
      category: AzadiIconCategory.brand,
      labelEn: 'Smart Connect',
      labelFa: 'اتصال هوشمند',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M13.3 2.8L5.2 12.8C4.8 13.3 5.15 14 5.8 14H11.4L10.7 21.2L18.8 11.2C19.2 10.7 18.85 10 18.2 10H12.6L13.3 2.8Z"/>',
    ),
    AzadiIconId.smartRoute: AzadiIconSpec(
      id: AzadiIconId.smartRoute,
      slug: 'smart-route',
      category: AzadiIconCategory.brand,
      labelEn: 'Smart Route',
      labelFa: 'مسیریابی هوشمند',
      brandDna: false,
      rtlMirror: true,
      svgBody:
          '<circle cx="6.5" cy="18" r="2.1"/><circle cx="6.5" cy="6" r="2.1"/><circle cx="17.5" cy="6" r="2.1"/><path d="M6.5 15.9V8.1"/><path d="M6.5 15.5C6.5 11.6 17.5 12.4 17.5 8.1"/>',
    ),
    AzadiIconId.splitTunnel: AzadiIconSpec(
      id: AzadiIconId.splitTunnel,
      slug: 'split-tunnel',
      category: AzadiIconCategory.brand,
      labelEn: 'Split Tunnel',
      labelFa: 'تونل تقسیم‌شده',
      brandDna: false,
      rtlMirror: true,
      svgBody:
          '<rect x="3.5" y="3.5" width="7" height="7" rx="2"/><rect x="3.5" y="13.5" width="7" height="7" rx="2"/><rect x="13.5" y="13.5" width="7" height="7" rx="2"/><circle cx="17" cy="7" r="3.5"/>',
    ),
    AzadiIconId.tunMode: AzadiIconSpec(
      id: AzadiIconId.tunMode,
      slug: 'tun-mode',
      category: AzadiIconCategory.brand,
      labelEn: 'TUN Mode',
      labelFa: 'حالت TUN شبکه',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M12 3.6L20.2 8.1L12 12.6L3.8 8.1L12 3.6Z"/><path d="M3.8 12.2L12 16.7L20.2 12.2"/><path d="M3.8 16.2L12 20.7L20.2 16.2"/>',
    ),

    // === 2. SERVERS, NETWORK & TELEMETRY (8) ===
    AzadiIconId.serversGlobe: AzadiIconSpec(
      id: AzadiIconId.serversGlobe,
      slug: 'servers-globe',
      category: AzadiIconCategory.network,
      labelEn: 'Servers Globe',
      labelFa: 'لیست سرورها',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<circle cx="12" cy="12" r="9.2"/><path d="M2.8 12H21.2"/><path d="M12 2.8C14.5 5.2 15.8 8.5 15.8 12C15.8 15.5 14.5 18.8 12 21.2C9.5 18.8 8.2 15.5 8.2 12C8.2 8.5 9.5 5.2 12 2.8Z"/>',
    ),
    AzadiIconId.pingSignal: AzadiIconSpec(
      id: AzadiIconId.pingSignal,
      slug: 'ping-signal',
      category: AzadiIconCategory.network,
      labelEn: 'Ping Signal',
      labelFa: 'کیفیت پینگ',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M5 19.5V15.5"/><path d="M9.67 19.5V12"/><path d="M14.33 19.5V8.5"/><path d="M19 19.5V4.5"/>',
    ),
    AzadiIconId.speedChart: AzadiIconSpec(
      id: AzadiIconId.speedChart,
      slug: 'speed-chart',
      category: AzadiIconCategory.network,
      labelEn: 'Speed Telemetry',
      labelFa: 'نمودار سرعت زنده',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M3 12.5H6.8L9.5 5.5L14 18.5L16.8 12.5H21"/>',
    ),
    AzadiIconId.download: AzadiIconSpec(
      id: AzadiIconId.download,
      slug: 'download',
      category: AzadiIconCategory.network,
      labelEn: 'Download',
      labelFa: 'سرعت دانلود',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M12 4V15.4"/><path d="M7.8 11.2L12 15.4L16.2 11.2"/><path d="M4.5 16.5V18C4.5 19.1 5.4 20 6.5 20H17.5C18.6 20 19.5 19.1 19.5 18V16.5"/>',
    ),
    AzadiIconId.upload: AzadiIconSpec(
      id: AzadiIconId.upload,
      slug: 'upload',
      category: AzadiIconCategory.network,
      labelEn: 'Upload',
      labelFa: 'سرعت آپلود',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M12 15.4V4"/><path d="M7.8 8.2L12 4L16.2 8.2"/><path d="M4.5 16.5V18C4.5 19.1 5.4 20 6.5 20H17.5C18.6 20 19.5 19.1 19.5 18V16.5"/>',
    ),
    AzadiIconId.dnsServer: AzadiIconSpec(
      id: AzadiIconId.dnsServer,
      slug: 'dns-server',
      category: AzadiIconCategory.network,
      labelEn: 'DNS & Ports',
      labelFa: 'تنظیمات DNS',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<rect x="3.5" y="4" width="17" height="6.5" rx="2.2"/><rect x="3.5" y="13.5" width="17" height="6.5" rx="2.2"/><path d="M7 7.25H7.01M11.5 7.25H16.8M7 16.75H7.01M11.5 16.75H16.8"/>',
    ),
    AzadiIconId.systemProxy: AzadiIconSpec(
      id: AzadiIconId.systemProxy,
      slug: 'system-proxy',
      category: AzadiIconCategory.network,
      labelEn: 'System Proxy',
      labelFa: 'پروکسی سیستم',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M4.5 8.5H19.5M16 5L19.5 8.5L16 12"/><path d="M19.5 15.5H4.5M8 12L4.5 15.5L8 19"/>',
    ),
    AzadiIconId.ipLocation: AzadiIconSpec(
      id: AzadiIconId.ipLocation,
      slug: 'ip-location',
      category: AzadiIconCategory.network,
      labelEn: 'IP Location',
      labelFa: 'موقعیت و IP',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M12 21C12 21 18.5 15.4 18.5 10.2A6.5 6.5 0 1 0 5.5 10.2C5.5 15.4 12 21 12 21Z"/><circle cx="12" cy="10" r="2.4"/>',
    ),

    // === 3. NAVIGATION & UI PRIMITIVES (15) ===
    AzadiIconId.chevronForward: AzadiIconSpec(
      id: AzadiIconId.chevronForward,
      slug: 'chevron-forward',
      category: AzadiIconCategory.ui,
      labelEn: 'Chevron Forward',
      labelFa: 'ورود به زیرصفحه',
      brandDna: false,
      rtlMirror: true,
      svgBody: '<path d="M9 5.5L15.5 12L9 18.5"/>',
    ),
    AzadiIconId.chevronDown: AzadiIconSpec(
      id: AzadiIconId.chevronDown,
      slug: 'chevron-down',
      category: AzadiIconCategory.ui,
      labelEn: 'Chevron Down',
      labelFa: 'باز کردن کشویی',
      brandDna: false,
      rtlMirror: false,
      svgBody: '<path d="M5.5 9L12 15.5L18.5 9"/>',
    ),
    AzadiIconId.arrowBack: AzadiIconSpec(
      id: AzadiIconId.arrowBack,
      slug: 'arrow-back',
      category: AzadiIconCategory.ui,
      labelEn: 'Arrow Back',
      labelFa: 'بازگشت',
      brandDna: false,
      rtlMirror: true,
      svgBody: '<path d="M19 12H5"/><path d="M11 6L5 12L11 18"/>',
    ),
    AzadiIconId.close: AzadiIconSpec(
      id: AzadiIconId.close,
      slug: 'close',
      category: AzadiIconCategory.ui,
      labelEn: 'Close',
      labelFa: 'بستن',
      brandDna: false,
      rtlMirror: false,
      svgBody: '<path d="M6.5 6.5L17.5 17.5"/><path d="M17.5 6.5L6.5 17.5"/>',
    ),
    AzadiIconId.check: AzadiIconSpec(
      id: AzadiIconId.check,
      slug: 'check',
      category: AzadiIconCategory.ui,
      labelEn: 'Check',
      labelFa: 'تایید / انتخاب',
      brandDna: false,
      rtlMirror: false,
      svgBody: '<path d="M4.8 12.6L9.6 17.4L19.2 7.2"/>',
    ),
    AzadiIconId.plus: AzadiIconSpec(
      id: AzadiIconId.plus,
      slug: 'plus',
      category: AzadiIconCategory.ui,
      labelEn: 'Plus / Add',
      labelFa: 'افزودن',
      brandDna: false,
      rtlMirror: false,
      svgBody: '<path d="M12 5V19"/><path d="M5 12H19"/>',
    ),
    AzadiIconId.search: AzadiIconSpec(
      id: AzadiIconId.search,
      slug: 'search',
      category: AzadiIconCategory.ui,
      labelEn: 'Search',
      labelFa: 'جستجو',
      brandDna: false,
      rtlMirror: false,
      svgBody: '<circle cx="10.8" cy="10.8" r="6.8"/><path d="M16 16L20.5 20.5"/>',
    ),
    AzadiIconId.refreshPing: AzadiIconSpec(
      id: AzadiIconId.refreshPing,
      slug: 'refresh-ping',
      category: AzadiIconCategory.ui,
      labelEn: 'Refresh Ping',
      labelFa: 'تست پینگ / بروزرسانی',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M4.76 10.06A7.5 7.5 0 0 1 17.75 7.18"/><path d="M18 4.2V7.3H14.9"/><path d="M19.24 13.94A7.5 7.5 0 0 1 6.25 16.82"/><path d="M6 19.8V16.7H9.1"/>',
    ),
    AzadiIconId.copy: AzadiIconSpec(
      id: AzadiIconId.copy,
      slug: 'copy',
      category: AzadiIconCategory.ui,
      labelEn: 'Copy',
      labelFa: 'کپی',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<rect x="9" y="9" width="11" height="11" rx="2.4"/><path d="M9 15H5.5C4.4 15 3.5 14.1 3.5 13V5.5C3.5 4.4 4.4 3.5 5.5 3.5H13C14.1 3.5 15 4.4 15 5.5V9"/>',
    ),
    AzadiIconId.clipboardPaste: AzadiIconSpec(
      id: AzadiIconId.clipboardPaste,
      slug: 'clipboard-paste',
      category: AzadiIconCategory.ui,
      labelEn: 'Paste Clipboard',
      labelFa: 'افزودن از کلیپ‌بورد',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<rect x="8.5" y="3" width="7" height="3.2" rx="1.2"/><path d="M8.5 4.6H6.5C5.4 4.6 4.5 5.5 4.5 6.6V19C4.5 20.1 5.4 21 6.5 21H17.5C18.6 21 19.5 20.1 19.5 19V6.6C19.5 5.5 18.6 4.6 17.5 4.6H15.5"/><path d="M8.5 11.5H15.5M8.5 15.5H13"/>',
    ),
    AzadiIconId.trash: AzadiIconSpec(
      id: AzadiIconId.trash,
      slug: 'trash',
      category: AzadiIconCategory.ui,
      labelEn: 'Delete / Trash',
      labelFa: 'حذف',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M4 6.5H20"/><path d="M9 6.5V4.8C9 3.9 9.7 3.2 10.6 3.2H13.4C14.3 3.2 15 3.9 15 4.8V6.5"/><path d="M6.2 6.5L7.1 19C7.2 20.1 8.1 21 9.2 21H14.8C15.9 21 16.8 20.1 16.9 19L17.8 6.5"/><path d="M10.2 10.8V16.8M13.8 10.8V16.8"/>',
    ),
    AzadiIconId.qrImport: AzadiIconSpec(
      id: AzadiIconId.qrImport,
      slug: 'qr-import',
      category: AzadiIconCategory.ui,
      labelEn: 'QR Import',
      labelFa: 'اسکن QR Code',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<rect x="3.5" y="3.5" width="6.5" height="6.5" rx="1.6"/><rect x="14" y="3.5" width="6.5" height="6.5" rx="1.6"/><rect x="3.5" y="14" width="6.5" height="6.5" rx="1.6"/><path d="M14.5 14.5H17M20 14.5V17.5M14.5 20H17.5M20 20H20.01"/>',
    ),
    AzadiIconId.externalLink: AzadiIconSpec(
      id: AzadiIconId.externalLink,
      slug: 'external-link',
      category: AzadiIconCategory.ui,
      labelEn: 'External Link',
      labelFa: 'لینک بیرونی',
      brandDna: false,
      rtlMirror: true,
      svgBody:
          '<path d="M14 5H6.2C5 5 4 6 4 7.2V17.8C4 19 5 20 6.2 20H16.8C18 20 19 19 19 17.8V10"/><path d="M14 4H20V10"/><path d="M20 4L11 13"/>',
    ),
    AzadiIconId.eye: AzadiIconSpec(
      id: AzadiIconId.eye,
      slug: 'eye',
      category: AzadiIconCategory.ui,
      labelEn: 'Show / Eye',
      labelFa: 'نمایش (IP / رمز)',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M2.8 12C4.5 8 7.9 5.5 12 5.5C16.1 5.5 19.5 8 21.2 12C19.5 16 16.1 18.5 12 18.5C7.9 18.5 4.5 16 2.8 12Z"/><circle cx="12" cy="12" r="2.8"/>',
    ),
    AzadiIconId.eyeOff: AzadiIconSpec(
      id: AzadiIconId.eyeOff,
      slug: 'eye-off',
      category: AzadiIconCategory.ui,
      labelEn: 'Hide / Privacy',
      labelFa: 'مخفی‌سازی حریم خصوصی',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M10.4 6C10.9 5.9 11.4 5.8 12 5.8C16 5.8 19.4 8.2 21.1 12C20.4 13.5 19.4 14.9 18.2 15.9"/><path d="M14.8 17.8C13.9 18.1 13 18.2 12 18.2C8 18.2 4.6 15.8 2.9 12C3.8 10 5.3 8.3 7.1 7.2"/><path d="M9.9 9.9A3 3 0 0 0 14.1 14.1"/><path d="M3.5 3.5L20.5 20.5"/>',
    ),

    // === 4. SETTINGS, STATUS & PREFERENCES (10) ===
    AzadiIconId.settings: AzadiIconSpec(
      id: AzadiIconId.settings,
      slug: 'settings',
      category: AzadiIconCategory.settings,
      labelEn: 'Settings',
      labelFa: 'تنظیمات',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M10.4 2.8H13.6L14.7 5.2L16.5 6.2L19.1 6L20.7 8.8L19.2 11V13L20.7 15.2L19.1 18L16.5 17.8L14.7 18.8L13.6 21.2H10.4L9.3 18.8L7.5 17.8L4.9 18L3.3 15.2L4.8 13V11L3.3 8.8L4.9 6L7.5 6.2L9.3 5.2L10.4 2.8Z"/><circle cx="12" cy="12" r="3.1"/>',
    ),
    AzadiIconId.autoConnect: AzadiIconSpec(
      id: AzadiIconId.autoConnect,
      slug: 'auto-connect',
      category: AzadiIconCategory.settings,
      labelEn: 'Auto Connect',
      labelFa: 'اتصال خودکار',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M19.5 12A7.5 7.5 0 1 1 17.3 6.7"/><path d="M17.5 3.8V7H14.3"/><path d="M12.5 8.2L9.4 12.3H12L11.5 15.8L14.6 11.7H12L12.5 8.2Z"/>',
    ),
    AzadiIconId.starFavorite: AzadiIconSpec(
      id: AzadiIconId.starFavorite,
      slug: 'star-favorite',
      category: AzadiIconCategory.settings,
      labelEn: 'Favorite Star',
      labelFa: 'سرور منتخب',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M12 3.2L14.65 8.55L20.55 9.4L16.28 13.55L17.28 19.45L12 16.65L6.72 19.45L7.72 13.55L3.45 9.4L9.35 8.55L12 3.2Z"/>',
    ),
    AzadiIconId.lockSecure: AzadiIconSpec(
      id: AzadiIconId.lockSecure,
      slug: 'lock-secure',
      category: AzadiIconCategory.settings,
      labelEn: 'Lock Secure',
      labelFa: 'قفل و رمزنگاری',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M8 10.5V7.5A4 4 0 0 1 16 7.5V10.5"/><rect x="5" y="10.5" width="14" height="10" rx="2.6"/><path d="M12 14.2V16.8"/>',
    ),
    AzadiIconId.alertTriangle: AzadiIconSpec(
      id: AzadiIconId.alertTriangle,
      slug: 'alert-triangle',
      category: AzadiIconCategory.settings,
      labelEn: 'Alert Warning',
      labelFa: 'هشدار و خطا',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M10.45 4.35L3.35 17.2C2.72 18.35 3.55 19.75 4.9 19.75H19.1C20.45 19.75 21.28 18.35 20.65 17.2L13.55 4.35C12.88 3.15 11.12 3.15 10.45 4.35Z"/><path d="M12 9.5V13.3"/><path d="M12 16.5H12.01"/>',
    ),
    AzadiIconId.infoCircle: AzadiIconSpec(
      id: AzadiIconId.infoCircle,
      slug: 'info-circle',
      category: AzadiIconCategory.settings,
      labelEn: 'Info Circle',
      labelFa: 'اطلاعات و درباره ما',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<circle cx="12" cy="12" r="9.2"/><path d="M12 11.2V16"/><circle cx="12" cy="8" r="0.6" fill="currentColor"/>',
    ),
    AzadiIconId.bell: AzadiIconSpec(
      id: AzadiIconId.bell,
      slug: 'bell',
      category: AzadiIconCategory.settings,
      labelEn: 'Notifications',
      labelFa: 'اعلان‌ها و آپدیت',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M6.2 15.5C6.8 14.5 7 13.2 7 10.5A5 5 0 0 1 17 10.5C17 13.2 17.2 14.5 17.8 15.5C18.3 16.3 17.7 17.3 16.8 17.3H7.2C6.3 17.3 5.7 16.3 6.2 15.5Z"/><path d="M12 3.5V5.5"/><path d="M10 19.6A2.2 2.2 0 0 0 14 19.6"/>',
    ),
    AzadiIconId.themeMoon: AzadiIconSpec(
      id: AzadiIconId.themeMoon,
      slug: 'theme-moon',
      category: AzadiIconCategory.settings,
      labelEn: 'Dark Theme',
      labelFa: 'تم تیره (شب)',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M19.8 14.6A8.2 8.2 0 1 1 9.4 4.2A7.6 7.6 0 0 0 19.8 14.6Z"/>',
    ),
    AzadiIconId.themeSun: AzadiIconSpec(
      id: AzadiIconId.themeSun,
      slug: 'theme-sun',
      category: AzadiIconCategory.settings,
      labelEn: 'Light Theme',
      labelFa: 'تم روشن (مرمر)',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<circle cx="12" cy="12" r="4.2"/><path d="M12 2.6V4.8M12 19.2V21.4M2.6 12H4.8M19.2 12H21.4M5.35 5.35L6.91 6.91M17.09 17.09L18.65 18.65M18.65 5.35L17.09 6.91M6.91 17.09L5.35 18.65"/>',
    ),
    AzadiIconId.language: AzadiIconSpec(
      id: AzadiIconId.language,
      slug: 'language',
      category: AzadiIconCategory.settings,
      labelEn: 'Language',
      labelFa: 'زبان (فارسی / EN)',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M4 6.5H12.5M8.25 4.5V6.5M10.8 6.5C10.2 9.6 8.3 12.4 5 14M6.6 9.5C7.6 11 9.2 12.5 11.4 13.6"/><path d="M13.5 19.5L16.75 11.5L20 19.5M14.7 16.8H18.8"/>',
    ),

    // === 5. DONATE, PRO ACCOUNT, SUPPORT & WINDOWS (7) ===
    AzadiIconId.donateHeart: AzadiIconSpec(
      id: AzadiIconId.donateHeart,
      slug: 'donate-heart',
      category: AzadiIconCategory.growth,
      labelEn: 'Donate Heart',
      labelFa: 'حمایت مالی (Donate)',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<path d="M12 20.2C12 20.2 3.8 15.2 3.8 9.4C3.8 6.4 6.1 4.2 8.9 4.2C10.6 4.2 11.5 5 12 6C12.5 5 13.4 4.2 15.1 4.2C17.9 4.2 20.2 6.4 20.2 9.4C20.2 15.2 12 20.2 12 20.2Z"/>',
    ),
    AzadiIconId.proCrown: AzadiIconSpec(
      id: AzadiIconId.proCrown,
      slug: 'pro-crown',
      category: AzadiIconCategory.growth,
      labelEn: 'Pro Crown',
      labelFa: 'نسخه حرفه‌ای (Pro)',
      brandDna: true,
      rtlMirror: false,
      svgBody:
          '<path d="M3.5 17.2L5 7.6L9.4 11.2L12 5.8L14.6 11.2L19 7.6L20.5 17.2C20.6 18 20 18.7 19.2 18.7H4.8C4 18.7 3.4 18 3.5 17.2Z"/>',
    ),
    AzadiIconId.userAccount: AzadiIconSpec(
      id: AzadiIconId.userAccount,
      slug: 'user-account',
      category: AzadiIconCategory.growth,
      labelEn: 'Account',
      labelFa: 'حساب کاربری',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<circle cx="12" cy="8" r="3.6"/><path d="M4.8 19.8C5.4 16.3 8.3 14.2 12 14.2C15.7 14.2 18.6 16.3 19.2 19.8"/>',
    ),
    AzadiIconId.logout: AzadiIconSpec(
      id: AzadiIconId.logout,
      slug: 'logout',
      category: AzadiIconCategory.growth,
      labelEn: 'Sign Out',
      labelFa: 'خروج از حساب',
      brandDna: false,
      rtlMirror: true,
      svgBody:
          '<path d="M10 4H6.2C5 4 4 5 4 6.2V17.8C4 19 5 20 6.2 20H10"/><path d="M14.5 8L19.5 12L14.5 16"/><path d="M19.5 12H9.5"/>',
    ),
    AzadiIconId.supportChat: AzadiIconSpec(
      id: AzadiIconId.supportChat,
      slug: 'support-chat',
      category: AzadiIconCategory.growth,
      labelEn: 'Support Chat',
      labelFa: 'پشتیبانی و گزارش',
      brandDna: false,
      rtlMirror: true,
      svgBody:
          '<path d="M4.5 19.5L5.6 15.6C4.6 14.4 4 12.9 4 11.2C4 7.1 7.6 4 12 4C16.4 4 20 7.1 20 11.2C20 15.3 16.4 18.4 12 18.4C10.5 18.4 9.1 18 7.9 17.4L4.5 19.5Z"/><path d="M8.8 11.2H8.81M12 11.2H12.01M15.2 11.2H15.21"/>',
    ),
    AzadiIconId.shareReferral: AzadiIconSpec(
      id: AzadiIconId.shareReferral,
      slug: 'share-referral',
      category: AzadiIconCategory.growth,
      labelEn: 'Share & Invite',
      labelFa: 'معرفی به دوستان',
      brandDna: false,
      rtlMirror: true,
      svgBody:
          '<circle cx="6.2" cy="12" r="2.4"/><circle cx="17.6" cy="6" r="2.4"/><circle cx="17.6" cy="18" r="2.4"/><path d="M8.32 10.88L15.48 7.12"/><path d="M8.32 13.12L15.48 16.88"/>',
    ),
    AzadiIconId.trayWindow: AzadiIconSpec(
      id: AzadiIconId.trayWindow,
      slug: 'tray-window',
      category: AzadiIconCategory.growth,
      labelEn: 'Tray Popover',
      labelFa: 'نمای کوچک ویندوز',
      brandDna: false,
      rtlMirror: false,
      svgBody:
          '<rect x="3" y="4.5" width="18" height="15" rx="3"/><rect x="11.5" y="10.8" width="6.5" height="5.7" rx="1.4"/>',
    ),
  };

  static List<AzadiIconSpec> get all => registry.values.toList(growable: false);

  static AzadiIconSpec byId(AzadiIconId id) => registry[id]!;
}
