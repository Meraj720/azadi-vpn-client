import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../platform/android/android_vpn_bridge.dart';
import '../../platform/android/android_vpn_engine_adapter.dart';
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
  if (asBottomSheet) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (ctx) => const SplitTunnelingDialog(compact: true),
      ),
    );
  }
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
  List<String> _pendingAndroidServicePackages = const <String>[];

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

  bool get _isAndroid => VpnOptionValidators.isAndroidPlatform;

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
    if (_isAndroid) {
      final bridge = ref.read(androidVpnBridgeProvider);
      _iconPngCache.addAll(bridge.cachedIcons);
      final cachedAndroid = bridge.cachedInstalledApps;
      if (cachedAndroid != null && cachedAndroid.isNotEmpty) {
        final mapped = _mapAndroidApps(cachedAndroid);
        _discoveredApps = mapped;
        _appsLoaded = true;
        _markMissingSelectedAsCustom(mapped);
        _scheduleAndroidIconLoading(mapped);
      }
      _loadDiscoveredApps(
        silentRefresh: cachedAndroid != null && cachedAndroid.isNotEmpty,
      );
    } else {
      final scanner = ref.read(windowsAppsScannerProvider);
      final cachedApps = scanner.cachedApps;
      if (cachedApps != null && cachedApps.isNotEmpty) {
        _discoveredApps = cachedApps;
        _appsLoaded = true;
        _iconPngCache.addAll(scanner.cachedIcons);
        _markMissingSelectedAsCustom(cachedApps);
      }
      _loadDiscoveredApps(
        silentRefresh: cachedApps != null && cachedApps.isNotEmpty,
      );
    }
  }

  List<WindowsInstalledApp> _mapAndroidApps(List<AndroidInstalledApp> apps) {
    return apps
        .map(
          (a) => WindowsInstalledApp(
            exeName: a.packageName,
            displayName: a.appName,
            isRunning: false,
            isBackgroundService: a.isSystemApp,
          ),
        )
        .toList(growable: false);
  }

  void _markMissingSelectedAsCustom(List<WindowsInstalledApp> apps) {
    final discoveredLowers = apps.map((a) => a.exeName.toLowerCase()).toSet();
    for (final sel in _selectedApps) {
      final lower = sel.toLowerCase();
      if (!discoveredLowers.contains(lower)) {
        _customAppLowers.add(lower);
      }
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _manualExeCtrl.dispose();
    _domainIpCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDiscoveredApps({bool silentRefresh = false}) async {
    if (!silentRefresh) {
      setState(() => _loadingApps = true);
    }
    try {
      if (_isAndroid) {
        final androidApps =
            await ref.read(androidVpnBridgeProvider).getInstalledApps();
        if (!mounted) return;
        final mapped = _mapAndroidApps(androidApps);
        _markMissingSelectedAsCustom(mapped);
        setState(() {
          _discoveredApps = mapped;
          _loadingApps = false;
          _appsLoaded = true;
        });
        _scheduleAndroidIconLoading(mapped);
        return;
      }

      final apps = await ref
          .read(windowsAppsScannerProvider)
          .scanInstalledAndRunningApps();
      if (!mounted) return;
      _markMissingSelectedAsCustom(apps);
      final priorityPaths = <String, String>{};
      final secondaryPaths = <String, String>{};
      final servicePaths = <String, String>{};
      for (final app in apps) {
        final path = app.exePath;
        if (path == null || path.isEmpty) continue;
        final lower = app.exeName.toLowerCase();
        if (_iconPngCache.containsKey(lower)) continue;
        if (app.isBackgroundService && !_isAppSelected(lower)) {
          servicePaths[lower] = path;
        } else if (priorityPaths.length < 36 || _isAppSelected(lower)) {
          priorityPaths[lower] = path;
        } else {
          secondaryPaths[lower] = path;
        }
      }
      _pendingServiceIconPaths = servicePaths;
      setState(() {
        _discoveredApps = apps;
        _loadingApps = false;
        _appsLoaded = true;
      });
      unawaited(_loadPriorityThenRemainingIcons(priorityPaths, secondaryPaths));
    } on Object {
      if (!mounted) return;
      setState(() {
        _loadingApps = false;
        _appsLoaded = true;
      });
    }
  }

  void _scheduleAndroidIconLoading(List<WindowsInstalledApp> apps) {
    final priority = <String>[];
    final secondary = <String>[];
    final systemPkgs = <String>[];
    for (final app in apps) {
      final pkg = app.exeName;
      final lower = pkg.toLowerCase();
      if (_iconPngCache.containsKey(lower)) continue;
      if (app.isBackgroundService && !_isAppSelected(lower)) {
        systemPkgs.add(pkg);
      } else if (priority.length < 24 || _isAppSelected(lower)) {
        priority.add(pkg);
      } else {
        secondary.add(pkg);
      }
    }
    _pendingAndroidServicePackages = systemPkgs;
    if (priority.isNotEmpty || secondary.isNotEmpty) {
      unawaited(_loadAndroidPriorityThenSecondary(priority, secondary));
    }
  }

  Future<void> _loadAndroidPriorityThenSecondary(
    List<String> priority,
    List<String> secondary,
  ) async {
    if (priority.isNotEmpty) {
      await _loadAndroidIconsBatch(priority);
    }
    if (mounted && secondary.isNotEmpty) {
      await _loadAndroidIconsBatch(secondary);
    }
  }

  Future<void> _loadAndroidIconsBatch(List<String> packages) async {
    final missing = packages
        .where((p) => p.isNotEmpty && !_iconPngCache.containsKey(p.toLowerCase()))
        .toList(growable: false);
    if (missing.isEmpty) return;
    try {
      final loaded =
          await ref.read(androidVpnBridgeProvider).loadAppIconsPng(missing);
      if (!mounted || loaded.isEmpty) return;
      setState(() {
        _iconPngCache.addAll(loaded);
      });
    } on Object {
      // Fall back cleanly to brand vector icon if extraction fails.
    }
  }

  Future<void> _loadPriorityThenRemainingIcons(
    Map<String, String> priorityPaths,
    Map<String, String> secondaryPaths,
  ) async {
    if (priorityPaths.isNotEmpty) {
      await _loadIconsBatch(priorityPaths);
    }
    if (mounted && secondaryPaths.isNotEmpty) {
      await _loadIconsBatch(secondaryPaths);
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
    final clean = _isAndroid
        ? VpnOptionValidators.normalizeAndroidPackageName(exeName)
        : VpnOptionValidators.normalizeProcessName(exeName);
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
    final sanitizedApps = VpnOptionValidators.sanitizeSplitTunnelingAppsForPlatform(
      _selectedApps,
      isAndroid: _isAndroid,
    );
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
    if (lower.endsWith('.exe')) {
      final stem = exeName.substring(0, exeName.length - 4);
      if (stem.isEmpty) return exeName;
      return stem[0].toUpperCase() + stem.substring(1);
    }
    final dotIdx = exeName.lastIndexOf('.');
    final stem = dotIdx >= 0 && dotIdx + 1 < exeName.length
        ? exeName.substring(dotIdx + 1)
        : exeName;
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

    final mainBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.compact)
          _buildMobileHeader(context, l10n, palette, isFa: isFa)
        else
          _buildHeader(context, l10n, palette),
        Expanded(
          child: Padding(
            padding: EdgeInsets.all(widget.compact ? 14 : (isNarrow ? 16 : 20)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildMasterAndModeCard(
                  context,
                  l10n,
                  palette,
                  isFa: isFa,
                  showProxyNotice: showProxyNotice,
                ),
                SizedBox(height: widget.compact ? 12 : 16),
                Expanded(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 220),
                    opacity: _enabled ? 1.0 : (palette.isDark ? 0.45 : 0.72),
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
    );

    if (widget.compact) {
      return Scaffold(
        backgroundColor: palette.canvas,
        body: SafeArea(
          bottom: false,
          child: mainBody,
        ),
      );
    }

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
          child: mainBody,
        ),
      ),
    );
  }

  Widget _buildMobileHeader(
    BuildContext context,
    AppLocalizations l10n,
    AzadiPaletteExtension palette, {
    required bool isFa,
  }) {
    final activeStatusColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);
    final statusLabel = _enabled
        ? l10n.splitTunnelingStatusActive
        : (isFa ? 'خاموش' : 'Off');

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
      decoration: BoxDecoration(
        color: palette.canvas.withValues(alpha: 0.96),
        border: Border(
          bottom: BorderSide(
            color: palette.borderStrong.withValues(alpha: 0.70),
          ),
        ),
      ),
      child: Row(
        children: [
          AzadiHoverRegion(
            onTap: () => Navigator.of(context).maybePop(),
            borderRadius: BorderRadius.circular(8),
            builder: (context, hovered) => AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: hovered ? palette.softHover : palette.softHoverRest,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: Transform.flip(
                flipX: true,
                child: AzadiIcon(
                  AzadiIconId.chevronForward,
                  size: 18,
                  color: hovered ? palette.textMain : palette.textSub,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: palette.isDark
                  ? palette.accent.withValues(alpha: 0.15)
                  : palette.ctaBackground.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.activeBorder),
            ),
            alignment: Alignment.center,
            child: AzadiIcon(
              AzadiIconId.splitTunnel,
              size: 16,
              color: palette.accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isFa ? 'تونل تقسیم‌شده' : l10n.splitTunnelingTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                color: palette.textMain,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: _enabled
                  ? AzadiColors.statusConnected
                      .withValues(alpha: palette.isDark ? 0.15 : 0.12)
                  : palette.cardSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: _enabled
                    ? AzadiColors.statusConnected
                        .withValues(alpha: palette.isDark ? 0.30 : 0.25)
                    : palette.borderStrong,
              ),
            ),
            child: Text(
              statusLabel,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1.0,
                color: _enabled ? activeStatusColor : palette.textMuted,
              ),
            ),
          ),
        ],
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
    required bool isFa,
    required bool showProxyNotice,
  }) {
    final activeStatusColor = palette.isDark
        ? AzadiColors.statusConnected
        : const Color(0xFF047857);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: widget.compact
            ? palette.cardSurface
            : (palette.isDark
                ? palette.canvasDeep.withValues(alpha: 0.55)
                : palette.canvas),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: widget.compact
              ? palette.borderStrong
              : palette.borderStrong.withValues(alpha: 0.80),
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
                        if (!widget.compact) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _enabled
                                  ? AzadiColors.statusConnected.withValues(
                                      alpha: palette.isDark ? 0.15 : 0.12,
                                    )
                                  : palette.cardHover,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: _enabled
                                    ? AzadiColors.statusConnected.withValues(
                                        alpha: palette.isDark ? 0.30 : 0.25,
                                      )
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
            opacity: _enabled ? 1.0 : (palette.isDark ? 0.45 : 0.72),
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

    final tabsList = <Widget>[
      _UnderlineTabButton(
        label: l10n.splitTunnelingTabApps,
        countLabel: appsCountText,
        selected: _activeTab == 0,
        compact: isNarrow,
        isFa: isFa,
        onTap: () {
          _playTap();
          setState(() => _activeTab = 0);
        },
      ),
      _UnderlineTabButton(
        label: l10n.splitTunnelingTabDomainsIps,
        countLabel: domainsCountText,
        selected: _activeTab == 1,
        compact: isNarrow,
        isFa: isFa,
        onTap: () {
          _playTap();
          setState(() => _activeTab = 1);
        },
      ),
    ];

    final clearAction = AzadiHoverRegion(
      onTap: _clearActiveTabSelection,
      borderRadius: BorderRadius.circular(6),
      builder: (context, hovered) => Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 2, right: 2),
        child: Text(
          l10n.splitTunnelingClearSelected,
          style: TextStyle(
            fontSize: isNarrow ? 11.5 : 12,
            letterSpacing: isFa ? 0 : null,
            fontWeight: FontWeight.w600,
            color: hovered ? palette.accent : palette.textSub,
          ),
        ),
      ),
    );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: palette.borderStrong.withValues(alpha: 0.70),
          ),
        ),
      ),
      child: isNarrow
          ? Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 12,
              runSpacing: 4,
              children: [
                ...tabsList,
                clearAction,
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        tabsList[0],
                        const SizedBox(width: 20),
                        tabsList[1],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                clearAction,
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
    final isMobileLayout = widget.compact || _isAndroid;
    final localizedServiceCount =
        AzadiFormatters.localizeDigits('$serviceCount', isFa: isFa);
    final systemAppsLabel = isMobileLayout
        ? (isFa
            ? 'اپ‌های سیستمی ($localizedServiceCount)'
            : 'Show system apps ($serviceCount)')
        : AzadiFormatters.localizeDigits(
            l10n.splitTunnelingShowServicesCount(serviceCount),
            isFa: isFa,
          );
    final pinnedNoteLabel = isMobileLayout
        ? (isFa ? 'پین در بالا' : 'Pinned at top')
        : l10n.splitTunnelingPinnedNote;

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
                    fillColor: widget.compact
                        ? palette.cardSurface
                        : (palette.isDark
                            ? palette.canvasDeep.withValues(alpha: 0.70)
                            : palette.canvas),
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
            if (!_isAndroid) ...<Widget>[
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
              color: widget.compact
                  ? palette.cardSurface
                  : (palette.isDark
                      ? palette.canvasDeep.withValues(alpha: 0.45)
                      : palette.canvas),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: widget.compact
                    ? palette.borderStrong
                    : palette.borderStrong.withValues(alpha: 0.80),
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
                            isMobileLayout: isMobileLayout,
                            isFa: isFa,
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
                  if (next) {
                    if (_isAndroid && _pendingAndroidServicePackages.isNotEmpty) {
                      final toLoad = _pendingAndroidServicePackages;
                      _pendingAndroidServicePackages = const <String>[];
                      unawaited(_loadAndroidIconsBatch(toLoad));
                    } else if (_pendingServiceIconPaths.isNotEmpty) {
                      unawaited(_loadIconsBatch(_pendingServiceIconPaths));
                    }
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
                          width: _showBackgroundServices ? 1.0 : 1.5,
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
                        systemAppsLabel,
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
                pinnedNoteLabel,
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
            color: widget.compact
                ? palette.cardSurface
                : (palette.isDark
                    ? palette.canvasDeep.withValues(alpha: 0.55)
                    : palette.canvas),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.compact
                  ? palette.borderStrong
                  : palette.borderStrong.withValues(alpha: 0.80),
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
                      fillColor: widget.compact
                          ? palette.cardSurface
                          : (palette.isDark
                              ? palette.canvasDeep.withValues(alpha: 0.70)
                              : palette.canvas),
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
              color: widget.compact
                  ? palette.cardSurface
                  : (palette.isDark
                      ? palette.canvasDeep.withValues(alpha: 0.45)
                      : palette.canvas),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: widget.compact
                    ? palette.borderStrong
                    : palette.borderStrong.withValues(alpha: 0.80),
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
        vertical: widget.compact ? 12 : 14,
      ),
      decoration: BoxDecoration(
        color: widget.compact
            ? palette.canvas.withValues(alpha: 0.96)
            : (palette.isDark
                ? palette.canvasDeep.withValues(alpha: 0.65)
                : palette.canvas),
        border: Border(
          top: BorderSide(
            color: palette.borderStrong.withValues(alpha: 0.70),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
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
                        maxLines: 2,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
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
    this.compact = false,
    this.isFa = false,
  });

  final String label;
  final String countLabel;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;
  final bool isFa;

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
                        fontSize: compact ? 11.5 : 13.5,
                        letterSpacing: isFa ? 0 : null,
                        fontWeight: FontWeight.w700,
                        color: labelColor,
                      ),
                    ),
                    SizedBox(width: compact ? 4 : 6),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 5 : 6,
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
                          fontSize: compact ? 10 : 11,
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
    required this.isMobileLayout,
    required this.isFa,
    required this.l10n,
    required this.onTap,
    this.iconPngBytes,
    this.onRemoveCustom,
  });

  final WindowsInstalledApp app;
  final bool selected;
  final bool isCustom;
  final bool isMobileLayout;
  final bool isFa;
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
                          label: isMobileLayout
                              ? (isFa ? 'سیستمی' : 'System')
                              : l10n.splitTunnelingBadgeService,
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
            if (!isMobileLayout) ...[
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
            ],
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
    required this.isService,
    this.iconPngBytes,
  });

  final bool isService;
  final Uint8List? iconPngBytes;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final bytes = iconPngBytes;
    if (bytes != null && bytes.isNotEmpty) {
      return Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: palette.borderStrong.withValues(alpha: 0.45),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.memory(
          bytes,
          width: 30,
          height: 30,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        ),
      );
    }

    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: palette.cardHover,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.borderStrong),
      ),
      alignment: Alignment.center,
      child: AzadiIcon(
        isService ? AzadiIconId.settings : AzadiIconId.tunMode,
        size: 15,
        color: isService ? palette.textSub : palette.accent,
      ),
    );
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
          width: checked ? 1.0 : 1.5,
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
