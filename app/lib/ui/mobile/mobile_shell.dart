import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/l10n/app_localizations.dart';
import '../../platform/android/android_vpn_engine_adapter.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_dialogs.dart';
import '../shared/azadi_ui_primitives.dart';
import '../theme/azadi_colors.dart';

enum MobileNavTab {
  home,
  servers,
  settings,
}

/// Complete Android mobile shell with Stitch's 3-tab bottom navigation
/// (`Home`, `Servers`, `Settings`), zero fixed ad banners, and a floating
/// debug-only controller dock in [kDebugMode].
class MobileShell extends ConsumerWidget {
  const MobileShell({
    super.key,
    required this.selectedTab,
    required this.onSelectTab,
    required this.onReplaySplash,
    required this.child,
  });

  final MobileNavTab selectedTab;
  final ValueChanged<MobileNavTab> onSelectTab;
  final VoidCallback onReplaySplash;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.azadiColors;
    final l10n = AppLocalizations.of(context);
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.watch(settingsProvider);

    void selectTab(MobileNavTab tab) {
      if (tab == selectedTab) return;
      ref.read(audioServiceProvider).playFireAndForget(
            AzadiSoundEffect.tap,
            settings: settings,
          );
      onSelectTab(tab);
    }

    final navItems = <({MobileNavTab tab, AzadiIconId icon, String label})>[
      (
        tab: MobileNavTab.home,
        icon: AzadiIconId.homePortal,
        label: l10n.navHome,
      ),
      (
        tab: MobileNavTab.servers,
        icon: AzadiIconId.serversGlobe,
        label: isFa ? 'سرورها' : 'Servers',
      ),
      (
        tab: MobileNavTab.settings,
        icon: AzadiIconId.settings,
        label: l10n.navSettings,
      ),
    ];

    final overlayStyle = palette.isDark
        ? SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
            systemNavigationBarColor: palette.canvasDeep,
            systemNavigationBarDividerColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.light,
          )
        : SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
            systemNavigationBarColor: palette.canvasDeep,
            systemNavigationBarDividerColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.dark,
          );

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (selectedTab != MobileNavTab.home) {
          selectTab(MobileNavTab.home);
          return;
        }
        unawaited(ref.read(androidVpnBridgeProvider).moveTaskToBack());
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: Scaffold(
        backgroundColor: palette.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            bottom: false,
            child: child,
          ),
          if (kDebugMode) AzadiDebugOverlayDock(onReplaySplash: onReplaySplash),
        ],
      ),
      bottomNavigationBar: ColoredBox(
        color: palette.canvasDeep,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: palette.isDark
                    ? palette.borderStrong.withValues(alpha: 0.45)
                    : palette.borderStrong,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: SizedBox(
                height: 58,
                child: Row(
                  children: navItems.map((item) {
                    final active = item.tab == selectedTab;
                    return Expanded(
                      child: Semantics(
                        selected: active,
                        button: true,
                        label: item.label,
                        child: AzadiHoverRegion(
                          onTap: () => selectTab(item.tab),
                          borderRadius: BorderRadius.circular(12),
                          builder: (context, hovered) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  curve: Curves.easeOut,
                                  width: 58,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: active
                                        ? palette.activeTint
                                        : (hovered
                                            ? palette.softHover
                                            : palette.softHoverRest),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  alignment: Alignment.center,
                                  child: AzadiIcon(
                                    item.icon,
                                    size: 21,
                                    state: active
                                        ? AzadiIconState.active
                                        : AzadiIconState.inactive,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: active
                                        ? palette.accent
                                        : (hovered
                                            ? palette.textMain
                                            : palette.textSub),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(growable: false),
                ),
              ),
            ),
          ),
        ),
      ),
      ),
      ),
    );
  }
}
