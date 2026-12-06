import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/telemetry/in_memory_log_store.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_formatters.dart';
import '../shared/azadi_ui_primitives.dart';
import '../shared/settings_components.dart';
import '../shared/vpn_routing_ui_helpers.dart';
import '../theme/azadi_colors.dart';
import '../theme/azadi_typography.dart';

enum _LogLevelFilter { all, info, warn, error, debug }

/// Desktop Logs workspace matching `assets/ui-layouts/windows/*/azadi_vpn_logs_desktop_*`
/// strictly in-memory, local-only, and scrubbed of user destination domains
/// and client IP addresses (`docs/05` & §12.1).
class DesktopLogsScreen extends ConsumerStatefulWidget {
  const DesktopLogsScreen({super.key});

  @override
  ConsumerState<DesktopLogsScreen> createState() => _DesktopLogsScreenState();
}

class _DesktopLogsScreenState extends ConsumerState<DesktopLogsScreen> {
  final TextEditingController _searchController = TextEditingController();
  _LogLevelFilter _levelFilter = _LogLevelFilter.all;
  final Set<int> _expandedIds = <int>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final l10n = AppLocalizations.of(context);
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final logsState = ref.watch(inMemoryLogStoreProvider);
    final logsNotifier = ref.read(inMemoryLogStoreProvider.notifier);

    final q = _searchController.text.trim().toLowerCase();
    final filtered = logsState.entries.where((e) {
      final matchesLevel = switch (_levelFilter) {
        _LogLevelFilter.all => true,
        _LogLevelFilter.info =>
          e.level == AzadiLogLevel.info || e.level == AzadiLogLevel.ok,
        _LogLevelFilter.warn => e.level == AzadiLogLevel.warn,
        _LogLevelFilter.error => e.level == AzadiLogLevel.error,
        _LogLevelFilter.debug => e.level == AzadiLogLevel.debug,
      };
      if (!matchesLevel) return false;
      if (q.isEmpty) return true;
      return e.message.toLowerCase().contains(q) ||
          e.module.toLowerCase().contains(q) ||
          e.levelBadge.toLowerCase().contains(q);
    }).toList(growable: false);

    final totalCountStr = AzadiFormatters.localizeDigits(
      '${logsState.entries.length}',
      isFa: isFa,
    );
    final warnCountStr = AzadiFormatters.localizeDigits(
      '${logsState.warnCount}',
      isFa: isFa,
    );
    final visibleCountStr = AzadiFormatters.localizeDigits(
      '${filtered.length}',
      isFa: isFa,
    );

    final hasWarns = logsState.warnCount > 0;
    final connectedColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);
    final warnColor = palette.isDark
        ? AzadiColors.statusConnecting
        : const Color(0xFF92400E);
    final infoColor =
        palette.isDark ? AzadiColors.statusInfo : const Color(0xFF0369A1);

    final tableHeaderFooterColor =
        palette.isDark ? palette.cardSurface : palette.canvas;
    final tableBodyColor =
        palette.isDark ? palette.canvasDeep : palette.cardSurface;
    final tableDividerColor = palette.borderStrong.withValues(
      alpha: palette.isDark ? 0.40 : 0.75,
    );

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Compact 3-Card Session Summary Strip (Stitch KPI Parity)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 5,
                      child: AzadiSurfaceCard(
                        borderColor: palette.borderStrong,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isFa ? 'هسته فعال' : 'Active Core',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: palette.textSub,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Directionality(
                                        textDirection: TextDirection.ltr,
                                        child: Text(
                                          'sing-box + Aether 2.4.0',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: palette.textMain,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.activeTint,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                            color: palette.activeBorder,
                                          ),
                                        ),
                                        child: Text(
                                          AzadiFormatters.windowsModeLabel(
                                            settings.windowsConnectionMode,
                                            l10n,
                                          ),
                                          style: TextStyle(
                                            fontFamily: 'JetBrains Mono',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: palette.accent,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AzadiColors.statusConnected
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              alignment: Alignment.center,
                              child: AzadiIcon(
                                AzadiIconId.shieldProtected,
                                size: 20,
                                color: connectedColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 4,
                      child: AzadiSurfaceCard(
                        borderColor: palette.borderStrong,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isFa ? 'رویدادهای جلسه' : 'Session Events',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: palette.textSub,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        isFa
                                            ? '$totalCountStr رویداد'
                                            : '$totalCountStr entries',
                                        style: TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                          color: palette.textMain,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: hasWarns
                                              ? AzadiColors.statusConnecting
                                                  .withValues(
                                                  alpha: palette.isDark
                                                      ? 0.10
                                                      : 0.12,
                                                )
                                              : (palette.isDark
                                                  ? palette.cardHover
                                                  : palette.canvasDeep),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                            color: hasWarns
                                                ? AzadiColors.statusConnecting
                                                    .withValues(alpha: 0.30)
                                                : palette.borderStrong,
                                          ),
                                        ),
                                        child: Text(
                                          isFa
                                              ? '$warnCountStr هشدار'
                                              : '$warnCountStr warn',
                                          style: TextStyle(
                                            fontFamily:
                                                isFa ? null : 'JetBrains Mono',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: hasWarns
                                                ? warnColor
                                                : palette.textSub,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AzadiColors.statusInfo
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              alignment: Alignment.center,
                              child: AzadiIcon(
                                AzadiIconId.infoCircle,
                                size: 20,
                                color: infoColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 4,
                      child: AzadiSurfaceCard(
                        borderColor: palette.borderStrong,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isFa ? 'وضعیت جریان' : 'Stream Status',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: palette.textSub,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: logsState.liveTail
                                              ? connectedColor
                                              : warnColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          logsState.liveTail
                                              ? (isFa
                                                  ? 'جریان زنده'
                                                  : 'Live Tail')
                                              : (isFa ? 'متوقف' : 'Paused'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: logsState.liveTail
                                                ? connectedColor
                                                : warnColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            AzadiSecondaryActionButton(
                              label: logsState.liveTail
                                  ? (isFa ? 'توقف' : 'Pause')
                                  : (isFa ? 'ادامه' : 'Resume'),
                              onPressed: logsNotifier.toggleLiveTail,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Unified Stitch 40px Logs Toolbar
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AzadiServersSearchField(
                        width: 248,
                        controller: _searchController,
                        hintText: isFa
                            ? 'فیلتر IP، دامنه یا رویداد...'
                            : 'Filter module or event...',
                        onChanged: (_) => setState(() {}),
                      ),
                      _LogLevelFilterBar(
                        selected: _levelFilter,
                        isFa: isFa,
                        onSelected: (v) => setState(() => _levelFilter = v),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _LogToolbarActionButton(
                        iconId: AzadiIconId.copy,
                        label: isFa ? 'کپی' : 'Copy',
                        destructive: false,
                        onTap: () async {
                          final text =
                              logsNotifier.formatEntriesForClipboard(filtered);
                          await Clipboard.setData(ClipboardData(text: text));
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isFa
                                    ? 'گزارش‌های پاک‌سازی‌شده کپی شدند.'
                                    : 'Scrubbed logs copied to clipboard.',
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      _LogToolbarActionButton(
                        iconId: AzadiIconId.trash,
                        label: isFa ? 'پاک‌کردن' : 'Clear',
                        destructive: true,
                        onTap: () {
                          logsNotifier.clear();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isFa
                                    ? 'بافر درون‌حافظه پاک شد.'
                                    : 'In-memory log buffer cleared.',
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Full-Height Monospace In-Memory Log Stream Container
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: tableBodyColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.borderStrong),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Column Headers (LTR aligned 1:1 with monospace telemetry rows)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: tableHeaderFooterColor,
                          border: Border(
                            bottom: BorderSide(
                              color: palette.borderStrong.withValues(alpha: 0.70),
                            ),
                          ),
                        ),
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Row(
                            children: [
                              SizedBox(
                                width: 96,
                                child: Text(
                                  isFa ? 'زمان' : 'Timestamp',
                                  textAlign: TextAlign.left,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: palette.textSub,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 68,
                                child: Text(
                                  isFa ? 'سطح' : 'Level',
                                  textAlign: TextAlign.left,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: palette.textSub,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 72,
                                child: Text(
                                  isFa ? 'ماژول' : 'Module',
                                  textAlign: TextAlign.left,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: palette.textSub,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  isFa
                                      ? 'رویداد (پاک‌سازی‌شده از IP و دامنه)'
                                      : 'Event (Zero-Logs Scrubbed)',
                                  textAlign: TextAlign.left,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: palette.textSub,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              const SizedBox(width: 28),
                            ],
                          ),
                        ),
                      ),

                      // Log Rows or Centered Empty State filling remaining height
                      Expanded(
                        child: filtered.isEmpty
                            ? Center(
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 32,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AzadiIcon(
                                        AzadiIconId.infoCircle,
                                        size: 32,
                                        color: palette.textSub,
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        isFa
                                            ? 'هیچ رویداد منطبق با فیلتر وجود ندارد'
                                            : 'No matching log entries',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: palette.textMain,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ListView.separated(
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) => Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: tableDividerColor,
                                ),
                                itemBuilder: (context, index) {
                                  final row = filtered[index];
                                  final expanded =
                                      _expandedIds.contains(row.id);

                                  final levelFg = switch (row.level) {
                                    AzadiLogLevel.ok => connectedColor,
                                    AzadiLogLevel.warn => warnColor,
                                    AzadiLogLevel.error => palette.isDark
                                        ? AzadiColors.statusError
                                        : const Color(0xFFB91C1C),
                                    AzadiLogLevel.info => infoColor,
                                    AzadiLogLevel.debug => palette.textSub,
                                  };

                                  final levelBadgeBg = switch (row.level) {
                                    AzadiLogLevel.ok => AzadiColors
                                        .statusConnected
                                        .withValues(alpha: 0.14),
                                    AzadiLogLevel.warn => AzadiColors
                                        .statusConnecting
                                        .withValues(alpha: 0.14),
                                    AzadiLogLevel.error => AzadiColors
                                        .statusError
                                        .withValues(alpha: 0.14),
                                    AzadiLogLevel.info => AzadiColors
                                        .statusInfo
                                        .withValues(alpha: 0.14),
                                    AzadiLogLevel.debug => palette.isDark
                                        ? palette.cardHover
                                        : palette.canvasDeep,
                                  };

                                  Color rowBackground(bool hovered) {
                                    if (row.level == AzadiLogLevel.warn) {
                                      return AzadiColors.statusConnecting
                                          .withValues(
                                        alpha: hovered
                                            ? (palette.isDark ? 0.08 : 0.11)
                                            : (palette.isDark ? 0.04 : 0.05),
                                      );
                                    }
                                    if (row.level == AzadiLogLevel.error) {
                                      return AzadiColors.statusError.withValues(
                                        alpha: hovered
                                            ? (palette.isDark ? 0.09 : 0.10)
                                            : (palette.isDark ? 0.04 : 0.05),
                                      );
                                    }
                                    return hovered
                                        ? palette.softHover
                                        : palette.softHoverRest;
                                  }

                                  final msgColor = switch (row.level) {
                                    AzadiLogLevel.ok => connectedColor,
                                    AzadiLogLevel.warn => warnColor,
                                    AzadiLogLevel.error => palette.isDark
                                        ? AzadiColors.statusError
                                        : const Color(0xFFB91C1C),
                                    AzadiLogLevel.debug => palette.textSub,
                                    AzadiLogLevel.info => palette.textMain,
                                  };

                                  return AzadiHoverRegion(
                                    onTap: () => setState(() {
                                      if (!expanded) {
                                        _expandedIds.add(row.id);
                                      } else {
                                        _expandedIds.remove(row.id);
                                      }
                                    }),
                                    builder: (context, hovered) =>
                                        AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 150),
                                      curve: Curves.easeOut,
                                      color: rowBackground(hovered),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 8,
                                      ),
                                      child: Directionality(
                                        textDirection: TextDirection.ltr,
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            SizedBox(
                                              width: 96,
                                              child: Text(
                                                row.formattedTime,
                                                textAlign: TextAlign.left,
                                                style: AzadiTypography
                                                    .tabularMetricsStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w500,
                                                  color: palette.textSub,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            SizedBox(
                                              width: 68,
                                              child: Align(
                                                alignment: Alignment.centerLeft,
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: levelBadgeBg,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      4,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    row.levelBadge,
                                                    style: TextStyle(
                                                      fontFamily:
                                                          'JetBrains Mono',
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: levelFg,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            SizedBox(
                                              width: 72,
                                              child: Text(
                                                row.module,
                                                textAlign: TextAlign.left,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AzadiTypography
                                                    .tabularMetricsStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: palette.textSub,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Text(
                                                row.message,
                                                textAlign: TextAlign.left,
                                                maxLines: expanded ? null : 1,
                                                overflow: expanded
                                                    ? TextOverflow.visible
                                                    : TextOverflow.ellipsis,
                                                style: AzadiTypography
                                                    .tabularMetricsStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w500,
                                                  color: msgColor,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Tooltip(
                                              message: isFa
                                                  ? 'کپی این خط'
                                                  : 'Copy line',
                                              child: AzadiHoverRegion(
                                                onTap: () {
                                                  Clipboard.setData(
                                                    ClipboardData(
                                                      text: row.formatLine(),
                                                    ),
                                                  );
                                                },
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                builder:
                                                    (context, copyHovered) =>
                                                        AnimatedOpacity(
                                                  duration: const Duration(
                                                    milliseconds: 150,
                                                  ),
                                                  opacity:
                                                      hovered || copyHovered
                                                          ? 1.0
                                                          : 0.35,
                                                  child: SizedBox(
                                                    width: 28,
                                                    height: 22,
                                                    child: Center(
                                                      child: AzadiIcon(
                                                        AzadiIconId.copy,
                                                        size: 13.5,
                                                        color: copyHovered
                                                            ? palette.accent
                                                            : palette
                                                                .iconDefault,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),

                      // Memory-only Zero Disk Footer pinned cleanly to bottom of table
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: tableHeaderFooterColor,
                          border: Border(
                            top: BorderSide(
                              color: palette.borderStrong.withValues(alpha: 0.70),
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                isFa
                                    ? 'نمایش $visibleCountStr از $totalCountStr رویداد'
                                    : 'Showing $visibleCountStr of $totalCountStr events',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: palette.textSub,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                isFa
                                    ? 'فقط درون‌حافظه • بدون ذخیره روی دیسک • Zero-Logs'
                                    : 'Memory-Only Ring Buffer • Zero Disk Logs',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: palette.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogLevelFilterBar extends StatelessWidget {
  const _LogLevelFilterBar({
    required this.selected,
    required this.isFa,
    required this.onSelected,
  });

  final _LogLevelFilter selected;
  final bool isFa;
  final ValueChanged<_LogLevelFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final options = <({ _LogLevelFilter value, String label })>[
      (value: _LogLevelFilter.all, label: isFa ? 'همه' : 'All'),
      (value: _LogLevelFilter.info, label: isFa ? 'اطلاع' : 'Info'),
      (value: _LogLevelFilter.warn, label: isFa ? 'هشدار' : 'Warn'),
      (value: _LogLevelFilter.error, label: isFa ? 'خطا' : 'Error'),
      (value: _LogLevelFilter.debug, label: isFa ? 'دیباگ' : 'Debug'),
    ];

    return Container(
      height: 40,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.cardSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.borderStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            _LogLevelTab(
              label: options[i].label,
              selected: options[i].value == selected,
              onTap: () => onSelected(options[i].value),
            ),
          ],
        ],
      ),
    );
  }
}

class _LogLevelTab extends StatelessWidget {
  const _LogLevelTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: selected
              ? palette.ctaBackground
              : (hovered ? palette.softHover : palette.softHoverRest),
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: selected
                ? palette.onCta
                : (hovered ? palette.textMain : palette.textSub),
          ),
        ),
      ),
    );
  }
}

class _LogToolbarActionButton extends StatelessWidget {
  const _LogToolbarActionButton({
    required this.iconId,
    required this.label,
    required this.destructive,
    required this.onTap,
  });

  final AzadiIconId iconId;
  final String label;
  final bool destructive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final errorFg =
        palette.isDark ? AzadiColors.statusError : const Color(0xFFB91C1C);

    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      builder: (context, hovered) {
        final bg = hovered
            ? (destructive
                ? Color.alphaBlend(
                    AzadiColors.statusError.withValues(alpha: 0.10),
                    palette.cardSurface,
                  )
                : palette.cardSurfaceHover)
            : palette.cardSurface;
        final borderColor = hovered
            ? (destructive
                ? AzadiColors.statusError.withValues(alpha: 0.40)
                : palette.ctaBackground.withValues(alpha: 0.50))
            : palette.borderStrong;
        final fgColor = hovered
            ? (destructive ? errorFg : palette.textMain)
            : palette.textSub;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AzadiIcon(
                iconId,
                size: 16,
                color: fgColor,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: fgColor,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
