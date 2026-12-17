import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/constants/brand_constants.dart';
import '../../core/constants/endpoint_constants.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/remote_config/update_service.dart';
import '../../core/telemetry/in_memory_log_store.dart';
import '../../core/telemetry/zero_pii_diagnostic_report.dart';
import '../../core/vpn/vpn_controller.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_tower_painter.dart';
import '../shared/azadi_ui_primitives.dart';
import '../theme/azadi_colors.dart';
import '../widgets/remote/azadi_in_app_toast.dart';
import '../widgets/remote/support_report_dialog.dart';

/// Desktop About screen matching `assets/ui-layouts/windows/*/azadi_vpn_about_desktop_*`
/// with locked Stage 1 metadata (`sing-box + Aether 2.5.0`, `AGPL-3.0`, real
/// version `v1.0.0`, live inline update/diagnostics states, official links,
/// and open-source credits).
class DesktopAboutScreen extends ConsumerStatefulWidget {
  const DesktopAboutScreen({super.key});

  @override
  ConsumerState<DesktopAboutScreen> createState() => _DesktopAboutScreenState();
}

enum _AboutUpdateVisualState {
  idle,
  checking,
  upToDateFeedback,
  updateAvailable,
  error,
}

class _DesktopAboutScreenState extends ConsumerState<DesktopAboutScreen> {
  bool _isCheckingUpdate = false;
  bool _isApplyingUpdate = false;
  bool _hasUpdateError = false;
  bool _showUpToDateFeedback = false;
  bool _diagnosticsCopied = false;
  bool _supportEmailCopied = false;

  Timer? _upToDateTimer;
  Timer? _copiedTimer;
  Timer? _supportCopiedTimer;

  @override
  void dispose() {
    _upToDateTimer?.cancel();
    _copiedTimer?.cancel();
    _supportCopiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleCheckOrUpdate(
    AppUpdateEvaluation eval,
    bool isFa,
  ) async {
    if (_isCheckingUpdate || _isApplyingUpdate) return;
    if (!_hasUpdateError && eval.level != UpdateGateLevel.upToDate) {
      await _runApplyUpdate(eval, isFa);
      return;
    }

    _upToDateTimer?.cancel();
    setState(() {
      _isCheckingUpdate = true;
      _hasUpdateError = false;
      _showUpToDateFeedback = false;
    });

    final ok = await ref.read(remoteConfigProvider.notifier).refresh();
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _isCheckingUpdate = false;
        _hasUpdateError = true;
      });
      return;
    }

    final nextEval = ref.read(appUpdateEvaluationProvider);
    final upToDate = nextEval.level == UpdateGateLevel.upToDate;
    setState(() {
      _isCheckingUpdate = false;
      _hasUpdateError = false;
      _showUpToDateFeedback = upToDate;
    });

    if (upToDate) {
      _upToDateTimer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted) {
          setState(() => _showUpToDateFeedback = false);
        }
      });
    }
  }

  Future<void> _runApplyUpdate(AppUpdateEvaluation eval, bool isFa) async {
    if (_isApplyingUpdate) return;
    setState(() => _isApplyingUpdate = true);
    try {
      final updateService = ref.read(updateServiceProvider);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await updateService.performAndroidUpdate(evaluation: eval);
      } else {
        final res = await updateService.downloadVerifyAndRunWindowsUpdate(
          windowsInfo: eval.platformInfo,
        );
        if (!mounted) return;
        if (!res.ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                res.errorReason ??
                    (isFa
                        ? 'اجرای به‌روزرسانی ناموفق بود.'
                        : 'Unable to start update.'),
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isApplyingUpdate = false);
      }
    }
  }

  Future<void> _handleCopyDiagnostics(String statusName) async {
    final settings = ref.read(settingsProvider);
    final vpnState = ref.read(vpnControllerProvider);
    final logs = ref.read(inMemoryLogStoreProvider).entries;
    final netType = await DiagnosticNetworkType.detect();
    final bundle = DiagnosticReportBuilder.build(
      settings: settings,
      vpnState: vpnState,
      logEntries: logs,
      networkType: netType,
    );
    await Clipboard.setData(ClipboardData(text: bundle.formatPlainText()));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _diagnosticsCopied = true);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _diagnosticsCopied = false);
      }
    });
  }

  void _markSupportEmailCopied(AppLocalizations l10n) {
    _supportCopiedTimer?.cancel();
    if (mounted) {
      setState(() => _supportEmailCopied = true);
      showAzadiFeedbackSnackBar(
        context,
        message: l10n.supportEmailCopiedMessage(EndpointConstants.supportEmail),
        iconId: AzadiIconId.check,
      );
    }
    _supportCopiedTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) {
        setState(() => _supportEmailCopied = false);
      }
    });
  }

  Future<void> _handleContactSupport(AppLocalizations l10n) async {
    final launched = await launchSupportEmail(
      email: EndpointConstants.supportEmail,
      launcher: ref.read(externalUrlLauncherProvider),
    );
    if (!mounted) return;
    if (!launched) {
      _markSupportEmailCopied(l10n);
    }
  }

  Future<void> _handleCopySupportEmail(AppLocalizations l10n) async {
    await Clipboard.setData(
      const ClipboardData(text: EndpointConstants.supportEmail),
    );
    if (!mounted) return;
    _markSupportEmailCopied(l10n);
  }

  _AboutUpdateVisualState _resolveVisualState(AppUpdateEvaluation eval) {
    if (_isCheckingUpdate) return _AboutUpdateVisualState.checking;
    if (_hasUpdateError) return _AboutUpdateVisualState.error;
    if (eval.level != UpdateGateLevel.upToDate) {
      return _AboutUpdateVisualState.updateAvailable;
    }
    if (_showUpToDateFeedback) return _AboutUpdateVisualState.upToDateFeedback;
    return _AboutUpdateVisualState.idle;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final updateEval = ref.watch(appUpdateEvaluationProvider);
    final vpn = ref.watch(vpnControllerProvider);
    final urlLauncher = ref.read(externalUrlLauncherProvider);

    const playCompileFlag = bool.fromEnvironment('IS_PLAY_FLAVOR');
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final hideDonateForPlay = isAndroid &&
        (playCompileFlag ||
            ref.watch(appBuildFlavorInfoProvider).maybeWhen(
                  data: (isPlay) => isPlay,
                  orElse: () => true,
                ));

    final visualState = _resolveVisualState(updateEval);
    final localizedVersionDigits = AzadiFormatters.localizeDigits(
      BrandConstants.appVersion,
      isFa: isFa,
    );
    final verLabel = isFa
        ? 'نسخه $localizedVersionDigits'
        : 'v${BrandConstants.appVersion}';
    final latestVersionDigits = AzadiFormatters.localizeDigits(
      updateEval.platformInfo.latestVersion,
      isFa: isFa,
    );

    final connectedColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);
    final connectingColor = palette.isDark
        ? AzadiColors.statusConnecting
        : const Color(0xFFB45309);
    final errorColor = palette.isDark
        ? AzadiColors.statusError
        : const Color(0xFFB91C1C);
    final versionTextColor =
        palette.isDark ? palette.accent : const Color(0xFF134E4A);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Hero Identity & Update Card
              AzadiSurfaceCard(
                padding: const EdgeInsets.all(24),
                borderColor: palette.borderStrong,
                child: Wrap(
                  spacing: 18,
                  runSpacing: 16,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const SizedBox(
                          key: Key('about_hero_logo'),
                          width: 72,
                          height: 72,
                          child: CustomPaint(
                            size: Size.square(72),
                            painter: AzadiStaticLogoPainter(),
                          ),
                        ),
                        const SizedBox(width: 16),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    isFa
                                        ? 'آزادی وی‌پی‌ان'
                                        : BrandConstants.appName,
                                    style: TextStyle(
                                      fontSize: 24,
                                      height: 32 / 24,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: isFa ? 0.0 : -0.2,
                                      color: palette.textMain,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.activeTint,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: palette.activeBorder,
                                      ),
                                    ),
                                    child: Text(
                                      verLabel,
                                      style: TextStyle(
                                        fontFamily:
                                            isFa ? null : 'JetBrains Mono',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                        color: versionTextColor,
                                      ),
                                    ),
                                  ),
                                  _UpdateStatusPill(
                                    visualState: visualState,
                                    isFa: isFa,
                                    latestVersion: updateEval
                                        .platformInfo.latestVersion,
                                    latestVersionLocalized: latestVersionDigits,
                                    connectedColor: connectedColor,
                                    connectingColor: connectingColor,
                                    errorColor: errorColor,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                isFa
                                    ? 'تونل متن‌باز و مقاوم در برابر فیلترینگ، ساخته‌شده برای دسترسی سریع، امن و بدون ردیابی.'
                                    : 'Open-source, censorship-resistant tunnel built for fast, private access without tracking.',
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 22 / 14,
                                  color: palette.textSub,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _CheckUpdatesHeaderButton(
                          visualState: visualState,
                          isApplyingUpdate: _isApplyingUpdate,
                          isFa: isFa,
                          latestVersion: updateEval.platformInfo.latestVersion,
                          latestVersionLocalized: latestVersionDigits,
                          connectedColor: connectedColor,
                          connectingColor: connectingColor,
                          errorColor: errorColor,
                          onTap: () =>
                              _handleCheckOrUpdate(updateEval, isFa),
                        ),
                        _CopyDiagnosticsHeaderButton(
                          copied: _diagnosticsCopied,
                          isFa: isFa,
                          connectedColor: connectedColor,
                          onTap: () =>
                              _handleCopyDiagnostics(vpn.status.name),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Two-Column Grid matching Stitch & Settings
              LayoutBuilder(
                builder: (context, constraints) {
                  final leftCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _AboutHeading(
                        isFa ? 'مشخصات ساخت و محیط اجرا' : 'Build & Environment',
                        isFa: isFa,
                      ),
                      AzadiSurfaceCard(
                        padding: EdgeInsets.zero,
                        borderColor: palette.borderStrong,
                        child: Column(
                          children: [
                            _SpecRow(
                              label: isFa ? 'نسخه کلاینت' : 'Client Version',
                              value: isFa
                                  ? localizedVersionDigits
                                  : 'v${BrandConstants.appVersion}',
                              forceLtrValue: !isFa,
                            ),
                            _div(palette),
                            _SpecRow(
                              label: isFa ? 'موتور هسته' : 'Core Engine',
                              value:
                                  'sing-box + Aether 2.5.0 (MASQUE & VLESS Reality)',
                              accent: true,
                            ),
                            _div(palette),
                            _SpecRow(
                              label: isFa ? 'پلتفرم و درایور' : 'Platform & Driver',
                              value: 'Windows x64 • Wintun 0.14.1',
                            ),
                            _div(palette),
                            _SpecRow(
                              label: isFa ? 'مجوز انتشار' : 'License',
                              value: 'AGPL-3.0 Open Source',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      _AboutHeading(
                        isFa ? 'حریم خصوصی و امنیت' : 'Privacy & Security',
                        isFa: isFa,
                      ),
                      AzadiSurfaceCard(
                        padding: EdgeInsets.zero,
                        borderColor: palette.borderStrong,
                        child: Column(
                          children: [
                            _GuaranteeRow(
                              title: isFa
                                  ? 'ساختار کاملاً بدون لاگ'
                                  : 'Strict Zero-Log Architecture',
                              body: isFa
                                  ? 'هیچ‌گونه تاریخچه مرور، درخواست DNS یا آدرس IP کاربر ذخیره نمی‌شود.'
                                  : 'No browsing history, DNS queries, or client IP addresses are recorded.',
                            ),
                            _div(palette),
                            _GuaranteeRow(
                              title: isFa
                                  ? 'فایل‌های اجرایی تاییدشده'
                                  : 'Verified Core Binaries',
                              body: isFa
                                  ? 'اصالت باینری‌های sing-box، Aether 2.5.0 و Wintun با SHA-256 و Ed25519 بررسی می‌شود.'
                                  : 'SHA-256 pinned sing-box, Aether 2.5.0 & Wintun binaries plus Ed25519 remote config.',
                            ),
                            _div(palette),
                            _GuaranteeRow(
                              title: isFa
                                  ? 'محافظ نشت DNS و IPv6'
                                  : 'DNS & IPv6 Leak Guard',
                              body: isFa
                                  ? 'درخواست‌های DNS رمزنگاری‌شده DoH/DoT و پاک‌سازی قطعی مسیرها هنگام قطع اتصال.'
                                  : 'Encrypted DoH/DoT tunnel resolution with deterministic Wintun & route cleanup.',
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  final rightCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _AboutHeading(
                        isFa ? 'جامعه کاربری و منابع' : 'Community & Resources',
                        isFa: isFa,
                      ),
                      AzadiSurfaceCard(
                        padding: EdgeInsets.zero,
                        borderColor: palette.borderStrong,
                        child: Column(
                          children: [
                            _LinkRow(
                              key: const Key('about_github_link_row'),
                              title: isFa
                                  ? 'کد منبع (GitHub)'
                                  : 'Source Code (GitHub)',
                              subtitle: 'github.com/Meraj720/azadi-vpn-client',
                              forceLtrSubtitle: true,
                              onTap: () => launchSafeExternalHttpsUrl(
                                EndpointConstants.officialGithubUrl,
                                launcher: urlLauncher,
                              ),
                            ),
                            _div(palette),
                            _LinkRow(
                              key: const Key('about_license_link_row'),
                              title: l10n.licenseLinkLabel,
                              subtitle:
                                  'github.com/Meraj720/azadi-vpn-client/blob/main/LICENSE',
                              forceLtrSubtitle: true,
                              onTap: () => launchSafeExternalHttpsUrl(
                                EndpointConstants.officialLicenseUrl,
                                launcher: urlLauncher,
                              ),
                            ),
                            _div(palette),
                            _LinkRow(
                              key: const Key('about_website_link_row'),
                              title: l10n.websiteLinkLabel,
                              subtitle: remoteConfig.officialLinks.website,
                              forceLtrSubtitle: true,
                              onTap: () => launchSafeExternalHttpsUrl(
                                remoteConfig.officialLinks.website,
                                launcher: urlLauncher,
                              ),
                            ),
                            _div(palette),
                            _LinkRow(
                              key: const Key('about_privacy_link_row'),
                              title: l10n.privacyPolicyLinkLabel,
                              subtitle:
                                  remoteConfig.officialLinks.privacyPolicy,
                              forceLtrSubtitle: true,
                              onTap: () => launchSafeExternalHttpsUrl(
                                remoteConfig.officialLinks.privacyPolicy,
                                launcher: urlLauncher,
                              ),
                            ),
                            _div(palette),
                            _LinkRow(
                              key: const Key('about_report_issue_row'),
                              title: l10n.reportIssueTitle,
                              subtitle: l10n.reportIssueSubtitle,
                              forceLtrSubtitle: false,
                              onTap: () => showSupportReportDialog(context),
                            ),
                            _div(palette),
                            _LinkRow(
                              key: const Key('about_support_email_row'),
                              title: l10n.supportLinkLabel,
                              subtitle: EndpointConstants.supportEmail,
                              forceLtrSubtitle: true,
                              onTap: () => _handleContactSupport(l10n),
                              trailingAction: Semantics(
                                button: true,
                                label: l10n.supportEmailCopyLabel,
                                child: Tooltip(
                                  message: l10n.supportEmailCopyLabel,
                                  child: AzadiHoverRegion(
                                    key: const Key(
                                      'about_copy_support_email_button',
                                    ),
                                    onTap: () => _handleCopySupportEmail(l10n),
                                    borderRadius: BorderRadius.circular(8),
                                    builder: (context, hovered) => Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: _supportEmailCopied
                                            ? AzadiColors.statusConnected
                                                .withValues(alpha: 0.16)
                                            : (hovered
                                                ? palette.softHover
                                                : palette.canvas),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: _supportEmailCopied
                                              ? AzadiColors.statusConnected
                                                  .withValues(alpha: 0.50)
                                              : (hovered
                                                  ? palette.accent
                                                      .withValues(alpha: 0.45)
                                                  : palette.borderStrong),
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: AzadiIcon(
                                        _supportEmailCopied
                                            ? AzadiIconId.check
                                            : AzadiIconId.copy,
                                        size: 14,
                                        color: _supportEmailCopied
                                            ? connectedColor
                                            : (hovered
                                                ? palette.textMain
                                                : palette.iconDefault),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (!hideDonateForPlay) ...[
                              _div(palette),
                              _LinkRow(
                                key: const Key('about_donate_link_row'),
                                title: isFa
                                    ? 'حمایت از آزادی وی‌پی‌ان'
                                    : 'Support Azadi VPN',
                                subtitle: remoteConfig.officialLinks.donate,
                                forceLtrSubtitle: true,
                                highlightAmber: true,
                                iconId: AzadiIconId.donateHeart,
                                onTap: () => launchSafeExternalHttpsUrl(
                                  remoteConfig.officialLinks.donate,
                                  launcher: urlLauncher,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      _AboutHeading(
                        isFa
                            ? 'قدردانی از پروژه‌های متن‌باز'
                            : 'Open-Source Acknowledgments',
                        isFa: isFa,
                      ),
                      AzadiSurfaceCard(
                        padding: EdgeInsets.zero,
                        borderColor: palette.borderStrong,
                        child: Column(
                          children: [
                            _AckRow(
                              title: 'SagerNet / sing-box',
                              subtitle: isFa
                                  ? 'هسته مسیریابی تونل و مسیریابی هوشمند'
                                  : 'Core tunnel & Smart Route engine',
                              license: 'GPL-3.0',
                            ),
                            _div(palette),
                            _AckRow(
                              title: 'Aether 2.5.0 (MASQUE & WireGuard)',
                              subtitle: isFa
                                  ? 'هسته ضدسانسور MASQUE و WireGuard'
                                  : 'Anti-censorship MASQUE & WireGuard core',
                              license: 'AGPL-3.0',
                            ),
                            _div(palette),
                            _AckRow(
                              title: isFa ? 'درایور Wintun' : 'Wintun Driver',
                              subtitle: isFa
                                  ? 'رابط شبکه مجازی لایه ۳ ویندوز'
                                  : 'Layer 3 TUN virtual network interface',
                              license: 'GPL-2.0',
                            ),
                            _div(palette),
                            _AckRow(
                              title: 'Inter & Vazirmatn',
                              subtitle: isFa
                                  ? 'فونت آزاد دوزبانه در بیلدهای عمومی'
                                  : 'Bilingual open-source UI typography',
                              license: 'OFL-1.1',
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  if (constraints.maxWidth < 760) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [leftCol, const SizedBox(height: 24), rightCol],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: leftCol),
                      const SizedBox(width: 24),
                      Expanded(child: rightCol),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _div(AzadiPaletteExtension p) => Divider(
        height: 1,
        thickness: 1,
        color: p.borderStrong.withValues(alpha: 0.60),
      );
}

class _UpdateStatusPill extends StatelessWidget {
  const _UpdateStatusPill({
    required this.visualState,
    required this.isFa,
    required this.latestVersion,
    required this.latestVersionLocalized,
    required this.connectedColor,
    required this.connectingColor,
    required this.errorColor,
  });

  final _AboutUpdateVisualState visualState;
  final bool isFa;
  final String latestVersion;
  final String latestVersionLocalized;
  final Color connectedColor;
  final Color connectingColor;
  final Color errorColor;

  @override
  Widget build(BuildContext context) {
    final String label;
    final Color fg;
    final Color bg;
    final Color border;
    Widget? leading;

    switch (visualState) {
      case _AboutUpdateVisualState.checking:
        label = isFa ? 'در حال بررسی...' : 'Checking...';
        fg = connectingColor;
        bg = AzadiColors.statusConnecting.withValues(alpha: 0.12);
        border = AzadiColors.statusConnecting.withValues(alpha: 0.34);
        leading = SizedBox(
          width: 11,
          height: 11,
          child: CircularProgressIndicator(strokeWidth: 1.8, color: fg),
        );
      case _AboutUpdateVisualState.error:
        label = isFa ? 'خطا • تلاش مجدد' : 'Offline • Retry';
        fg = errorColor;
        bg = AzadiColors.statusError.withValues(alpha: 0.12);
        border = AzadiColors.statusError.withValues(alpha: 0.34);
        leading = AzadiIcon(AzadiIconId.alertTriangle, size: 12, color: fg);
      case _AboutUpdateVisualState.updateAvailable:
        label = isFa
            ? 'نسخه جدید $latestVersionLocalized'
            : 'Update v$latestVersion';
        fg = connectingColor;
        bg = AzadiColors.statusConnecting.withValues(alpha: 0.14);
        border = AzadiColors.statusConnecting.withValues(alpha: 0.36);
        leading = AzadiIcon(AzadiIconId.download, size: 12, color: fg);
      case _AboutUpdateVisualState.upToDateFeedback:
      case _AboutUpdateVisualState.idle:
        label = isFa ? 'به‌روز است' : 'Up to date';
        fg = connectedColor;
        bg = AzadiColors.statusConnected.withValues(alpha: 0.14);
        border = AzadiColors.statusConnected.withValues(alpha: 0.35);
        leading = visualState == _AboutUpdateVisualState.upToDateFeedback
            ? AzadiIcon(AzadiIconId.check, size: 12, color: fg)
            : null;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            leading,
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckUpdatesHeaderButton extends StatelessWidget {
  const _CheckUpdatesHeaderButton({
    required this.visualState,
    required this.isApplyingUpdate,
    required this.isFa,
    required this.latestVersion,
    required this.latestVersionLocalized,
    required this.connectedColor,
    required this.connectingColor,
    required this.errorColor,
    required this.onTap,
  });

  final _AboutUpdateVisualState visualState;
  final bool isApplyingUpdate;
  final bool isFa;
  final String latestVersion;
  final String latestVersionLocalized;
  final Color connectedColor;
  final Color connectingColor;
  final Color errorColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final isLocked =
        visualState == _AboutUpdateVisualState.checking || isApplyingUpdate;

    final String label = switch (visualState) {
      _AboutUpdateVisualState.checking =>
        isFa ? 'در حال بررسی...' : 'Checking...',
      _AboutUpdateVisualState.error =>
        isFa ? 'خطا • تلاش مجدد' : 'Offline • Retry',
      _AboutUpdateVisualState.updateAvailable => isFa
          ? 'بروزرسانی به نسخه $latestVersionLocalized'
          : 'Update to v$latestVersion',
      _AboutUpdateVisualState.upToDateFeedback =>
        isFa ? 'به‌روز است' : 'Up to date',
      _AboutUpdateVisualState.idle =>
        isFa ? 'بررسی بروزرسانی' : 'Check for Updates',
    };

    return AzadiHoverRegion(
      onTap: isLocked ? null : onTap,
      borderRadius: BorderRadius.circular(12),
      builder: (context, hovered) {
        final Color bg;
        final Color border;
        final Color fg;
        final Widget leading;

        switch (visualState) {
          case _AboutUpdateVisualState.checking:
            bg = palette.ctaBackground.withValues(alpha: 0.85);
            border = palette.ctaBackground.withValues(alpha: 0.0);
            fg = palette.onCta;
            leading = SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            );
          case _AboutUpdateVisualState.upToDateFeedback:
            final baseFill = AzadiColors.statusConnected.withValues(
              alpha: palette.isDark ? 0.22 : 0.15,
            );
            bg = hovered
                ? AzadiColors.statusConnected.withValues(
                    alpha: palette.isDark ? 0.30 : 0.22,
                  )
                : baseFill;
            border = AzadiColors.statusConnected.withValues(alpha: 0.55);
            fg = connectedColor;
            leading = AzadiIcon(AzadiIconId.check, size: 15, color: fg);
          case _AboutUpdateVisualState.updateAvailable:
            final base = connectingColor;
            bg = hovered
                ? (palette.isDark
                    ? const Color(0xFFFBBF24)
                    : const Color(0xFF92400E))
                : base;
            border = base.withValues(alpha: 0.0);
            fg = palette.isDark ? AzadiColors.navy950 : AzadiColors.marble50;
            leading = isApplyingUpdate
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: fg,
                    ),
                  )
                : AzadiIcon(AzadiIconId.download, size: 15, color: fg);
          case _AboutUpdateVisualState.error:
            bg = AzadiColors.statusError.withValues(
              alpha: hovered
                  ? (palette.isDark ? 0.24 : 0.16)
                  : (palette.isDark ? 0.16 : 0.10),
            );
            border = AzadiColors.statusError.withValues(
              alpha: hovered ? 0.65 : 0.45,
            );
            fg = errorColor;
            leading = AzadiIcon(AzadiIconId.refreshPing, size: 15, color: fg);
          case _AboutUpdateVisualState.idle:
            bg = hovered
                ? (palette.isDark
                    ? AzadiColors.primary300
                    : AzadiColors.primary700)
                : palette.ctaBackground;
            border = palette.ctaBackground.withValues(alpha: 0.0);
            fg = palette.onCta;
            leading = AzadiIcon(
              AzadiIconId.refreshPing,
              size: 16,
              color: fg,
            );
        }

        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              leading,
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CopyDiagnosticsHeaderButton extends StatelessWidget {
  const _CopyDiagnosticsHeaderButton({
    required this.copied,
    required this.isFa,
    required this.connectedColor,
    required this.onTap,
  });

  final bool copied;
  final bool isFa;
  final Color connectedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final restSurface = palette.isDark ? palette.cardHover : palette.canvasDeep;
    final hoverSurface = palette.isDark
        ? Color.alphaBlend(palette.softHover, palette.cardHover)
        : Color.alphaBlend(
            palette.accent.withValues(alpha: 0.08),
            palette.canvasDeep,
          );

    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      builder: (context, hovered) {
        final Color bg;
        final Color border;
        final Color fg;
        final Widget icon;

        if (copied) {
          bg = AzadiColors.statusConnected.withValues(
            alpha: palette.isDark ? 0.20 : 0.14,
          );
          border = AzadiColors.statusConnected.withValues(alpha: 0.55);
          fg = connectedColor;
          icon = AzadiIcon(AzadiIconId.check, size: 15, color: fg);
        } else {
          bg = hovered ? hoverSurface : restSurface;
          border = hovered
              ? palette.accent.withValues(alpha: 0.50)
              : palette.borderStrong;
          fg = palette.textMain;
          icon = AzadiIcon(
            AzadiIconId.copy,
            size: 16,
            color: hovered ? palette.textMain : palette.iconDefault,
          );
        }

        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 8),
              Text(
                copied
                    ? (isFa ? 'کپی شد' : 'Copied!')
                    : (isFa ? 'کپی اطلاعات عیب‌یابی' : 'Copy Diagnostics'),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AboutHeading extends StatelessWidget {
  const _AboutHeading(this.text, {required this.isFa});

  final String text;
  final bool isFa;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
      child: Text(
        isFa ? text : text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: isFa ? 0.0 : 0.6,
          color: context.azadiColors.textSub,
        ),
      ),
    );
  }
}

class _SpecRow extends StatelessWidget {
  const _SpecRow({
    required this.label,
    required this.value,
    this.accent = false,
    this.forceLtrValue = true,
  });

  final String label;
  final String value;
  final bool accent;
  final bool forceLtrValue;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final valueText = Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: forceLtrValue ? 'JetBrains Mono' : null,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: accent ? palette.accent : palette.textSub,
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: palette.textMain,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: forceLtrValue
                ? Directionality(
                    textDirection: TextDirection.ltr,
                    child: valueText,
                  )
                : valueText,
          ),
        ],
      ),
    );
  }
}

class _GuaranteeRow extends StatelessWidget {
  const _GuaranteeRow({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final checkColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AzadiColors.statusConnected.withValues(
                alpha: palette.isDark ? 0.14 : 0.12,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: AzadiIcon(
              AzadiIconId.check,
              size: 16,
              color: checkColor,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: TextStyle(fontSize: 12.5, color: palette.textSub),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlightAmber = false,
    this.forceLtrSubtitle = true,
    this.iconId = AzadiIconId.externalLink,
    this.trailingAction,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlightAmber;
  final bool forceLtrSubtitle;
  final AzadiIconId iconId;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final amberColor = palette.isDark
        ? AzadiColors.statusConnecting
        : const Color(0xFF92400E);
    final titleColor = highlightAmber ? amberColor : palette.textMain;

    final hoverBg = highlightAmber
        ? AzadiColors.statusConnecting.withValues(alpha: 0.10)
        : palette.softHover;

    final subtitleWidget = Text(
      subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: forceLtrSubtitle ? 'JetBrains Mono' : null,
        fontSize: 12,
        color: palette.textSub,
      ),
    );

    return AzadiHoverRegion(
      onTap: onTap,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        color: hovered ? hoverBg : hoverBg.withValues(alpha: 0.0),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (forceLtrSubtitle)
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: subtitleWidget,
                    )
                  else
                    subtitleWidget,
                ],
              ),
            ),
            if (trailingAction != null) ...[
              const SizedBox(width: 8),
              trailingAction!,
            ],
            const SizedBox(width: 8),
            AzadiIcon(
              iconId,
              size: 16,
              color: highlightAmber
                  ? amberColor
                  : (hovered ? palette.textMain : palette.iconDefault),
            ),
          ],
        ),
      ),
    );
  }
}

class _AckRow extends StatelessWidget {
  const _AckRow({
    required this.title,
    required this.subtitle,
    required this.license,
  });

  final String title;
  final String subtitle;
  final String license;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12.5, color: palette.textSub),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              license,
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 12,
                color: palette.textSub,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
