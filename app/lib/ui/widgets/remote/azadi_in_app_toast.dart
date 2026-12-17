import 'package:material_ui/material_ui.dart';

import '../../icons/azadi_icon.dart';
import '../../icons/azadi_icons.dart';
import '../../shared/azadi_ui_primitives.dart';
import '../../theme/azadi_colors.dart';

/// Sleek, non-intrusive in-app toast pill harmonized with Azadi VPN's Midnight
/// Lapis dark & Joshaghan Marble light palettes. Strictly zero `InkWell` and
/// zero Material `Icon`.
class AzadiInAppToastCard extends StatelessWidget {
  const AzadiInAppToastCard({
    super.key,
    required this.message,
    this.iconId = AzadiIconId.refreshPing,
    this.accentColor,
    this.onDismiss,
  });

  final String message;
  final AzadiIconId iconId;
  final Color? accentColor;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    final resolvedAccent = accentColor ??
        (palette.isDark ? AzadiColors.primary400 : AzadiColors.primary600);
    final surfaceColor = palette.isDark
        ? Color.alphaBlend(
            resolvedAccent.withValues(alpha: 0.08),
            palette.cardSurface,
          )
        : palette.cardSurface;
    final borderColor = resolvedAccent.withValues(
      alpha: palette.isDark ? 0.42 : 0.36,
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 1),
          boxShadow: [
            BoxShadow(
              color: palette.isDark
                  ? const Color(0x99050914)
                  : const Color(0x220F172A),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: resolvedAccent.withValues(
                    alpha: palette.isDark ? 0.16 : 0.12,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: AzadiIcon(
                  iconId,
                  size: 15,
                  color: resolvedAccent,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: palette.textMain,
                  ),
                ),
              ),
              if (onDismiss != null) ...[
                const SizedBox(width: 10),
                AzadiHoverRegion(
                  onTap: onDismiss,
                  borderRadius: BorderRadius.circular(8),
                  builder: (context, hovered) => Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: hovered
                          ? palette.softHover
                          : palette.softHoverRest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: AzadiIcon(
                      AzadiIconId.close,
                      size: 13,
                      color: hovered ? palette.textMain : palette.textSub,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows a sleek Azadi-themed floating snackbar toast inside any [Scaffold]
/// (zero `InkWell`, auto-dismissing after [duration]).
void showAzadiFeedbackSnackBar(
  BuildContext context, {
  required String message,
  AzadiIconId iconId = AzadiIconId.check,
  Color? accentColor,
  Duration duration = const Duration(milliseconds: 3500),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: duration,
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.transparent,
        elevation: 0,
        padding: EdgeInsets.zero,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        content: Center(
          child: AzadiInAppToastCard(
            message: message,
            iconId: iconId,
            accentColor: accentColor,
            onDismiss: messenger.hideCurrentSnackBar,
          ),
        ),
      ),
    );
}
