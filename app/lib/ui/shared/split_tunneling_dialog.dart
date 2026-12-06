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

  int _activeTab = 0; // 0 = Apps, 1 = Domains & IPs
  bool _loadingApps = false;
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
      setState(() {
        _discoveredApps = apps;
        _loadingApps = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _loadingApps = false);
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
      if (!_isAppSelected(clean)) {
        _selectedApps.add(clean);
      }
    });
  }

  Future<void> _browseExe(AppLocalizations l10n) async {
    _playTap();
    final picked = await ref
        .read(windowsAppsScannerProvider)
        .pickExecutableName(title: l10n.splitTunnelingAddExeButton);
    if (!mounted || picked == null) return;
    setState(() {
      _exeError = null;
      _showManualExeBar = false;
      if (!_isAppSelected(picked)) {
        _selectedApps.add(picked);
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
        !listEquals(prev.splitTunnelingApps, sanitizedApps) ||
        !listEquals(prev.splitTunnelingDomains, sanitizedDomains) ||
        !listEquals(prev.splitTunnelingIps, sanitizedIps);

    await ref.read(settingsProvider.notifier).setSplitTunnelingConfig(
          enabled: _enabled,
          mode: _mode,
          apps: sanitizedApps,
          domains: sanitizedDomains,
          ips: sanitizedIps,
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

  List<WindowsInstalledApp> _mergedAppEntries() {
    final map = <String, WindowsInstalledApp>{};
    for (final app in _discoveredApps) {
      map[app.exeName.toLowerCase()] = app;
    }
    for (final sel in _selectedApps) {
      final lower = sel.toLowerCase();
      map.putIfAbsent(
        lower,
        () => WindowsInstalledApp(
          exeName: sel,
          displayName: sel.endsWith('.exe')
              ? sel.substring(0, sel.length - 4)
              : sel,
          isRunning: false,
        ),
      );
    }

    final query = _appSearchQuery.trim().toLowerCase();
    final filtered = map.values.where((app) {
      if (query.isEmpty) return true;
      return app.exeName.toLowerCase().contains(query) ||
          app.displayName.toLowerCase().contains(query);
    }).toList(growable: false);

    filtered.sort((a, b) {
      final aSel = _isAppSelected(a.exeName);
      final bSel = _isAppSelected(b.exeName);
      if (aSel != bSel) return aSel ? -1 : 1;
      if (a.isRunning != b.isRunning) return a.isRunning ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);
    final showProxyNotice = !kIsWeb &&
        Platform.isWindows &&
        settings.windowsConnectionMode != WindowsConnectionMode.tun;

    final appsTabLabel = AzadiFormatters.localizeDigits(
      '${l10n.splitTunnelingTabApps} (${_selectedApps.length})',
      isFa: isFa,
    );
    final domainsTabLabel = AzadiFormatters.localizeDigits(
      '${l10n.splitTunnelingTabDomainsIps} (${_domains.length + _ips.length})',
      isFa: isFa,
    );

    return Dialog(
      backgroundColor: palette.cardSurface,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(
        horizontal: widget.compact ? 14 : 24,
        vertical: 20,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: widget.compact ? 620 : 650,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Modal Header
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: palette.activeTint,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: palette.activeBorder),
                    ),
                    child: Center(
                      child: AzadiIcon(
                        AzadiIconId.splitTunnel,
                        size: 18,
                        color: palette.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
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
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          l10n.splitTunnelingSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  AzadiHoverRegion(
                    onTap: () => Navigator.of(context).pop(),
                    borderRadius: BorderRadius.circular(8),
                    builder: (context, hovered) => AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      curve: Curves.easeOut,
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color:
                            hovered ? palette.softHover : palette.softHoverRest,
                        borderRadius: BorderRadius.circular(8),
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
              const SizedBox(height: 14),

              // Master Enable + Mode Toggle Container
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.canvas,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.borderStrong),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.splitTunnelingEnableLabel,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: palette.textMain,
                            ),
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
                    const SizedBox(height: 10),
                    AzadiSegmentedControl<String>(
                      height: 36,
                      expanded: true,
                      selectedValue: _mode,
                      onSelected: (m) {
                        _playTap();
                        setState(() => _mode = m);
                      },
                      options: [
                        (value: 'bypass', label: l10n.splitTunnelingModeBypass),
                        (value: 'only', label: l10n.splitTunnelingModeOnly),
                      ],
                    ),
                    if (showProxyNotice) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color:
                              AzadiColors.statusConnecting.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AzadiColors.statusConnecting
                                .withValues(alpha: 0.30),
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
              ),
              const SizedBox(height: 12),

              // Apps / Domains & IPs Tabs
              AzadiSegmentedControl<int>(
                height: 36,
                expanded: true,
                selectedValue: _activeTab,
                onSelected: (idx) {
                  _playTap();
                  setState(() => _activeTab = idx);
                },
                options: [
                  (value: 0, label: appsTabLabel),
                  (value: 1, label: domainsTabLabel),
                ],
              ),
              const SizedBox(height: 12),

              // Active Tab Content
              Expanded(
                child: _activeTab == 0
                    ? _buildAppsTab(context, l10n, palette)
                    : _buildDomainsIpsTab(context, l10n, palette),
              ),
              const SizedBox(height: 14),

              // Footer Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AzadiSecondaryActionButton(
                    label: l10n.splitTunnelingCancelButton,
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 10),
                  AzadiHoverRegion(
                    onTap: _saving ? null : _saveAndClose,
                    borderRadius: BorderRadius.circular(10),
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
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        decoration: BoxDecoration(
                          color: hovered ? hoverBg : palette.ctaBackground,
                          borderRadius: BorderRadius.circular(10),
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppsTab(
    BuildContext context,
    AppLocalizations l10n,
    AzadiPaletteExtension palette,
  ) {
    final entries = _mergedAppEntries();
    final canBrowseNative = !kIsWeb && Platform.isWindows;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _appSearchQuery = v),
                style: TextStyle(fontSize: 13, color: palette.textMain),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: l10n.splitTunnelingSearchAppsHint,
                  hintStyle: TextStyle(fontSize: 12.5, color: palette.textMuted),
                  filled: true,
                  fillColor: palette.canvas,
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
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: palette.borderStrong),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: palette.borderStrong),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: palette.accent),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            AzadiSecondaryActionButton(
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
              borderRadius: BorderRadius.circular(12),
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
                              borderSide: BorderSide(color: palette.borderStrong),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: palette.borderStrong),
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
              color: palette.canvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.borderStrong),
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
                          final app = entries[index];
                          final selected = _isAppSelected(app.exeName);
                          return AzadiHoverRegion(
                            onTap: () => _toggleApp(app.exeName),
                            builder: (context, hovered) => AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              curve: Curves.easeOut,
                              color: hovered
                                  ? palette.softHover
                                  : palette.softHoverRest,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  _SplitCheckBox(checked: selected),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          app.displayName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: palette.textMain,
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Directionality(
                                          textDirection: TextDirection.ltr,
                                          child: Text(
                                            app.exeName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: 'JetBrains Mono',
                                              fontSize: 11.5,
                                              color: palette.textSub,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (app.isRunning) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AzadiColors.statusConnected
                                            .withValues(alpha: 0.12),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        border: Border.all(
                                          color: AzadiColors.statusConnected
                                              .withValues(alpha: 0.34),
                                        ),
                                      ),
                                      child: Text(
                                        l10n.splitTunnelingRunningBadge,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: palette.isDark
                                              ? AzadiColors.statusConnected
                                              : const Color(0xFF047857),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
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
        Row(
          children: [
            Expanded(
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
                    fontSize: 12.5,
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
                    fillColor: palette.canvas,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: palette.borderStrong),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: palette.borderStrong),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: palette.accent),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            AzadiSecondaryActionButton(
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
              color: palette.canvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.borderStrong),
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
                          horizontal: 12,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: entry.isIp
                                    ? palette.cardHover
                                    : palette.activeTint,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: entry.isIp
                                      ? palette.borderStrong
                                      : palette.activeBorder,
                                ),
                              ),
                              child: Text(
                                entry.isIp
                                    ? l10n.splitTunnelingRuleTypeIp
                                    : l10n.splitTunnelingRuleTypeDomain,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: entry.isIp
                                      ? palette.textSub
                                      : palette.accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  entry.value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: palette.textMain,
                                  ),
                                ),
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
                              borderRadius: BorderRadius.circular(8),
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
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                alignment: Alignment.center,
                                child: AzadiIcon(
                                  AzadiIconId.trash,
                                  size: 14,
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
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: checked ? palette.ctaBackground : palette.cardSurface,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: checked ? palette.ctaBackground : palette.borderStrong,
        ),
      ),
      alignment: Alignment.center,
      child: checked
          ? AzadiIcon(
              AzadiIconId.check,
              size: 12,
              color: palette.onCta,
            )
          : null,
    );
  }
}
