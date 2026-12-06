import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/settings/settings_provider.dart';
import '../../core/audio/audio_service.dart';
import '../../core/audio/sound_effect.dart';
import '../../core/l10n/app_localizations.dart';
import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../shared/azadi_dialogs.dart';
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

    return Scaffold(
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
      bottomNavigationBar: Material(
        color: palette.canvasDeep,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: palette.borderSubtle),
            ),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 68,
              child: Row(
                children: navItems.map((item) {
                  final active = item.tab == selectedTab;
                  return Expanded(
                    child: InkWell(
                      hoverColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                      splashColor: Colors.transparent,
                      focusColor: Colors.transparent,
                      onTap: () => selectTab(item.tab),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: active ? 50 : 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: active
                                  ? palette.activeTint
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            alignment: Alignment.center,
                            child: AzadiIcon(
                              item.icon,
                              size: 20,
                              state: active
                                  ? AzadiIconState.active
                                  : AzadiIconState.inactive,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w500,
                              color: active ? palette.accent : palette.textSub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
