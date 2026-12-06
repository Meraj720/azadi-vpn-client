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

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1020),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Compact 3-Card Session Summary Strip (Stage 1 real labels)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  Expanded(
                    flex: 5,
                    child: AzadiSurfaceCard(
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
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      isFa ? 'هسته فعال' : 'Active Core',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: palette.textSub,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.activeTint,
                                        borderRadius: BorderRadius.circular(5),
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
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: palette.accent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'sing-box + Aether 2.4.0',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.textMain,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: AzadiColors.statusConnected
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: const AzadiIcon(
                              AzadiIconId.shieldProtected,
                              size: 18,
                              color: AzadiColors.statusConnected,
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
                                    color: palette.textSub,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      isFa
                                          ? '$totalCountStr رویداد'
                                          : '$totalCountStr entries',
                                      style: TextStyle(
                                        fontSize: 14,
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
                                        color: AzadiColors.statusConnecting
                                            .withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: AzadiColors.statusConnecting
                                              .withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: Text(
                                        isFa
                                            ? '$warnCountStr هشدار'
                                            : '$warnCountStr warn',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AzadiColors.statusConnecting,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color:
                                  AzadiColors.statusInfo.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: const AzadiIcon(
                              AzadiIconId.infoCircle,
                              size: 18,
                              color: AzadiColors.statusInfo,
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
                                            ? AzadiColors.statusConnected
                                            : AzadiColors.statusConnecting,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        logsState.liveTail
                                            ? (isFa ? 'جریان زنده' : 'Live Tail')
                                            : (isFa ? 'متوقف' : 'Paused'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: logsState.liveTail
                                              ? AzadiColors.statusConnected
                                              : AzadiColors.statusConnecting,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          OutlinedButton(
                            onPressed: logsNotifier.toggleLiveTail,
                            child: Text(
                              logsState.liveTail
                                  ? (isFa ? 'توقف' : 'Pause')
                                  : (isFa ? 'ادامه' : 'Resume'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                ),
              ),
              const SizedBox(height: 16),

              // Unified Logs Toolbar
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 240,
                        height: 40,
                        child: TextField(
                          controller: _searchController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: isFa
                                ? 'جستجو در رویدادها و ماژول‌ها...'
                                : 'Filter module or event...',
                            hintStyle: TextStyle(
                              fontSize: 13,
                              color: palette.textMuted,
                            ),
                            prefixIcon: const Padding(
                              padding: EdgeInsets.all(10),
                              child: AzadiIcon(AzadiIconId.search, size: 16),
                            ),
                            filled: true,
                            fillColor: palette.cardSurface,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  BorderSide(color: palette.borderSubtle),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: palette.accent),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      AzadiSegmentedControl<_LogLevelFilter>(
                        height: 40,
                        selectedValue: _levelFilter,
                        onSelected: (v) => setState(() => _levelFilter = v),
                        options: [
                          (
                            value: _LogLevelFilter.all,
                            label: isFa ? 'همه' : 'All',
                          ),
                          (
                            value: _LogLevelFilter.info,
                            label: isFa ? 'اطلاع' : 'Info',
                          ),
                          (
                            value: _LogLevelFilter.warn,
                            label: isFa ? 'هشدار' : 'Warn',
                          ),
                          (
                            value: _LogLevelFilter.error,
                            label: isFa ? 'خطا' : 'Error',
                          ),
                          (
                            value: _LogLevelFilter.debug,
                            label: isFa ? 'دیباگ' : 'Debug',
                          ),
                        ],
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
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
                        icon: const AzadiIcon(AzadiIconId.copy, size: 15),
                        label: Text(isFa ? 'کپی' : 'Copy'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () {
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
                        icon: const AzadiIcon(
                          AzadiIconId.trash,
                          size: 15,
                          color: AzadiColors.statusError,
                        ),
                        label: Text(isFa ? 'پاک‌کردن' : 'Clear'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Monospace In-Memory Log Stream Table
              AzadiSurfaceCard(
                padding: EdgeInsets.zero,
                backgroundColor: palette.canvasDeep,
                child: Column(
                  children: [
                    // Column Headers
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: palette.cardSurface,
                        border: Border(
                          bottom: BorderSide(color: palette.borderSubtle),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 90,
                            child: Text(
                              isFa ? 'زمان' : 'Timestamp',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: palette.textSub,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 68,
                            child: Text(
                              isFa ? 'سطح' : 'Level',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: palette.textSub,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 72,
                            child: Text(
                              isFa ? 'ماژول' : 'Module',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: palette.textSub,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              isFa ? 'رویداد (پاک‌سازی‌شده از IP و دامنه)' : 'Event (Zero-Logs Scrubbed)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: palette.textSub,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Log Rows or Empty State
                    if (filtered.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 42,
                        ),
                        child: Column(
                          children: [
                            const AzadiIcon(AzadiIconId.infoCircle, size: 28),
                            const SizedBox(height: 8),
                            Text(
                              isFa
                                  ? 'هیچ رویداد منطبق با فیلتر وجود ندارد'
                                  : 'No matching log entries',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: palette.textMain,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 290),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            color: palette.borderSubtle.withValues(alpha: 0.45),
                          ),
                          itemBuilder: (context, index) {
                            final row = filtered[index];
                            final expanded = _expandedIds.contains(row.id);
                            final levelBg = switch (row.level) {
                              AzadiLogLevel.ok => AzadiColors.statusConnected,
                              AzadiLogLevel.warn =>
                                AzadiColors.statusConnecting,
                              AzadiLogLevel.error => AzadiColors.statusError,
                              AzadiLogLevel.info => AzadiColors.statusInfo,
                              AzadiLogLevel.debug => palette.textSub,
                            };

                            return AzadiHoverRegion(
                              onTap: () => setState(() {
                                if (!expanded) {
                                  _expandedIds.add(row.id);
                                } else {
                                  _expandedIds.remove(row.id);
                                }
                              }),
                              builder: (context, hovered) => AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                curve: Curves.easeOut,
                                color: hovered
                                    ? palette.softHover
                                    : palette.softHoverRest,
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
                                        width: 90,
                                        child: Text(
                                          row.formattedTime,
                                          style: AzadiTypography
                                              .tabularMetricsStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: palette.textSub,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 68,
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: levelBg
                                                  .withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              row.levelBadge,
                                              style: TextStyle(
                                                fontFamily: 'JetBrains Mono',
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: levelBg,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 72,
                                        child: Text(
                                          row.module,
                                          style: AzadiTypography
                                              .tabularMetricsStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: palette.textSub,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          row.message,
                                          maxLines: expanded ? null : 1,
                                          overflow: expanded
                                              ? TextOverflow.visible
                                              : TextOverflow.ellipsis,
                                          style: AzadiTypography
                                              .tabularMetricsStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: palette.textMain,
                                          ),
                                        ),
                                      ),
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
                                          builder: (context, copyHovered) =>
                                              AnimatedOpacity(
                                            duration: const Duration(
                                              milliseconds: 150,
                                            ),
                                            opacity: hovered || copyHovered
                                                ? 1.0
                                                : 0.35,
                                            child: SizedBox(
                                              width: 26,
                                              height: 22,
                                              child: Center(
                                                child: AzadiIcon(
                                                  AzadiIconId.copy,
                                                  size: 13,
                                                  color: copyHovered
                                                      ? palette.accent
                                                      : palette.iconDefault,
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

                    // Memory-only Zero Disk Footer
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: palette.cardSurface,
                        border: Border(
                          top: BorderSide(color: palette.borderSubtle),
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
            ],
          ),
        ),
      ),
    );
  }
}
