// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Persian (`fa`).
class AppLocalizationsFa extends AppLocalizations {
  AppLocalizationsFa([String locale = 'fa']) : super(locale);

  @override
  String get appTitle => 'Azadi VPN';

  @override
  String get primaryTagline => 'دروازه‌ای به آزادی دیجیتال';

  @override
  String get statusBadge => 'بدون ثبت لاگ • متن‌باز';

  @override
  String get milestoneBadge => 'فاز ۵ — کنترل از راه دور و آنالیتیکس Zero-IP';

  @override
  String get navHome => 'خانه';

  @override
  String get navSettings => 'تنظیمات';

  @override
  String get connectLabel => 'اتصال';

  @override
  String get disconnectedStatus => 'غیرمتصل';

  @override
  String get unifiedExperienceHint =>
      'تجربه اتصال یکپارچه و ساده (هسته VPN در M3 و M4 اضافه می‌شود)';

  @override
  String get vpnIdleChip => 'آماده اتصال';

  @override
  String get vpnIdleHeading => 'برای اتصال روی برج آزادی کلیک کنید';

  @override
  String get vpnIdleSub => 'اتصال شما هنوز رمزنگاری نشده است';

  @override
  String get vpnConnectingChip => 'در حال اتصال...';

  @override
  String get vpnConnectingHeading => 'در حال ایجاد تونل امن...';

  @override
  String get vpnConnectingSub => 'دست‌دهی Aether MASQUE • برای لغو کلیک کنید';

  @override
  String get vpnConnectedChip => 'متصل و امن';

  @override
  String get vpnConnectedHeading => 'اتصال امن برقرار است';

  @override
  String get vpnErrorChip => 'خطا در اتصال';

  @override
  String get vpnErrorHeading => 'اتصال برقرار نشد';

  @override
  String get vpnErrorHandshakeTimeout =>
      'سرور پاسخ نداد — برای تلاش مجدد کلیک کنید';

  @override
  String get vpnErrorGlobalNodeUnavailable =>
      'نود Global به‌زودی فعال می‌شود — لطفاً فعلاً از حالت Turbo استفاده کنید.';

  @override
  String get vpnErrorCoreUnavailable =>
      'هسته بومی VPN در Milestone 3/4 متصل می‌شود';

  @override
  String get vpnErrorNetworkUnavailable =>
      'دسترسی شبکه برقرار نیست — دوباره تلاش کنید';

  @override
  String get vpnErrorPermissionDenied =>
      'مجوز VPN صادر نشد — برای تأیید دوباره کلیک کنید';

  @override
  String get vpnErrorDisclosureDeclined =>
      'برای برقراری اتصال باید اعلان حریم خصوصی VPN را تأیید کنید';

  @override
  String get vpnReconnectingChip => 'در حال اتصال مجدد...';

  @override
  String get vpnDisclosureTitle => 'شفافیت حریم خصوصی و مجوز VPN';

  @override
  String get vpnDisclosureBody =>
      'Azadi VPN از سرویس رسمی VpnService اندروید فقط برای ایجاد یک تونل رمزنگاری‌شده جهت دسترسی به اینترنت آزاد استفاده می‌کند. ما هرگز تاریخچه مرور، درخواست‌های DNS یا آی‌پی‌های مقصد شما را ثبت نمی‌کنیم و ترافیک هیچ برنامهٔ دیگری را رهگیری یا دستکاری نمی‌کنیم.';

  @override
  String get vpnDisclosureAccept => 'تأیید و ادامه';

  @override
  String get vpnDisclosureDecline => 'فعلاً نه';

  @override
  String get vpnRoutingSectionTitle => 'مسیریابی هوشمند و حفاظت سیستمی';

  @override
  String get smartRouteTitle => 'مسیریابی هوشمند';

  @override
  String get smartRouteSubtitle =>
      'عبور مستقیم ترافیک شبکه محلی (LAN) و سرویس‌های داخلی بدون عبور از تونل';

  @override
  String get androidKillSwitchTitle => 'اتصال همیشگی و کیل سوئیچ';

  @override
  String get androidKillSwitchSubtitle =>
      'باز کردن تنظیمات VPN اندروید برای فعال‌سازی Always-on VPN و مسدودسازی ترافیک بدون VPN';

  @override
  String get openSystemVpnSettings => 'باز کردن تنظیمات VPN اندروید';

  @override
  String get windowsConnectionModeTitle => 'حالت اتصال در ویندوز';

  @override
  String get windowsConnectionModeSubtitle =>
      'حالت TUN کل ترافیک سیستم را هدایت می‌کند؛ حالت‌های Proxy بدون دسترسی ادمین کار می‌کنند';

  @override
  String get windowsModeTun => 'TUN (پیش‌فرض)';

  @override
  String get windowsModeSystemProxy => 'System Proxy';

  @override
  String get windowsModeLocalProxy => 'Local Proxy (:10808)';

  @override
  String get windowsServiceTitle => 'سرویس پس‌زمینه تونل';

  @override
  String get windowsServiceInstalled => 'نصب‌شده (بدون پنجره UAC روزانه)';

  @override
  String get windowsServiceNotInstalled =>
      'نصب‌نشده (نیاز به تأیید ادمین هنگام شروع TUN یا نصب یک‌باره)';

  @override
  String get windowsServiceInstallBtn => 'نصب یک‌بار سرویس';

  @override
  String get windowsServiceUninstallBtn => 'حذف سرویس';

  @override
  String get launchOnStartupTitle => 'اجرا هنگام روشن شدن ویندوز';

  @override
  String get launchOnStartupSubtitle =>
      'اجرای خودکار و بی‌صدا در System Tray هنگام ورود به ویندوز';

  @override
  String get launchOnStartupOpenWindowSubtitle =>
      'باز شدن پنجره اصلی Azadi VPN روی صفحه هنگام ورود به ویندوز';

  @override
  String get launchOnStartupSilentInTray => 'شروع سایلنت در سینی سیستم';

  @override
  String get launchOnStartupOpenWindow => 'باز شدن پنجره روی صفحه';

  @override
  String get autoConnectTitle => 'اتصال خودکار هنگام باز شدن برنامه';

  @override
  String get autoConnectSubtitle =>
      'برقراری خودکار تونل رمزنگاری‌شده بلافاصله پس از اجرای Azadi VPN';

  @override
  String get killSwitchTitle => 'کیل سوئیچ';

  @override
  String get killSwitchSubtitle => 'مسدودسازی اینترنت در قطع ناگهانی';

  @override
  String get connectButtonConnectSemantic => 'اتصال به Azadi VPN';

  @override
  String get connectButtonCancelSemantic => 'لغو فرایند اتصال VPN';

  @override
  String get connectButtonDisconnectSemantic => 'قطع اتصال Azadi VPN';

  @override
  String get splashBootAnd0 => 'آماده‌سازی هسته امن...';

  @override
  String get splashBootAnd1 => 'بارگذاری مسیرهای هوشمند...';

  @override
  String get splashBootAnd2 => 'آماده اتصال';

  @override
  String get splashBootWin0 => 'راه‌اندازی سرویس هسته شبکه...';

  @override
  String get splashBootWin1 => 'بررسی رابط TUN ویندوز...';

  @override
  String get splashBootWin2 => 'آماده اتصال امن';

  @override
  String get splashSectionTitle => 'صفحه شروع (Splash Screen)';

  @override
  String get skipSplashTitle => 'رد کردن صفحه شروع (Skip Splash)';

  @override
  String get skipSplashSubtitle =>
      'ورود مستقیم به صفحه خانه بدون نمایش انیمیشن ۱.۷ ثانیه‌ای';

  @override
  String get windowsSplashModeTitle => 'حالت نمایش Splash در ویندوز';

  @override
  String get windowsSplashInWindow => 'بوت داخل پنجره کامل (1140×740)';

  @override
  String get windowsSplashFloatingCard => 'کارت شناور فشرده (460×312)';

  @override
  String get debugControlsTitle => 'کنترلر دیباگ M2 (تست ۴ حالت و Splash)';

  @override
  String get debugStateIdle => 'خنثی';

  @override
  String get debugStateConnecting => 'در حال اتصال';

  @override
  String get debugStateConnected => 'متصل شد';

  @override
  String get debugStateError => 'خطا';

  @override
  String get debugSimulateConnect => 'شبیه‌سازی اتصال';

  @override
  String get debugSimulateError => 'شبیه‌سازی خطا';

  @override
  String get debugReplaySplash => 'پخش مجدد Splash (1.7s)';

  @override
  String get themeSectionTitle => 'ظاهر و تم رنگ';

  @override
  String get themeModeLabel => 'تم رابط کاربری';

  @override
  String get themeDark => 'تیره (سرمه‌ای شب)';

  @override
  String get themeLight => 'روشن (مرمر جوشقان)';

  @override
  String get languageSectionTitle => 'زبان و تایپوگرافی';

  @override
  String get languageLabel => 'زبان برنامه';

  @override
  String get languageSystem => 'سیستم';

  @override
  String get languageEnglish => 'English';

  @override
  String get languagePersian => 'فارسی';

  @override
  String get audioSectionTitle => 'هویت صوتی و افکت‌های صدا';

  @override
  String get audioConnectionAlertsTitle => 'افکت صوتی وضعیت اتصال و اعلان‌ها';

  @override
  String get audioConnectionAlertsSubtitle =>
      'پخش صدای اتصال، قطع اتصال، خطا و اعلان‌ها بدون قطع موزیک';

  @override
  String get audioSplashChimeTitle => 'صدای شروع برنامه (Splash Screen)';

  @override
  String get audioSplashChimeSubtitle =>
      'پخش نوای طلوع دروازه هنگام باز شدن برنامه';

  @override
  String get audioTactileClicksTitle => 'صدای لمسی دکمه‌ها و سوییچ‌ها';

  @override
  String get audioTactileClicksSubtitle => 'تیک بسیار لطیف هنگام تغییر تنظیمات';

  @override
  String get audioPreviewTitle => 'پیش‌شنیدن ۶ افکت صوتی رسمی';

  @override
  String get soundSplash => 'طلوع (Splash)';

  @override
  String get soundConnected => 'متصل شد';

  @override
  String get soundDisconnected => 'قطع اتصال';

  @override
  String get soundError => 'خطا';

  @override
  String get soundNotification => 'اعلان';

  @override
  String get soundTap => 'کلیک';

  @override
  String get iconKitPreviewTitle =>
      'کیت ۴۸ آیکون اختصاصی (Pure Technical Monoline)';

  @override
  String get iconKitCountSubtitle =>
      '۴۸ آیکون برداری اختصاصی • بدون استفاده از پک آیکون متفرقه';

  @override
  String get typographyCheckTitle => 'تأیید تمایز وزن‌های تایپوگرافی';

  @override
  String get typographyRegularSample =>
      'وزن عادی (Regular 400): دروازه‌ای به آزادی دیجیتال';

  @override
  String get typographyBoldSample =>
      'وزن ضخیم (Bold 700): دروازه‌ای به آزادی دیجیتال';

  @override
  String get typographyTimerSample => '01:42:18 • 48 ms';

  @override
  String get dismissLabel => 'بستن';

  @override
  String get learnMoreLabel => 'اطلاعات بیشتر';

  @override
  String get sponsoredBadge => 'حامی پروژه';

  @override
  String get muteLabel => 'قطع صدا';

  @override
  String get unmuteLabel => 'پخش صدا';

  @override
  String get skipAdLabel => 'رد کردن';

  @override
  String skipAdCountdown(int seconds) {
    return 'رد کردن تا $seconds ثانیه';
  }

  @override
  String get forcedUpdateTitle => 'نیاز به بروزرسانی ضروری';

  @override
  String forcedUpdateBody(String current, String requiredVersion) {
    return 'نسخهٔ $current دیگر پشتیبانی نمی‌شود. برای ادامهٔ ایمن در Azadi VPN، لطفاً به نسخهٔ $requiredVersion یا بالاتر ارتقا دهید.';
  }

  @override
  String optionalUpdateTitle(String version) {
    return 'نسخهٔ جدید در دسترس است ($version)';
  }

  @override
  String get updateNowButton => 'بروزرسانی همین حالا';

  @override
  String get updatingLabel => 'در حال دریافت...';

  @override
  String get donateButtonLabel => 'حمایت مالی از Azadi VPN (Donate)';

  @override
  String get diagnosticsSectionTitle =>
      'حریم خصوصی، پیکربندی امضاشده و لینک‌ها';

  @override
  String get anonymousDiagnosticsTitle =>
      'عیب‌یابی کاملاً ناشناس (Anonymous Diagnostics)';

  @override
  String get anonymousDiagnosticsSubtitle =>
      'ارسال آمار بدون IP و گزارش خطای پاک‌سازی‌شده بدون نام کاربری یا دامنه';

  @override
  String get remoteConfigStatusTitle => 'تنظیمات از راه دور امضاشده';

  @override
  String get remoteConfigRefreshButton => 'بروزرسانی اکنون';

  @override
  String get remoteConfigSourceDefault => 'پیش‌فرض امن داخلی';

  @override
  String get remoteConfigSourceCache => 'کش محلی تأییدشده (Ed25519)';

  @override
  String get remoteConfigSourceRemote => 'پیکربندی زندهٔ تأییدشده (Ed25519)';

  @override
  String get officialLinksTitle => 'لینک‌های رسمی';

  @override
  String get supportLinkLabel => 'پشتیبانی';

  @override
  String get privacyPolicyLinkLabel => 'حریم خصوصی';

  @override
  String get websiteLinkLabel => 'وب‌سایت رسمی';

  @override
  String get closeButtonBehaviorTitle => 'رفتار دکمه بستن (×)';

  @override
  String get closeButtonBehaviorSubtitle =>
      'عملکرد هنگام کلیک روی دکمه بستن پنجره';

  @override
  String get closeBehaviorAskEveryTime => 'هر بار بپرس';

  @override
  String get closeBehaviorMinimizeToTray => 'انتقال به سینی';

  @override
  String get closeBehaviorQuitCompletely => 'خروج کامل';

  @override
  String get closeConfirmTitle => 'بستن آزادی وی‌پی‌ان؟';

  @override
  String get closeConfirmKeepOpenTooltip => 'انصراف و باز ماندن پنجره';

  @override
  String get closeConfirmTunnelIs => 'تونل';

  @override
  String get closeConfirmStatusProtected => 'محافظت‌شده';

  @override
  String get closeConfirmStatusConnecting => 'در حال اتصال...';

  @override
  String get closeConfirmStatusDisconnected => 'غیرمتصل';

  @override
  String get closeConfirmStatusError => 'خطای اتصال';

  @override
  String get closeConfirmTrayTitle => 'انتقال به سینی سیستم';

  @override
  String get closeConfirmRecommendedBadge => 'پیشنهادی';

  @override
  String get closeConfirmTraySubtitle =>
      'پنجره بسته شود اما اتصال وی‌پی‌ان در پس‌زمینه فعال بماند.';

  @override
  String get closeConfirmQuitTitle => 'خروج کامل از برنامه';

  @override
  String get closeConfirmQuitSubtitle =>
      'تونل فعال قطع شود و برنامه از سینی سیستم نیز به صورت کامل بسته شود.';

  @override
  String get closeConfirmRememberLabel =>
      'انتخابم را به خاطر بسپار و دیگر نپرس';

  @override
  String get closeConfirmRememberHint =>
      'همیشه از تنظیمات ← عمومی قابل تغییر است.';

  @override
  String get closeConfirmCancelButton => 'انصراف';

  @override
  String get closeConfirmActionMinimize => 'انتقال به سینی';

  @override
  String get closeConfirmActionQuit => 'خروج کامل';

  @override
  String get routeModeLabel => 'حالت اتصال';

  @override
  String get routeAutoDirect => 'Aether (مستقیم)';

  @override
  String get aetherProtocolLabel => 'پروتکل Aether';

  @override
  String get protocolMasqueAuto => 'Auto';

  @override
  String get protocolMasqueH3 => 'MASQUE H3';

  @override
  String get protocolMasqueH2 => 'MASQUE H2';

  @override
  String get protocolGool => 'Gool';

  @override
  String get protocolMim => 'MiM';

  @override
  String get protocolWireguard => 'WireGuard';

  @override
  String get countrySelectorLabel => 'موقعیت خروجی';

  @override
  String get countryAutoSmart => 'خودکار / هوشمند';

  @override
  String get antiCensorshipSectionTitle => 'تنظیمات پیشرفته ضدسانسور';

  @override
  String get dpiNoiseTitle => 'پروفایل نویز DPI';

  @override
  String get dpiNoiseSubtitle => 'سطح مبهم‌سازی بسته‌ها (--noize)';

  @override
  String get scanProfileTitle => 'پروفایل اسکن گیت‌وی';

  @override
  String get scanProfileSubtitle =>
      'حالت Turbo سریع‌ترین اتصال را برقرار می‌کند';

  @override
  String get tlsFragmentTitle => 'تکه‌تکه‌سازی TLS';

  @override
  String get tlsFragmentSubtitle =>
      'تکه‌سازی ClientHello برای عبور از فیلتر SNI';

  @override
  String get tlsFragmentSizeLabel => 'اندازه تکه (بایت)';

  @override
  String get tlsFragmentDelayLabel => 'تاخیر (ms)';

  @override
  String get echTitle => 'رمزنگاری ClientHello (ECH)';

  @override
  String get echSubtitle => 'مخفی‌سازی SNI با --ech auto و ECH GREASE';

  @override
  String get ipPriorityTitle => 'اولویت نسخه IP';

  @override
  String get ipPrioritySubtitle => 'فقط IPv4 (-4)، دوپشته‌ای یا فقط IPv6 (-6)';

  @override
  String get customMtuTitle => 'MTU سفارشی TUN';

  @override
  String get customMtuSubtitle => 'اندازه بسته رابط Wintun (۱۲۰۰ تا ۱۵۰۰)';

  @override
  String get upstreamProxyTitle => 'پروکسی بالادستی (Chain)';

  @override
  String get upstreamProxyHint =>
      'اختیاری: socks5://127.0.0.1:1080 یا http://...';

  @override
  String get rescanGatewayTooltip => 'اسکن مجدد گیت‌وی';

  @override
  String get rescanGatewayProgress => 'در حال اسکن گیت‌وی جدید...';

  @override
  String get smartReconnectStatus => 'در حال اتصال مجدد هوشمند...';

  @override
  String get freePlanSectionTitle => 'پلن رایگان';

  @override
  String get freePlanSmartTitle => 'اتصال هوشمند';

  @override
  String get homePlanSmartTitle => 'اتصال هوشمند';

  @override
  String get freePlanSmartBadge => 'پیشنهادی';

  @override
  String get freePlanSmartSubtitle => 'سریع‌ترین مسیر خودکار';

  @override
  String get freePlanTurboTitle => 'WARP';

  @override
  String get homePlanTurboTitle => 'WARP';

  @override
  String get freePlanTurboBadge => 'نامحدود';

  @override
  String get freePlanTurboSubtitle => 'نامحدود • بدون محدودیت سرعت';

  @override
  String get freePlanGlobalTitle => 'Global';

  @override
  String get homePlanGlobalTitle => 'Global';

  @override
  String get freePlanGlobalBadge => 'توزیع خودکار';

  @override
  String get freePlanGlobalSubtitle => 'ضدتحریم • توزیع بار خودکار';

  @override
  String get warpStageScanning => 'WARP در حال یافتن بهترین مسیر است...';

  @override
  String get warpStageQuickReconnect => 'اتصال سریع WARP (حدود ۳ ثانیه)...';

  @override
  String get serversHeaderTitle => 'سرورها';

  @override
  String get serversTabAll => 'همه';

  @override
  String get serversTabFavorites => 'علاقه‌مندی';

  @override
  String get serversTabFree => 'رایگان';

  @override
  String get serversTabPro => 'پرو';

  @override
  String get serversSearchHint => 'جست‌وجوی کشور یا شهر...';

  @override
  String get serversTestPingButton => 'تست پینگ';

  @override
  String get serversTestingPingButton => 'در حال سنجش...';

  @override
  String get serversFreeSummary =>
      '۳ حالت رایگان • اتصال هوشمند، WARP و Global';

  @override
  String serversProSummary(int count) {
    return '$count کشور پرو • به‌زودی در فاز ۲';
  }

  @override
  String serversAllSummary(int count) {
    return '۳ حالت رایگان • $count کشور پرو (به‌زودی)';
  }

  @override
  String get proTeaserTitle => 'باز کردن امکانات پرو';

  @override
  String get proTeaserSubtitle =>
      'انتخاب دستی کشور، آی‌پی اختصاصی تمیز و حداکثر سرعت.';

  @override
  String get proTeaserButton => 'ارتقا به پرو';

  @override
  String get serversEmptyFreeSearch => 'حالت رایگانی مطابق جستجو یافت نشد.';

  @override
  String get serversEmptyAllSearch => 'سروری با این مشخصات یافت نشد.';

  @override
  String get serversFavoritesEmptyTitle => 'هنوز سروری در علاقه‌مندی‌ها نیست';

  @override
  String get serversFavoritesEmptySubtitle =>
      'ستاره‌دار کردن نودهای اختصاصی کشورها در فاز ۲ (پرو) فعال می‌شود. برای اتصال رایگان از تب رایگان استفاده کنید.';

  @override
  String get serversViewFreeModesButton => 'مشاهده حالت‌های رایگان';

  @override
  String get proLocationsSectionTitle => 'کشورهای Pro';

  @override
  String get proComingSoonBadge => 'به‌زودی';

  @override
  String get proBadge => 'Pro';

  @override
  String get proLocationsSubtitle =>
      'انتخاب دستی کشور، IP تمیز و اختصاصی، سرعت حداکثری و حذف تبلیغات در پلن Pro ارائه خواهد شد.';

  @override
  String proComingSoonNotice(String country) {
    return 'لوکیشن $country (Pro) به‌زودی فعال می‌شود — اتصال فعلی شما بدون تغییر باقی ماند.';
  }

  @override
  String get reportIssueTitle => 'گزارش مشکل';

  @override
  String get reportIssueSubtitle =>
      'ارسال پیام به پشتیبانی با لاگ پاک‌سازی‌شده و بدون ثبت IP';

  @override
  String get reportIssueCategoryLabel => 'دسته‌بندی مشکل';

  @override
  String get reportIssueMessageLabel => 'شرح مشکل';

  @override
  String get reportIssueMessageHint =>
      'توضیح دهید چه اتفاقی افتاد (۱۰ تا ۱۰۰۰ کاراکتر)';

  @override
  String get reportIssueContactLabel => 'راه ارتباطی (اختیاری)';

  @override
  String get reportIssueContactHint =>
      'ایمیل یا آیدی تلگرام @handle برای دریافت پاسخ (اختیاری)';

  @override
  String get reportIssueAttachLogsTitle =>
      'ضمیمه لاگ پاک‌سازی‌شده (بدون IP و دامنه)';

  @override
  String get reportIssueSubmitButton => 'ارسال گزارش';

  @override
  String get reportIssueSending => 'در حال ارسال...';

  @override
  String get reportIssueSuccessMessage =>
      'ممنون! گزارش شما با حفظ کامل حریم خصوصی ارسال شد.';

  @override
  String get splitTunnelingTitle => 'تونل تقسیم‌شده (Split Tunneling)';

  @override
  String get splitTunnelingSubtitle =>
      'انتخاب کنید کدام برنامه‌ها، دامنه‌ها یا آی‌پی‌ها بدون VPN یا با VPN متصل شوند';

  @override
  String get splitTunnelingOff => 'خاموش';

  @override
  String get splitTunnelingEnableLabel => 'فعال‌سازی تونل تقسیم‌شده';

  @override
  String get splitTunnelingStatusActive => 'فعال';

  @override
  String get splitTunnelingStatusPaused => 'متوقف';

  @override
  String get splitTunnelingHintActive =>
      'قوانین زیر بلافاصله هنگام اتصال اعمال می‌شوند.';

  @override
  String get splitTunnelingHintPaused =>
      'برای فعال‌سازی این قوانین، تونل تقسیم‌شده را روشن کنید.';

  @override
  String get splitTunnelingModeBypass => 'دور زدن انتخاب‌شده‌ها';

  @override
  String get splitTunnelingModeBypassDesc => 'اتصال مستقیم بدون VPN';

  @override
  String get splitTunnelingModeOnly => 'فقط انتخاب‌شده‌ها';

  @override
  String get splitTunnelingModeOnlyDesc => 'فقط موارد انتخابی از VPN عبور کنند';

  @override
  String get splitTunnelingProxyNote =>
      'تفکیک برنامه‌ها (Per-App) مخصوص حالت TUN است. قوانین دامنه و IP در همه حالت‌ها کار می‌کنند.';

  @override
  String get splitTunnelingTabApps => 'برنامه‌ها';

  @override
  String get splitTunnelingTabDomainsIps => 'دامنه‌ها و آی‌پی‌ها';

  @override
  String get splitTunnelingClearSelected => 'پاک کردن انتخاب‌ها';

  @override
  String get splitTunnelingSearchAppsHint =>
      'جستجوی برنامه‌های نصب‌شده یا در حال اجرا...';

  @override
  String get splitTunnelingAddExeButton => 'افزودن فایل';

  @override
  String get splitTunnelingBrowseExeButton => 'انتخاب فایل...';

  @override
  String get splitTunnelingEnterExeHint => 'مثلاً chrome.exe';

  @override
  String get splitTunnelingInvalidExe =>
      'یک نام فایل معتبر با پسوند .exe (بدون مسیر و فاصله) وارد کنید.';

  @override
  String splitTunnelingShowServicesCount(int count) {
    return 'نمایش سرویس‌های پس‌زمینه ($count)';
  }

  @override
  String get splitTunnelingPinnedNote =>
      'برنامه‌های انتخاب‌شده در بالا ثابت می‌مانند';

  @override
  String get splitTunnelingBadgeCustom => 'دستی';

  @override
  String get splitTunnelingBadgeService => 'سرویس';

  @override
  String get splitTunnelingRunningBadge => 'در حال اجرا';

  @override
  String get splitTunnelingInstalledBadge => 'نصب‌شده';

  @override
  String get splitTunnelingNoAppsFound =>
      'برنامه‌ای مطابق جستجو پیدا نشد. از افزودن فایل برای وارد کردن دستی استفاده کنید.';

  @override
  String get splitTunnelingExcludeLanTitle => 'استثنا کردن شبکه محلی (LAN)';

  @override
  String get splitTunnelingDomainIpHint =>
      'مثلاً *.local، 192.168.1.0/24 یا example.com';

  @override
  String get splitTunnelingAddRuleButton => 'افزودن قانون';

  @override
  String get splitTunnelingInvalidDomainOrIp =>
      'یک دامنه معتبر (example.com / .ir) یا IPv4 / CIDR وارد کنید.';

  @override
  String get splitTunnelingNoDomainIpRules =>
      'هنوز قانون دامنه یا آی‌پی اضافه نشده است.';

  @override
  String get splitTunnelingRuleTypeDomain => 'دامنه';

  @override
  String get splitTunnelingRuleTypeIp => 'آی‌پی / CIDR';

  @override
  String get splitTunnelingFooterPaused =>
      'متوقف • قوانین تا زمان فعال‌سازی اعمال نمی‌شوند';

  @override
  String get splitTunnelingFooterModeBypass => 'حالت دور زدن';

  @override
  String get splitTunnelingFooterModeOnly => 'حالت فقط انتخاب‌شده‌ها';

  @override
  String splitTunnelingFooterSummary(String mode, int apps, int rules) {
    return '$mode • $apps برنامه، $rules قانون';
  }

  @override
  String get splitTunnelingSaveButton => 'ذخیره تغییرات';

  @override
  String get splitTunnelingCancelButton => 'انصراف';

  @override
  String splitTunnelingCountApps(int count) {
    return '$count برنامه';
  }

  @override
  String splitTunnelingCountDomains(int count) {
    return '$count دامنه';
  }

  @override
  String splitTunnelingCountIps(int count) {
    return '$count IP';
  }

  @override
  String get serversUpdatedToastDisconnected => 'سرورها به‌روزرسانی شدند';

  @override
  String get serversUpdatedToastConnected =>
      'سرورها به‌روزرسانی شدند — برای اعمال، یک بار قطع و وصل کنید';

  @override
  String supportEmailCopiedMessage(String email) {
    return 'ایمیل پشتیبانی کپی شد: $email';
  }

  @override
  String get supportEmailCopyLabel => 'کپی ایمیل';

  @override
  String get licenseLinkLabel => 'مجوز انتشار (AGPL-3.0)';

  @override
  String get quickSettingsTileTitle => 'کاشی تنظیمات سریع';

  @override
  String get quickSettingsTileSubtitle =>
      'اتصال و قطع مستقیم از پنل تنظیمات سریع گوشی';

  @override
  String get quickSettingsTileAddedBadge => 'اضافه‌شده';

  @override
  String get quickSettingsTileAddAction => 'افزودن';

  @override
  String get quickSettingsTilePromptTitle => 'افزودن به تنظیمات سریع؟';

  @override
  String get quickSettingsTilePromptBody =>
      'بدون باز کردن برنامه، مستقیماً از پنل تنظیمات سریع گوشی به VPN متصل شوید یا آن را قطع کنید.';

  @override
  String get quickSettingsTilePromptAccept => 'افزودن';

  @override
  String get quickSettingsTilePromptLater => 'فعلاً نه';

  @override
  String get quickSettingsTileAddedSuccess =>
      'آیکون Azadi VPN به پنل تنظیمات سریع اضافه شد';

  @override
  String get quickSettingsTileAlreadyAdded =>
      'آیکون Azadi VPN از قبل در تنظیمات سریع قرار دارد';

  @override
  String get quickSettingsTileManualTitle => 'افزودن از تنظیمات سریع';

  @override
  String get quickSettingsTileManualBody =>
      'دو بار از بالای صفحه به پایین بکشید، روی آیکون ویرایش (مداد) بزنید و کاشی «Azadi VPN» را به بخش کاشی‌های فعال بکشید.';

  @override
  String get quickSettingsTileManualGotIt => 'متوجه شدم';
}
