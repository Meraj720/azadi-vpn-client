import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../platform/windows/windows_apps_scanner.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';
import 'azadi_formatters.dart';
import 'azadi_ui_primitives.dart';
import 'settings_components.dart';

/// Builds a concise single-line Split Tunneling status summary for Settings rows
/// (`Off`, `3 apps • 2 domains`, etc.).
String splitTunnelingSummaryLabel(
  AppSettings settings,
  AppLocalizations l10n, {
  required bool isFa,
}) {
  if (!settings.splitTunnelingEnabled) {
    return l10n.splitTunnelingOff;
  }
  final parts = <String>[
    if (settings.splitTunnelingApps.isNotEmpty)
      AzadiFormatters.localizeDigits(
        l10n.splitTunnelingCountApps(settings.splitTunnelingApps.length),
        isFa: isFa,
      ),
    if (settings.splitTunnelingDomains.isNotEmpty)
      AzadiFormatters.localizeDigits(
        l10n.splitTunnelingCountDomains(settings.splitTunnelingDomains.length),
        isFa: isFa,
      ),
    if (settings.splitTunnelingIps.isNotEmpty)
      AzadiFormatters.localizeDigits(
        l10n.splitTunnelingCountIps(settings.splitTunnelingIps.length),
        isFa: isFa,
      ),
  ];
  if (parts.isNotEmpty) {
    return parts.join(' • ');
  }
  return VpnOptionValidators.normalizeSplitTunnelingMode(
            settings.splitTunnelingMode,
          ) ==
          'only'
      ? l10n.splitTunnelingModeOnly
      : l10n.splitTunnelingModeBypass;
}

/// Opens the branded Split Tunneling configuration modal (`Apps` & `Domains & IPs`).
Future<void> showSplitTunnelingDialog(
  BuildContext context, {
  bool asBottomSheet = false,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => SplitTunnelingDialog(compact: asBottomSheet),
  );
}

class SplitTunnelingDialog extends ConsumerStatefulWidget {
  const SplitTunnelingDialog({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  ConsumerState<SplitTunnelingDialog> createState() =>
      _SplitTunnelingDialogState();
}

class _SplitTunnelingDialogState extends ConsumerState<SplitTunnelingDialog> {
  late bool _enabled;
  late String _mode;
  late List<String> _selectedApps;
  late List<String> _domains;
  late List<String> _ips;
  late bool _excludeLan;

  final Set<String> _customAppLowers = <String>{};
  final Map<String, Uint8List> _iconPngCache = <String, Uint8List>{};
  Map<String, String> _pendingServiceIconPaths = const <String, String>{};

  int _activeTab = 0; // 0 = Apps, 1 = Domains & IPs
  bool _loadingApps = false;
  bool _appsLoaded = false;
  bool _showBackgroundServices = false;
  bool _showManualExeBar = false;
  bool _saving = false;
  List<WindowsInstalledApp> _discoveredApps = const <WindowsInstalledApp>[];

  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _manualExeCtrl = TextEditingController();
  final TextEditingController _domainIpCtrl = TextEditingController();

  String _appSearchQuery = '';
  String? _exeError;
  String? _domainIpError;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(settingsProvider);
    _enabled = initial.splitTunnelingEnabled;
    _mode = VpnOptionValidators.normalizeSplitTunnelingMode(
      initial.splitTunnelingMode,
    );
    _selectedApps = initial.splitTunnelingApps.toList(growable: true);
    _domains = initial.splitTunnelingDomains.toList(growable: true);
    _ips = initial.splitTunnelingIps.toList(growable: true);
    _excludeLan = initial.splitTunnelingExcludeLan;
    _loadDiscoveredApps();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _manualExeCtrl.dispose();
    _domainIpCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDiscoveredApps() async {
    setState(() => _loadingApps = true);
    try {
      final apps = await ref
          .read(windowsAppsScannerProvider)
          .scanInstalledAndRunningApps();
      if (!mounted) return;
      final discoveredLowers =
          apps.map((a) => a.exeName.toLowerCase()).toSet();
      for (final sel in _selectedApps) {
        final lower = sel.toLowerCase();
        if (!discoveredLowers.contains(lower)) {
          _customAppLowers.add(lower);
        }
      }
      final priorityPaths = <String, String>{};
      final servicePaths = <String, String>{};
      for (final app in apps) {
        final path = app.exePath;
        if (path == null || path.isEmpty) continue;
        final lower = app.exeName.toLowerCase();
        if (app.isBackgroundService && !_isAppSelected(lower)) {
          servicePaths[lower] = path;
        } else {
          priorityPaths[lower] = path;
        }
      }
      _pendingServiceIconPaths = servicePaths;
      setState(() {
        _discoveredApps = apps;
        _loadingApps = false;
        _appsLoaded = true;
      });
      unawaited(_loadIconsBatch(priorityPaths));
    } on Object {
      if (!mounted) return;
      setState(() {
        _loadingApps = false;
        _appsLoaded = true;
      });
    }
  }

  Future<void> _loadIconsBatch(Map<String, String> exeNameToPath) async {
    final missing = <String, String>{};
    for (final entry in exeNameToPath.entries) {
      final key = entry.key.toLowerCase();
      if (!_iconPngCache.containsKey(key) && entry.value.isNotEmpty) {
        missing[key] = entry.value;
      }
    }
    if (missing.isEmpty) return;
    try {
      final loaded = await ref
          .read(windowsAppsScannerProvider)
          .loadAppIconsPng(missing);
      if (!mounted || loaded.isEmpty) return;
      setState(() {
        _iconPngCache.addAll(loaded);
      });
    } on Object {
      // Fall back cleanly to brand vector/emblem icons if extraction fails.
    }
  }

  void _playTap() {
    final settings = ref.read(settingsProvider);
    ref
        .read(audioServiceProvider)
        .playFireAndForget(AzadiSoundEffect.tap, settings: settings);
  }

  bool _isAppSelected(String exeName) {
    final lower = exeName.toLowerCase();
    return _selectedApps.any((a) => a.toLowerCase() == lower);
  }

  void _toggleApp(String exeName) {
    _playTap();
    final clean = VpnOptionValidators.normalizeProcessName(exeName);
    if (clean == null) return;
    final lower = clean.toLowerCase();
    setState(() {
      if (_isAppSelected(lower)) {
        _selectedApps.removeWhere((a) => a.toLowerCase() == lower);
      } else if (_selectedApps.length <
          VpnOptionValidators.maxSplitTunnelingApps) {
        _selectedApps.add(clean);
      }
    });
  }

  void _addCustomSelection(String cleanExe) {
    final lower = cleanExe.toLowerCase();
    final knownInScan = _discoveredApps.any(
      (a) => a.exeName.toLowerCase() == lower,
    );
    if (!knownInScan) {
      _customAppLowers.add(lower);
    }
    if (!_isAppSelected(cleanExe) &&
        _selectedApps.length < VpnOptionValidators.maxSplitTunnelingApps) {
      _selectedApps.add(cleanExe);
    }
  }

  void _addManualExe(AppLocalizations l10n) {
    final clean = VpnOptionValidators.normalizeProcessName(_manualExeCtrl.text);
    if (clean == null) {
      setState(() => _exeError = l10n.splitTunnelingInvalidExe);
      return;
    }
    _playTap();
    setState(() {
      _exeError = null;
      _manualExeCtrl.clear();
      _showManualExeBar = false;
      _addCustomSelection(clean);
    });
  }

  Future<void> _browseExe(AppLocalizations l10n) async {
    _playTap();
    final picked = await ref
        .read(windowsAppsScannerProvider)
        .pickExecutableWithPath(title: l10n.splitTunnelingAddExeButton);
    if (!mounted || picked == null) return;
    setState(() {
      _exeError = null;
      _showManualExeBar = false;
      _addCustomSelection(picked.exeName);
    });
    if (picked.exePath != null && picked.exePath!.isNotEmpty) {
      unawaited(
        _loadIconsBatch(<String, String>{
          picked.exeName.toLowerCase(): picked.exePath!,
        }),
      );
    }
  }

  void _removeCustomApp(String exeName) {
    _playTap();
    final lower = exeName.toLowerCase();
    setState(() {
      _customAppLowers.remove(lower);
      _selectedApps.removeWhere((a) => a.toLowerCase() == lower);
    });
  }

  void _clearActiveTabSelection() {
    _playTap();
    setState(() {
      if (_activeTab == 0) {
        _selectedApps.clear();
      } else {
        _domains.clear();
        _ips.clear();
      }
    });
  }

  void _addDomainOrIp(AppLocalizations l10n) {
    final raw = _domainIpCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _domainIpError = l10n.splitTunnelingInvalidDomainOrIp);
      return;
    }

    final cleanIp = VpnOptionValidators.normalizeIpCidrRule(raw);
    if (cleanIp != null) {
      _playTap();
      setState(() {
        _domainIpError = null;
        _domainIpCtrl.clear();
        if (!_ips.contains(cleanIp) &&
            _ips.length < VpnOptionValidators.maxSplitTunnelingRules) {
          _ips.insert(0, cleanIp);
        }
      });
      return;
    }

    final cleanDomain = VpnOptionValidators.normalizeDomainRule(raw);
    if (cleanDomain != null) {
      _playTap();
      setState(() {
        _domainIpError = null;
        _domainIpCtrl.clear();
        if (!_domains.contains(cleanDomain) &&
            _domains.length < VpnOptionValidators.maxSplitTunnelingRules) {
          _domains.insert(0, cleanDomain);
        }
      });
      return;
    }

    setState(() => _domainIpError = l10n.splitTunnelingInvalidDomainOrIp);
  }

  Future<void> _saveAndClose() async {
    if (_saving) return;
    setState(() => _saving = true);
    _playTap();

    final prev = ref.read(settingsProvider);
    final sanitizedApps = VpnOptionValidators.sanitizeProcessNames(_selectedApps);
    final sanitizedDomains = VpnOptionValidators.sanitizeDomainRules(_domains);
    final sanitizedIps = VpnOptionValidators.sanitizeIpCidrRules(_ips);

    final changed = prev.splitTunnelingEnabled != _enabled ||
        prev.splitTunnelingMode != _mode ||
        prev.splitTunnelingExcludeLan != _excludeLan ||
        !listEquals(prev.splitTunnelingApps, sanitizedApps) ||
        !listEquals(prev.splitTunnelingDomains, sanitizedDomains) ||
        !listEquals(prev.splitTunnelingIps, sanitizedIps);

    await ref.read(settingsProvider.notifier).setSplitTunnelingConfig(
          enabled: _enabled,
          mode: _mode,
          apps: sanitizedApps,
          domains: sanitizedDomains,
          ips: sanitizedIps,
          excludeLan: _excludeLan,
        );

    final vpnState = ref.read(vpnControllerProvider);
    if (changed && (vpnState.isConnected || vpnState.isConnecting)) {
      unawaited(
        ref.read(vpnControllerProvider.notifier).reconnectForSplitTunnelingChange(),
      );
    }

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  List<_SplitAppEntry> _allAppEntries() {
    final map = <String, _SplitAppEntry>{};
    for (final app in _discoveredApps) {
      map[app.exeName.toLowerCase()] = _SplitAppEntry(
        app: app,
        isCustom: false,
      );
    }
    for (final sel in _selectedApps) {
      final lower = sel.toLowerCase();
      map.putIfAbsent(
        lower,
        () => _SplitAppEntry(
          app: WindowsInstalledApp(
            exeName: sel,
            displayName: _stemTitle(sel),
            isRunning: false,
          ),
          isCustom: _appsLoaded || _customAppLowers.contains(lower),
        ),
      );
    }
    for (final customLower in _customAppLowers) {
      map.putIfAbsent(
        customLower,
        () => _SplitAppEntry(
          app: WindowsInstalledApp(
            exeName: customLower,
            displayName: _stemTitle(customLower),
            isRunning: false,
          ),
          isCustom: true,
        ),
      );
    }
    return map.values.toList(growable: false);
  }

  List<_SplitAppEntry> _visibleAppEntries(List<_SplitAppEntry> all) {
    final query = _appSearchQuery.trim().toLowerCase();
    final filtered = all.where((entry) {
      final app = entry.app;
      final selected = _isAppSelected(app.exeName);
      if (!_showBackgroundServices && app.isBackgroundService && !selected) {
        return false;
      }
      if (query.isEmpty) return true;
      return app.exeName.toLowerCase().contains(query) ||
          app.displayName.toLowerCase().contains(query);
    }).toList(growable: false);

    // Pinned selected apps stay at the top, followed alphabetically by name.
    filtered.sort((a, b) {
      final aSel = _isAppSelected(a.app.exeName);
      final bSel = _isAppSelected(b.app.exeName);
      if (aSel != bSel) return aSel ? -1 : 1;
      return a.app.displayName
          .toLowerCase()
          .compareTo(b.app.displayName.toLowerCase());
    });
    return filtered;
  }

  static String _stemTitle(String exeName) {
    final lower = exeName.toLowerCase();
    final stem =
        lower.endsWith('.exe') ? exeName.substring(0, exeName.length - 4) : exeName;
    if (stem.isEmpty) return exeName;
    return stem[0].toUpperCase() + stem.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final isNarrow = widget.compact || viewportWidth < 600;

    final showProxyNotice = !kIsWeb &&
        Platform.isWindows &&
        settings.windowsConnectionMode != WindowsConnectionMode.tun;

    final domainRulesCount =
        _domains.length + _ips.length + (_excludeLan ? 1 : 0);

    final footerText = _enabled
        ? AzadiFormatters.localizeDigits(
            l10n.splitTunnelingFooterSummary(
              _mode == 'only'
                  ? l10n.splitTunnelingFooterModeOnly
                  : l10n.splitTunnelingFooterModeBypass,
              _selectedApps.length,
              domainRulesCount,
            ),
            isFa: isFa,
          )
        : l10n.splitTunnelingFooterPaused;

    return Dialog(
      backgroundColor: palette.cardSurface.withValues(alpha: 0.0),
      surfaceTintColor: palette.cardSurface.withValues(alpha: 0.0),
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isNarrow ? 12 : 24,
        vertical: isNarrow ? 16 : 20,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 540,
          maxHeight: isNarrow
              ? (MediaQuery.sizeOf(context).height - 32).clamp(440, 740)
              : 700,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: palette.cardSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.borderStrong),
            boxShadow: [
              BoxShadow(
                color: (palette.isDark
                        ? const Color(0xFF020617)
                        : AzadiColors.navy900)
                    .withValues(alpha: palette.isDark ? 0.70 : 0.16),
                blurRadius: 54,
                offset: const Offset(0, 24),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context, l10n, palette),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(isNarrow ? 16 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildMasterAndModeCard(
                        context,
                        l10n,
                        palette,
                        showProxyNotice: showProxyNotice,
                      ),
                      const SizedBox(height: 16),
                      Expanded(
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 220),
                          opacity: _enabled ? 1.0 : 0.45,
                          child: IgnorePointer(
                            ignoring: !_enabled,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildUnderlineTabsBar(
                                  l10n,
                                  palette,
                                  isFa: isFa,
                                  isNarrow: isNarrow,
                                  domainRulesCount: domainRulesCount,
                                ),
                                const SizedBox(height: 12),
                                Expanded(
                                  child: _activeTab == 0
                                      ? _buildAppsTab(
                                          context,
                                          l10n,
                                          palette,
                                          isFa: isFa,
                                        )
                                      : _buildDomainsIpsTab(
                                          context,
                                          l10n,
                                          palette,
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _buildFooter(
                context,
                l10n,
                palette,
                footerText: footerText,
                isNarrow: isNarrow,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    AppLocalizations l10n,
    AzadiPaletteExtension palette,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: palette.borderStrong.withValues(alpha: 0.60),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: palette.isDark
                  ? palette.accent.withValues(alpha: 0.15)
                  : palette.ctaBackground.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: palette.activeBorder,
              ),
            ),
            alignment: Alignment.center,
            child: AzadiIcon(
              AzadiIconId.splitTunnel,
              size: 20,
              color: palette.accent,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.splitTunnelingTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.splitTunnelingSubtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: palette.textSub,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          AzadiHoverRegion(
            onTap: () => Navigator.of(context).pop(),
            borderRadius: BorderRadius.circular(6),
            builder: (context, hovered) => AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: hovered ? palette.softHover : palette.softHoverRest,
                borderRadius: BorderRadius.circular(6),
              ),
              alignment: Alignment.center,
              child: AzadiIcon(
                AzadiIconId.close,
                size: 14,
                color: hovered ? palette.textMain : palette.textSub,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMasterAndModeCard(
    BuildContext context,
    AppLocalizations l10n,
    AzadiPaletteExtension palette, {
    required bool showProxyNotice,
  }) {
    final activeStatusColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.isDark
            ? palette.canvasDeep.withValues(alpha: 0.55)
            : palette.canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: palette.borderStrong.withValues(alpha: 0.80),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            l10n.splitTunnelingEnableLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: palette.textMain,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _enabled
                                ? AzadiColors.statusConnected
                                    .withValues(alpha: palette.isDark ? 0.15 : 0.12)
                                : palette.cardHover,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _enabled
                                  ? AzadiColors.statusConnected
                                      .withValues(alpha: palette.isDark ? 0.30 : 0.25)
                                  : palette.borderStrong,
                            ),
                          ),
                          child: Text(
                            _enabled
                                ? l10n.splitTunnelingStatusActive
                                : l10n.splitTunnelingStatusPaused,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              height: 1.0,
                              color: _enabled
                                  ? activeStatusColor
                                  : palette.textSub,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _enabled
                          ? l10n.splitTunnelingHintActive
                          : l10n.splitTunnelingHintPaused,
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textSub,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              AzadiSwitchPill(
                value: _enabled,
                semanticLabel: l10n.splitTunnelingEnableLabel,
                onChanged: (v) {
                  _playTap();
                  setState(() => _enabled = v);
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: _enabled ? 1.0 : 0.45,
            child: IgnorePointer(
              ignoring: !_enabled,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _ModeChoiceCard(
                      title: l10n.splitTunnelingModeBypass,
                      subtitle: l10n.splitTunnelingModeBypassDesc,
                      selected: _mode == 'bypass',
                      onTap: () {
                        _playTap();
                        setState(() => _mode = 'bypass');
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ModeChoiceCard(
                      title: l10n.splitTunnelingModeOnly,
                      subtitle: l10n.splitTunnelingModeOnlyDesc,
                      selected: _mode == 'only',
                      onTap: () {
                        _playTap();
                        setState(() => _mode = 'only');
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (showProxyNotice) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AzadiColors.statusConnecting.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AzadiColors.statusConnecting.withValues(alpha: 0.30),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: AzadiIcon(
                      AzadiIconId.infoCircle,
                      size: 14,
                      color: palette.isDark
                          ? AzadiColors.statusConnecting
                          : const Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.splitTunnelingProxyNote,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.textMain,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUnderlineTabsBar(
    AppLocalizations l10n,
    AzadiPaletteExtension palette, {
    required bool isFa,
    required bool isNarrow,
    required int domainRulesCount,
  }) {
    final appsCountText =
        AzadiFormatters.localizeDigits('${_selectedApps.length}', isFa: isFa);
    final domainsCountText =
        AzadiFormatters.localizeDigits('$domainRulesCount', isFa: isFa);

    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: palette.borderStrong.withValues(alpha: 0.70),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _UnderlineTabButton(
                    label: l10n.splitTunnelingTabApps,
                    countLabel: appsCountText,
                    selected: _activeTab == 0,
                    onTap: () {
                      _playTap();
                      setState(() => _activeTab = 0);
                    },
                  ),
                  SizedBox(width: isNarrow ? 14 : 20),
                  _UnderlineTabButton(
                    label: l10n.splitTunnelingTabDomainsIps,
                    countLabel: domainsCountText,
                    selected: _activeTab == 1,
                    onTap: () {
                      _playTap();
                      setState(() => _activeTab = 1);
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          AzadiHoverRegion(
            onTap: _clearActiveTabSelection,
            borderRadius: BorderRadius.circular(6),
            builder: (context, hovered) => Padding(
              padding: const EdgeInsets.only(bottom: 10, left: 4, right: 4),
              child: Text(
                l10n.splitTunnelingClearSelected,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: hovered ? palette.accent : palette.textSub,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppsTab(
    BuildContext context,
    AppLocalizations l10n,
    AzadiPaletteExtension palette, {
    required bool isFa,
  }) {
    final allEntries = _allAppEntries();
    final serviceCount =
        allEntries.where((e) => e.app.isBackgroundService).length;
    final entries = _visibleAppEntries(allEntries);
    final canBrowseNative = !kIsWeb && Platform.isWindows;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _appSearchQuery = v),
                  style: TextStyle(fontSize: 13, color: palette.textMain),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: l10n.splitTunnelingSearchAppsHint,
                    hintStyle:
                        TextStyle(fontSize: 12.5, color: palette.textMuted),
                    filled: true,
                    fillColor: palette.isDark
                        ? palette.canvasDeep.withValues(alpha: 0.70)
                        : palette.canvas,
                    prefixIcon: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: AzadiIcon(
                        AzadiIconId.search,
                        size: 16,
                        color: palette.textSub,
                      ),
                    ),
                    prefixIconConstraints:
                        const BoxConstraints(minWidth: 36, minHeight: 36),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: palette.borderStrong),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: palette.borderStrong),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: palette.accent),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _StitchPlusActionButton(
              label: l10n.splitTunnelingAddExeButton,
              onPressed: () {
                _playTap();
                setState(() {
                  _showManualExeBar = !_showManualExeBar;
                  _exeError = null;
                });
              },
            ),
          ],
        ),
        if (_showManualExeBar) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: palette.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.borderStrong),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: _manualExeCtrl,
                          onSubmitted: (_) => _addManualExe(l10n),
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 12.5,
                            color: palette.textMain,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: l10n.splitTunnelingEnterExeHint,
                            hintStyle: TextStyle(
                              fontSize: 12,
                              color: palette.textMuted,
                            ),
                            filled: true,
                            fillColor: palette.cardSurface,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 9,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide:
                                  BorderSide(color: palette.borderStrong),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide:
                                  BorderSide(color: palette.borderStrong),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AzadiSecondaryActionButton(
                      label: l10n.splitTunnelingAddRuleButton,
                      onPressed: () => _addManualExe(l10n),
                    ),
                    if (canBrowseNative) ...[
                      const SizedBox(width: 6),
                      AzadiSecondaryActionButton(
                        label: l10n.splitTunnelingBrowseExeButton,
                        onPressed: () => _browseExe(l10n),
                      ),
                    ],
                  ],
                ),
                if (_exeError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _exeError!,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AzadiColors.statusError,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: palette.isDark
                  ? palette.canvasDeep.withValues(alpha: 0.45)
                  : palette.canvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: palette.borderStrong.withValues(alpha: 0.80),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: _loadingApps && entries.isEmpty
                ? Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(palette.accent),
                      ),
                    ),
                  )
                : entries.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            l10n.splitTunnelingNoAppsFound,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: palette.textSub,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => Divider(
                          height: 1,
                          thickness: 1,
                          color: palette.borderStrong.withValues(alpha: 0.55),
                        ),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final app = entry.app;
                          final selected = _isAppSelected(app.exeName);
                          return _SplitAppRow(
                            app: app,
                            selected: selected,
                            isCustom: entry.isCustom,
                            iconPngBytes:
                                _iconPngCache[app.exeName.toLowerCase()],
                            l10n: l10n,
                            onTap: () => _toggleApp(app.exeName),
                            onRemoveCustom: entry.isCustom
                                ? () => _removeCustomApp(app.exeName)
                                : null,
                          );
                        },
                      ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: AzadiHoverRegion(
                onTap: () {
                  _playTap();
                  final next = !_showBackgroundServices;
                  setState(() => _showBackgroundServices = next);
                  if (next && _pendingServiceIconPaths.isNotEmpty) {
                    unawaited(_loadIconsBatch(_pendingServiceIconPaths));
                  }
                },
                borderRadius: BorderRadius.circular(6),
                builder: (context, hovered) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: _showBackgroundServices
                            ? palette.ctaBackground
                            : (palette.isDark
                                ? palette.canvasDeep
                                : palette.cardSurface),
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: _showBackgroundServices
                              ? palette.ctaBackground
                              : palette.borderStrong,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: _showBackgroundServices
                          ? AzadiIcon(
                              AzadiIconId.check,
                              size: 10,
                              color: palette.onCta,
                            )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        AzadiFormatters.localizeDigits(
                          l10n.splitTunnelingShowServicesCount(serviceCount),
                          isFa: isFa,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: hovered ? palette.textMain : palette.textSub,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                l10n.splitTunnelingPinnedNote,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 11,
                  color: palette.textMuted,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDomainsIpsTab(
    BuildContext context,
    AppLocalizations l10n,
    AzadiPaletteExtension palette,
  ) {
    final combined = <({bool isIp, String value})>[
      for (final d in _domains) (isIp: false, value: d),
      for (final ip in _ips) (isIp: true, value: ip),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Quick LAN Bypass Toggle Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: palette.isDark
                ? palette.canvasDeep.withValues(alpha: 0.55)
                : palette.canvas,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: palette.borderStrong.withValues(alpha: 0.80),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.splitTunnelingExcludeLanTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.textMain,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        '10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 11,
                          color: palette.textSub,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              AzadiSwitchPill(
                value: _excludeLan,
                semanticLabel: l10n.splitTunnelingExcludeLanTitle,
                onChanged: (v) {
                  _playTap();
                  setState(() => _excludeLan = v);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 36,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _domainIpCtrl,
                    onSubmitted: (_) => _addDomainOrIp(l10n),
                    onChanged: (_) {
                      if (_domainIpError != null) {
                        setState(() => _domainIpError = null);
                      }
                    },
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 12,
                      color: palette.textMain,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: l10n.splitTunnelingDomainIpHint,
                      hintStyle: TextStyle(
                        fontSize: 12,
                        color: palette.textMuted,
                      ),
                      filled: true,
                      fillColor: palette.isDark
                          ? palette.canvasDeep.withValues(alpha: 0.70)
                          : palette.canvas,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: palette.borderStrong),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: palette.borderStrong),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: palette.accent),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _StitchPlusActionButton(
              label: l10n.splitTunnelingAddRuleButton,
              onPressed: () => _addDomainOrIp(l10n),
            ),
          ],
        ),
        if (_domainIpError != null) ...[
          const SizedBox(height: 6),
          Text(
            _domainIpError!,
            style: const TextStyle(
              fontSize: 11.5,
              color: AzadiColors.statusError,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: palette.isDark
                  ? palette.canvasDeep.withValues(alpha: 0.45)
                  : palette.canvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: palette.borderStrong.withValues(alpha: 0.80),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: combined.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        l10n.splitTunnelingNoDomainIpRules,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSub,
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: combined.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      thickness: 1,
                      color: palette.borderStrong.withValues(alpha: 0.55),
                    ),
                    itemBuilder: (context, index) {
                      final entry = combined[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Directionality(
                                      textDirection: TextDirection.ltr,
                                      child: Text(
                                        entry.value,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'JetBrains Mono',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: palette.textMain,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.cardHover,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: palette.borderStrong,
                                      ),
                                    ),
                                    child: Text(
                                      entry.isIp
                                          ? l10n.splitTunnelingRuleTypeIp
                                          : l10n.splitTunnelingRuleTypeDomain,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: palette.textSub,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            AzadiHoverRegion(
                              onTap: () {
                                _playTap();
                                setState(() {
                                  if (entry.isIp) {
                                    _ips.remove(entry.value);
                                  } else {
                                    _domains.remove(entry.value);
                                  }
                                });
                              },
                              borderRadius: BorderRadius.circular(6),
                              builder: (context, hovered) => AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                curve: Curves.easeOut,
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: hovered
                                      ? AzadiColors.statusError
                                          .withValues(alpha: 0.12)
                                      : AzadiColors.statusError
                                          .withValues(alpha: 0.0),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                alignment: Alignment.center,
                                child: AzadiIcon(
                                  AzadiIconId.close,
                                  size: 13,
                                  color: hovered
                                      ? AzadiColors.statusError
                                      : palette.textSub,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildFooter(
    BuildContext context,
    AppLocalizations l10n,
    AzadiPaletteExtension palette, {
    required String footerText,
    required bool isNarrow,
  }) {
    final actionsRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AzadiSecondaryActionButton(
          label: l10n.splitTunnelingCancelButton,
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: 8),
        AzadiHoverRegion(
          onTap: _saving ? null : _saveAndClose,
          borderRadius: BorderRadius.circular(8),
          builder: (context, hovered) {
            final hoverBg = Color.lerp(
              palette.ctaBackground,
              Colors.black,
              palette.isDark ? 0.12 : 0.14,
            )!;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: hovered ? hoverBg : palette.ctaBackground,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: Text(
                l10n.splitTunnelingSaveButton,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: palette.onCta,
                ),
              ),
            );
          },
        ),
      ],
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isNarrow ? 16 : 20,
        vertical: 14,
      ),
      decoration: BoxDecoration(
        color: palette.isDark
            ? palette.canvasDeep.withValues(alpha: 0.65)
            : palette.canvas,
        border: Border(
          top: BorderSide(
            color: palette.borderStrong.withValues(alpha: 0.60),
          ),
        ),
      ),
      child: isNarrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  footerText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: palette.textSub),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: actionsRow,
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Text(
                    footerText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: palette.textSub),
                  ),
                ),
                const SizedBox(width: 12),
                actionsRow,
              ],
            ),
    );
  }
}

class _SplitAppEntry {
  const _SplitAppEntry({
    required this.app,
    required this.isCustom,
  });

  final WindowsInstalledApp app;
  final bool isCustom;
}

class _ModeChoiceCard extends StatelessWidget {
  const _ModeChoiceCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final activeBg = palette.isDark
        ? palette.accent.withValues(alpha: 0.10)
        : AzadiColors.primary50;
    final idleBg = palette.isDark
        ? palette.cardSurface.withValues(alpha: 0.60)
        : palette.cardSurface;

    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: AzadiHoverRegion(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        builder: (context, hovered) {
          final bg = selected
              ? activeBg
              : (hovered ? palette.cardSurfaceHover : idleBg);
          final borderColor = selected
              ? palette.accent.withValues(alpha: 0.60)
              : (hovered
                  ? palette.accent.withValues(alpha: 0.35)
                  : palette.borderStrong);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: palette.textMain,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.3,
                          color: palette.textSub,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 16,
                  height: 16,
                  margin: const EdgeInsets.only(top: 2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      width: 2,
                      color: selected ? palette.accent : palette.borderStrong,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected
                          ? palette.accent
                          : palette.accent.withValues(alpha: 0.0),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _UnderlineTabButton extends StatelessWidget {
  const _UnderlineTabButton({
    required this.label,
    required this.countLabel,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String countLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final badgeBg = selected
        ? palette.accent.withValues(alpha: palette.isDark ? 0.15 : 0.10)
        : palette.cardHover;

    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      builder: (context, hovered) {
        final labelColor = selected
            ? palette.accent
            : (hovered ? palette.textMain : palette.textSub);
        return IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: labelColor,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        countLabel,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 11,
                          height: 1.0,
                          fontWeight: FontWeight.w600,
                          color: selected ? palette.accent : palette.textSub,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: 2,
                decoration: BoxDecoration(
                  color: selected
                      ? palette.accent
                      : palette.accent.withValues(alpha: 0.0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StitchPlusActionButton extends StatelessWidget {
  const _StitchPlusActionButton({
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiHoverRegion(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: palette.cardHover,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: hovered
                ? palette.accent.withValues(alpha: 0.50)
                : palette.borderStrong,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AzadiIcon(
              AzadiIconId.plus,
              size: 13,
              color: palette.accent,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: palette.textMain,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SplitAppRow extends StatelessWidget {
  const _SplitAppRow({
    required this.app,
    required this.selected,
    required this.isCustom,
    required this.l10n,
    required this.onTap,
    this.iconPngBytes,
    this.onRemoveCustom,
  });

  final WindowsInstalledApp app;
  final bool selected;
  final bool isCustom;
  final Uint8List? iconPngBytes;
  final AppLocalizations l10n;
  final VoidCallback onTap;
  final VoidCallback? onRemoveCustom;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final selectedRest = palette.accent.withValues(alpha: 0.06);
    final selectedHover = palette.accent.withValues(alpha: 0.11);

    return AzadiHoverRegion(
      onTap: onTap,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        color: selected
            ? (hovered ? selectedHover : selectedRest)
            : (hovered ? palette.softHover : palette.softHoverRest),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            _SplitCheckBox(checked: selected),
            const SizedBox(width: 12),
            _AppLeadingBadge(
              exeName: app.exeName,
              isService: app.isBackgroundService,
              iconPngBytes: iconPngBytes,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          app.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: palette.textMain,
                            height: 1.2,
                          ),
                        ),
                      ),
                      if (isCustom) ...[
                        const SizedBox(width: 6),
                        _MiniKindTag(
                          label: l10n.splitTunnelingBadgeCustom,
                          muted: false,
                        ),
                      ],
                      if (app.isBackgroundService) ...[
                        const SizedBox(width: 6),
                        _MiniKindTag(
                          label: l10n.splitTunnelingBadgeService,
                          muted: true,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      app.exeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 11,
                        color: palette.textSub,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (app.isRunning)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AzadiColors.statusConnected,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l10n.splitTunnelingRunningBadge,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.textSub,
                    ),
                  ),
                ],
              )
            else
              Text(
                l10n.splitTunnelingInstalledBadge,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: palette.textMuted,
                ),
              ),
            if (onRemoveCustom != null) ...[
              const SizedBox(width: 6),
              AzadiHoverRegion(
                onTap: onRemoveCustom,
                borderRadius: BorderRadius.circular(5),
                builder: (context, closeHover) => AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: closeHover
                        ? AzadiColors.statusError.withValues(alpha: 0.12)
                        : AzadiColors.statusError.withValues(alpha: 0.0),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  alignment: Alignment.center,
                  child: AzadiIcon(
                    AzadiIconId.close,
                    size: 11,
                    color: closeHover
                        ? AzadiColors.statusError
                        : palette.textSub,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AppLeadingBadge extends StatelessWidget {
  const _AppLeadingBadge({
    required this.exeName,
    required this.isService,
    this.iconPngBytes,
  });

  final String exeName;
  final bool isService;
  final Uint8List? iconPngBytes;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final bytes = iconPngBytes;
    if (bytes != null && bytes.isNotEmpty) {
      return SizedBox(
        width: 28,
        height: 28,
        child: Center(
          child: Image.memory(
            bytes,
            width: 24,
            height: 24,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
          ),
        ),
      );
    }

    final brandSvg = _knownAppSvgForExe(exeName.toLowerCase());
    if (brandSvg != null) {
      return SizedBox(
        width: 28,
        height: 28,
        child: Center(
          child: SvgPicture.string(
            brandSvg,
            width: 24,
            height: 24,
          ),
        ),
      );
    }

    if (isService) {
      return Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: palette.cardHover,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: palette.borderStrong),
        ),
        alignment: Alignment.center,
        child: AzadiIcon(
          AzadiIconId.settings,
          size: 15,
          color: palette.textSub,
        ),
      );
    }

    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: palette.cardHover,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: palette.borderStrong),
      ),
      alignment: Alignment.center,
      child: AzadiIcon(
        AzadiIconId.tunMode,
        size: 15,
        color: palette.accent,
      ),
    );
  }

  static String? _knownAppSvgForExe(String lower) {
    return switch (lower) {
      'chrome.exe' => '''
<svg viewBox="0 0 24 24">
  <circle cx="12" cy="12" r="10" fill="#34A853"/>
  <path d="M2.6 7.5A10 10 0 0 1 20.66 7H12A5 5 0 0 0 7.67 14.5Z" fill="#EA4335"/>
  <path d="M12 7H20.66A10 10 0 0 1 12.6 22L16.3 14.5A5 5 0 0 0 12 7Z" fill="#FBBC05"/>
  <circle cx="12" cy="12" r="4.8" fill="#FFFFFF"/>
  <circle cx="12" cy="12" r="3.7" fill="#1A73E8"/>
</svg>''',
      'spotify.exe' => '''
<svg viewBox="0 0 24 24">
  <circle cx="12" cy="12" r="10" fill="#1DB954"/>
  <path d="M7.1 9.7C10.5 8.7 14.5 9 17.3 10.7" stroke="#090E1C" stroke-width="1.7" stroke-linecap="round" fill="none"/>
  <path d="M8 12.6C10.8 11.8 13.9 12.1 16.2 13.5" stroke="#090E1C" stroke-width="1.45" stroke-linecap="round" fill="none"/>
  <path d="M8.9 15.4C11.1 14.8 13.4 15 15.2 16.1" stroke="#090E1C" stroke-width="1.25" stroke-linecap="round" fill="none"/>
</svg>''',
      'discord.exe' => '''
<svg viewBox="0 0 24 24">
  <rect x="2" y="2" width="20" height="20" rx="5.5" fill="#5865F2"/>
  <path d="M16.94 7.77a11.3 11.3 0 0 0-2.79-.86l-.14.28a10.4 10.4 0 0 0-4.02 0l-.14-.28a11.3 11.3 0 0 0-2.79.86C5.3 10.4 4.82 12.97 5.06 15.5a11.4 11.4 0 0 0 3.42 1.72l.42-.68a7.4 7.4 0 0 1-1.16-.56l.28-.21a8.1 8.1 0 0 0 7.96 0l.28.21c-.37.22-.76.4-1.16.56l.42.68a11.4 11.4 0 0 0 3.42-1.72c.28-2.93-.48-5.48-2-7.73Z" fill="#FFFFFF"/>
  <circle cx="9.7" cy="12.6" r="1.15" fill="#5865F2"/>
  <circle cx="14.3" cy="12.6" r="1.15" fill="#5865F2"/>
</svg>''',
      'steam.exe' => '''
<svg viewBox="0 0 24 24">
  <circle cx="12" cy="12" r="10" fill="#1B2838"/>
  <path d="M2.2 12.8L8.4 15.4" stroke="#FFFFFF" stroke-width="2.2" stroke-linecap="round"/>
  <path d="M8.8 15.1L13.6 9.8" stroke="#FFFFFF" stroke-width="2" stroke-linecap="round"/>
  <circle cx="14.6" cy="9.4" r="3" fill="#1B2838" stroke="#FFFFFF" stroke-width="1.5"/>
  <circle cx="14.6" cy="9.4" r="1.2" fill="#FFFFFF"/>
  <circle cx="8.5" cy="15.2" r="2.2" fill="#1B2838" stroke="#FFFFFF" stroke-width="1.4"/>
</svg>''',
      'code.exe' => '''
<svg viewBox="0 0 24 24">
  <path d="M16.8 3.6L20 5.2V18.8L16.8 20.4L8.6 13.6L5.2 16.2L3.6 15.3V8.7L5.2 7.8L8.6 10.4L16.8 3.6ZM16.8 7.3L11.2 12L16.8 16.7V7.3Z" fill="#1F9CF0"/>
</svg>''',
      'firefox.exe' => '''
<svg viewBox="0 0 24 24">
  <circle cx="12" cy="12" r="9.5" fill="#592ACB"/>
  <path d="M18.6 7.4C17.2 5.4 14.9 4.2 12.3 4.2C7.8 4.2 4.2 7.8 4.2 12.3C4.2 16.8 7.8 20.4 12.3 20.4C16.2 20.4 19.5 17.6 20.2 13.9C18.6 15.4 16.1 15.9 13.9 15C11.4 14 10.2 11.2 11.2 8.7C11.6 7.7 12.3 6.9 13.2 6.4C14.9 5.5 17 6 18.6 7.4Z" fill="#00DDFF"/>
</svg>''',
      'telegram.exe' => '''
<svg viewBox="0 0 24 24">
  <circle cx="12" cy="12" r="10" fill="#26A5E4"/>
  <path d="M16.9 8.1 6.7 12c-.7.3-.7.7-.1.9l2.6.8 6-3.8c.3-.2.5-.1.3.1l-4.9 4.4-.2 2.7c.3 0 .4-.1.6-.3l1.3-1.3 2.7 2c.5.3.9.1 1-.5l1.8-8.3c.2-.7-.3-1-.9-.6Z" fill="#FFFFFF"/>
</svg>''',
      'whatsapp.exe' => '''
<svg viewBox="0 0 24 24">
  <circle cx="12" cy="12" r="10" fill="#25D366"/>
  <path d="M16.5 14.4c-.2-.1-1.4-.7-1.6-.8-.2-.1-.4-.1-.5.1-.2.2-.6.8-.7.9-.1.1-.3.2-.5.1-1-.5-1.9-1.2-2.6-2.2-.1-.2 0-.4.1-.5l.4-.5c.1-.1.2-.3.2-.4s0-.3-.1-.4c-.1-.1-.5-1.3-.7-1.7-.2-.4-.4-.4-.5-.4h-.5c-.2 0-.4.1-.6.3-.6.6-.9 1.4-.9 2.2 0 1.3.9 2.6 1 2.7.1.2 1.8 2.8 4.4 3.9 1.6.7 2.2.7 3 .6.5-.1 1.4-.6 1.6-1.1.2-.6.2-1 .1-1.1-.1-.1-.3-.2-.5-.3Z" fill="#FFFFFF"/>
</svg>''',
      _ => null,
    };
  }
}

class _MiniKindTag extends StatelessWidget {
  const _MiniKindTag({
    required this.label,
    required this.muted,
  });

  final String label;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: palette.cardHover,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: palette.borderStrong),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          height: 1.0,
          fontWeight: FontWeight.w600,
          color: muted ? palette.textMuted : palette.textSub,
        ),
      ),
    );
  }
}

class _SplitCheckBox extends StatelessWidget {
  const _SplitCheckBox({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: checked
            ? palette.ctaBackground
            : (palette.isDark ? palette.canvasDeep : palette.cardSurface),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: checked ? palette.ctaBackground : palette.borderStrong,
        ),
      ),
      alignment: Alignment.center,
      child: checked
          ? AzadiIcon(
              AzadiIconId.check,
              size: 11,
              color: palette.onCta,
            )
          : null,
    );
  }
}
