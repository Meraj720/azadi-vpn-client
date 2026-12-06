import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/asset_paths.dart';
import '../../core/constants/brand_constants.dart';
import '../../core/constants/endpoint_constants.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/remote_config/announcement_service.dart';
import '../../core/remote_config/remote_config_service.dart';
import '../../core/remote_config/update_service.dart';
import '../../core/vpn/vpn_controller.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/settings_components.dart';
import '../theme/azadi_colors.dart';
import '../widgets/remote/support_report_dialog.dart';

/// Desktop About screen matching `assets/ui-layouts/windows/*/azadi_vpn_about_desktop_*`
/// with locked Stage 1 metadata (`sing-box + Aether 2.4.0`, `AGPL-3.0`, real
/// version `v1.0.0`, official links, and open-source credits).
class DesktopAboutScreen extends ConsumerWidget {
  const DesktopAboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final remoteConfig = ref.watch(remoteConfigProvider).config;
    final updateEval = ref.watch(appUpdateEvaluationProvider);
    final vpn = ref.watch(vpnControllerProvider);

    final verLabel = AzadiFormatters.localizeDigits(
      isFa
          ? 'نسخه ${BrandConstants.appVersion}'
          : 'v${BrandConstants.appVersion}',
      isFa: isFa,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1020),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Hero Identity & Update Card
              AzadiSurfaceCard(
                padding: const EdgeInsets.all(22),
                child: Wrap(
                  spacing: 18,
                  runSpacing: 16,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SvgPicture.asset(
                          AssetPaths.iconConnected,
                          width: 56,
                          height: 56,
                        ),
                        const SizedBox(width: 16),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    isFa ? 'آزادی وی‌پی‌ان' : BrandConstants.appName,
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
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
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: palette.activeBorder,
                                      ),
                                    ),
                                    child: Text(
                                      verLabel,
                                      style: TextStyle(
                                        fontFamily: 'JetBrains Mono',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: palette.accent,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AzadiColors.statusConnected
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: AzadiColors.statusConnected
                                            .withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Text(
                                      updateEval.level ==
                                              UpdateGateLevel.upToDate
                                          ? (isFa ? 'بروز است' : 'Up to date')
                                          : l10n.optionalUpdateTitle(
                                              updateEval
                                                  .platformInfo.latestVersion,
                                            ),
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: AzadiColors.statusConnected,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                isFa
                                    ? 'تونل متن‌باز و مقاوم در برابر فیلترینگ، ساخته‌شده برای دسترسی سریع، امن و بدون ثبت لاگ.'
                                    : 'Open-source, censorship-resistant tunnel built for fast, private access without tracking.',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: palette.textSub,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton.icon(
                          onPressed: () => triggerManualUpdateCheck(
                            context: context,
                            ref: ref,
                            isFa: isFa,
                          ),
                          icon: const AzadiIcon(
                            AzadiIconId.refreshPing,
                            size: 16,
                            state: AzadiIconState.onCta,
                          ),
                          label: Text(
                            isFa ? 'بررسی بروزرسانی' : 'Check for Updates',
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final diag =
                                'Azadi VPN v${BrandConstants.appVersion} | '
                                'sing-box + Aether 2.4.0 | Windows x64 | '
                                'Wintun 0.14.1 | AGPL-3.0 | Status: ${vpn.status.name}';
                            await Clipboard.setData(ClipboardData(text: diag));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isFa
                                      ? 'اطلاعات عیب‌یابی بدون IP کپی شد.'
                                      : 'Scrubbed diagnostics copied to clipboard.',
                                ),
                              ),
                            );
                          },
                          icon: const AzadiIcon(AzadiIconId.copy, size: 16),
                          label: Text(
                            isFa ? 'کپی اطلاعات عیب‌یابی' : 'Copy Diagnostics',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Two-Column Grid
              LayoutBuilder(
                builder: (context, constraints) {
                  final leftCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _AboutHeading(
                        isFa ? 'مشخصات ساخت و محیط اجرا' : 'Build & Environment',
                      ),
                      AzadiSurfaceCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            _SpecRow(
                              label: isFa ? 'نسخه کلاینت' : 'Client Version',
                              value: 'v${BrandConstants.appVersion}',
                            ),
                            _div(palette),
                            _SpecRow(
                              label: isFa ? 'موتور هسته' : 'Core Engine',
                              value:
                                  'sing-box + Aether 2.4.0 (MASQUE & VLESS Reality)',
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
                      const SizedBox(height: 20),
                      _AboutHeading(
                        isFa ? 'حریم خصوصی و امنیت' : 'Privacy & Security',
                      ),
                      AzadiSurfaceCard(
                        padding: EdgeInsets.zero,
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
                                  ? 'اصالت باینری‌های sing-box، Aether 2.4.0 و Wintun با SHA-256 و Ed25519 بررسی می‌شود.'
                                  : 'SHA-256 pinned sing-box, Aether 2.4.0 & Wintun binaries plus Ed25519 remote config.',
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
                      ),
                      AzadiSurfaceCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            _LinkRow(
                              title: isFa ? 'کد منبع (GitHub)' : 'Source Code (GitHub)',
                              subtitle: 'github.com/Meraj720/azadi-vpn-client',
                              onTap: () => launchSafeExternalHttpsUrl(
                                EndpointConstants.officialGithubUrl,
                              ),
                            ),
                            _div(palette),
                            _LinkRow(
                              title: l10n.websiteLinkLabel,
                              subtitle: remoteConfig.officialLinks.website,
                              onTap: () => launchSafeExternalHttpsUrl(
                                remoteConfig.officialLinks.website,
                              ),
                            ),
                            _div(palette),
                            _LinkRow(
                              title: l10n.privacyPolicyLinkLabel,
                              subtitle: remoteConfig.officialLinks.privacyPolicy,
                              onTap: () => launchSafeExternalHttpsUrl(
                                remoteConfig.officialLinks.privacyPolicy,
                              ),
                            ),
                            _div(palette),
                            _LinkRow(
                              title: l10n.reportIssueTitle,
                              subtitle: l10n.reportIssueSubtitle,
                              onTap: () => showSupportReportDialog(context),
                            ),
                            _div(palette),
                            _LinkRow(
                              title: l10n.supportLinkLabel,
                              subtitle: remoteConfig.officialLinks.support,
                              onTap: () => launchSafeExternalHttpsUrl(
                                remoteConfig.officialLinks.support,
                              ),
                            ),
                            _div(palette),
                            _LinkRow(
                              title: isFa
                                  ? 'حمایت از آزادی وی‌پی‌ان (Donate)'
                                  : 'Support Azadi VPN (Donate)',
                              subtitle: remoteConfig.officialLinks.donate,
                              highlightAmber: true,
                              onTap: () => launchSafeExternalHttpsUrl(
                                remoteConfig.officialLinks.donate,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      _AboutHeading(
                        isFa ? 'قدردانی از پروژه‌های متن‌باز' : 'Open-Source Acknowledgments',
                      ),
                      AzadiSurfaceCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            _AckRow(
                              title: 'SagerNet / sing-box',
                              subtitle: isFa
                                  ? 'هسته مسیریابی تونل و Smart Route'
                                  : 'Core tunnel & Smart Route engine',
                              license: 'GPL-3.0',
                            ),
                            _div(palette),
                            _AckRow(
                              title: 'Aether 2.4.0 (MASQUE & WireGuard)',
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
                      children: [leftCol, const SizedBox(height: 20), rightCol],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: leftCol),
                      const SizedBox(width: 22),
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

  Widget _div(AzadiPaletteExtension p) =>
      Divider(height: 1, color: p.borderSubtle.withValues(alpha: 0.65));
}

class _AboutHeading extends StatelessWidget {
  const _AboutHeading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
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
  });

  final String label;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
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
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: accent ? palette.accent : palette.textSub,
                ),
              ),
            ),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: AzadiColors.statusConnected.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: const AzadiIcon(
              AzadiIconId.check,
              size: 16,
              color: AzadiColors.statusConnected,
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
                  style: TextStyle(fontSize: 12, color: palette.textSub),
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
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlightAmber = false,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlightAmber;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final titleColor = highlightAmber
        ? (palette.isDark
            ? AzadiColors.statusConnecting
            : const Color(0xFF92400E))
        : palette.textMain;

    final hoverBg = highlightAmber
        ? AzadiColors.statusConnecting.withValues(alpha: 0.10)
        : palette.softHover;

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
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: palette.textSub),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AzadiIcon(
              AzadiIconId.externalLink,
              size: 16,
              color: highlightAmber
                  ? AzadiColors.statusConnecting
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
                  style: TextStyle(fontSize: 12, color: palette.textSub),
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
