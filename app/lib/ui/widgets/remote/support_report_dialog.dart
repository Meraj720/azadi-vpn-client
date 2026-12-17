import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/settings/settings_provider.dart';
import '../../../core/audio/audio_service.dart';
import '../../../core/audio/sound_effect.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/remote_config/announcement_service.dart';
import '../../../core/remote_config/support_report_service.dart';
import '../../../core/telemetry/in_memory_log_store.dart';
import '../../../core/telemetry/zero_pii_diagnostic_report.dart';
import '../../../core/vpn/vpn_controller.dart';
import '../../icons/azadi_icon.dart';
import '../../icons/azadi_icons.dart';
import '../../shared/azadi_ui_primitives.dart';
import '../../theme/azadi_colors.dart';
import 'azadi_in_app_toast.dart';

/// Opens the Zero-IP `Report an Issue` modal dialog harmonized across Dark/Light
/// and Desktop/Mobile surfaces.
Future<void> showSupportReportDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => const SupportReportDialog(),
  );
}

class SupportReportDialog extends ConsumerStatefulWidget {
  const SupportReportDialog({super.key});

  @override
  ConsumerState<SupportReportDialog> createState() =>
      _SupportReportDialogState();
}

class _SupportReportDialogState extends ConsumerState<SupportReportDialog> {
  final TextEditingController _messageCtrl = TextEditingController();
  final TextEditingController _contactCtrl = TextEditingController();
  SupportIssueCategory _category = SupportIssueCategory.connection;
  bool _attachScrubbedLogs = true;
  bool _showBundlePreview = false;
  bool _bundleCopied = false;
  bool _isSubmitting = false;
  String? _errorText;
  String? _supportEmailFeedback;

  DiagnosticReportBundle _buildPreviewBundle() {
    final settings = ref.read(settingsProvider);
    final vpnState = ref.read(vpnControllerProvider);
    final logs = ref.read(inMemoryLogStoreProvider).entries;
    return DiagnosticReportBuilder.build(
      settings: settings,
      vpnState: vpnState,
      logEntries: _attachScrubbedLogs ? logs : const <AzadiLogEntry>[],
    );
  }

  Future<void> _copyZeroPiiBundle() async {
    final bundle = _buildPreviewBundle();
    await Clipboard.setData(ClipboardData(text: bundle.formatPlainText()));
    if (!mounted) return;
    setState(() => _bundleCopied = true);
  }

  Future<void> _emailSupportBundle() async {
    final l10n = AppLocalizations.of(context);
    final bundle = _buildPreviewBundle();
    final uri = DiagnosticReportBuilder.buildSupportMailtoUri(
      bundle,
      userNote: _messageCtrl.text,
    );
    var launched = false;
    try {
      launched = await ref.read(externalUrlLauncherProvider)(uri);
    } on Object {
      launched = false;
    }
    if (!launched) {
      await Clipboard.setData(
        const ClipboardData(text: DiagnosticReportBuilder.supportEmail),
      );
      if (!mounted) return;
      final copiedMsg = l10n.supportEmailCopiedMessage(
        DiagnosticReportBuilder.supportEmail,
      );
      setState(() => _supportEmailFeedback = copiedMsg);
      showAzadiFeedbackSnackBar(
        context,
        message: copiedMsg,
        iconId: AzadiIconId.check,
      );
    }
  }

  @override
  void dispose() {
    _messageCtrl.dispose();
    _contactCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final l10n = AppLocalizations.of(context);
    final isFa = Localizations.localeOf(context).languageCode == 'fa';
    final settings = ref.read(settingsProvider);

    final validation = SupportReportService.validateMessage(
      _messageCtrl.text,
      isFa: isFa,
    );
    if (validation != null) {
      setState(() => _errorText = validation);
      return;
    }

    ref.read(audioServiceProvider).playFireAndForget(
          AzadiSoundEffect.tap,
          settings: settings,
        );
    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final logEntries = ref.read(inMemoryLogStoreProvider).entries;
    final result = await ref.read(supportReportServiceProvider).submitReport(
          category: _category,
          message: _messageCtrl.text,
          settings: settings,
          attachScrubbedLogs: _attachScrubbedLogs,
          logEntries: logEntries,
          contact: _contactCtrl.text,
        );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (result.ok) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.reportIssueSuccessMessage)),
      );
      return;
    }

    setState(() {
      _errorText = result.errorReason ??
          (isFa
              ? 'ارسال گزارش ناموفق بود. لطفاً کمی بعد دوباره تلاش کنید.'
              : 'Could not send report. Please try again shortly.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.azadiColors;
    final isFa = Localizations.localeOf(context).languageCode == 'fa';

    return AlertDialog(
      backgroundColor: palette.cardSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.borderStrong),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 16, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: palette.activeTint,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.activeBorder),
            ),
            child: const Center(
              child: AzadiIcon(
                AzadiIconId.supportChat,
                size: 18,
                state: AzadiIconState.active,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.reportIssueTitle,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: palette.textMain,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  l10n.reportIssueSubtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.textSub,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
            icon: const AzadiIcon(AzadiIconId.close, size: 16),
          ),
        ],
      ),
      content: SizedBox(
        width: 470,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.reportIssueCategoryLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: palette.textSub,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final cat in SupportIssueCategory.values)
                    _CategoryPill(
                      label: cat.label(isFa: isFa),
                      selected: _category == cat,
                      onTap: _isSubmitting
                          ? null
                          : () => setState(() => _category = cat),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                l10n.reportIssueMessageLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: palette.textSub,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _messageCtrl,
                enabled: !_isSubmitting,
                minLines: 4,
                maxLines: 6,
                maxLength: SupportReportService.maxMessageLength,
                onChanged: (_) {
                  if (_errorText != null) {
                    setState(() => _errorText = null);
                  }
                },
                style: TextStyle(fontSize: 13, color: palette.textMain),
                decoration: InputDecoration(
                  hintText: l10n.reportIssueMessageHint,
                  hintStyle: TextStyle(fontSize: 12.5, color: palette.textMuted),
                  filled: true,
                  fillColor: palette.canvas,
                  contentPadding: const EdgeInsets.all(12),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.accent),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.reportIssueContactLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: palette.textSub,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _contactCtrl,
                enabled: !_isSubmitting,
                maxLines: 1,
                maxLength: SupportReportService.maxContactLength,
                style: TextStyle(fontSize: 13, color: palette.textMain),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: l10n.reportIssueContactHint,
                  hintStyle: TextStyle(fontSize: 12.5, color: palette.textMuted),
                  filled: true,
                  fillColor: palette.canvas,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.accent),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: palette.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.borderSubtle),
                ),
                child: Row(
                  children: [
                    const AzadiIcon(
                      AzadiIconId.shieldProtected,
                      size: 18,
                      state: AzadiIconState.active,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l10n.reportIssueAttachLogsTitle,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.textMain,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AzadiSwitchPill(
                      value: _attachScrubbedLogs,
                      compact: true,
                      semanticLabel: l10n.reportIssueAttachLogsTitle,
                      onChanged: _isSubmitting
                          ? (_) {}
                          : (v) => setState(() => _attachScrubbedLogs = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: _isSubmitting
                        ? null
                        : () => setState(
                              () => _showBundlePreview = !_showBundlePreview,
                            ),
                    child: Text(
                      isFa
                          ? (_showBundlePreview
                              ? 'بستن پیش‌نمایش گزارش'
                              : 'پیش‌نمایش گزارش Zero-PII')
                          : (_showBundlePreview
                              ? 'Hide Zero-PII Preview'
                              : 'Preview Zero-PII Bundle'),
                    ),
                  ),
                  TextButton(
                    onPressed: _isSubmitting ? null : _copyZeroPiiBundle,
                    child: Text(
                      _bundleCopied
                          ? (isFa ? 'کپی شد' : 'Copied!')
                          : (isFa ? 'کپی گزارش' : 'Copy Bundle'),
                    ),
                  ),
                  TextButton(
                    onPressed: _isSubmitting ? null : _emailSupportBundle,
                    child: Text(
                      isFa
                          ? 'ایمیل به support@azadivpn.me'
                          : 'Email support@azadivpn.me',
                    ),
                  ),
                ],
              ),
              if (_showBundlePreview) ...[
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 150),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: palette.canvas,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: palette.borderSubtle),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      _buildPreviewBundle().formatPlainText(),
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 11,
                        color: palette.textSub,
                      ),
                    ),
                  ),
                ),
              ],
              if (_supportEmailFeedback != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: AzadiColors.statusConnected.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color:
                          AzadiColors.statusConnected.withValues(alpha: 0.40),
                    ),
                  ),
                  child: Row(
                    children: [
                      AzadiIcon(
                        AzadiIconId.check,
                        size: 14,
                        color: palette.isDark
                            ? AzadiColors.statusConnected
                            : const Color(0xFF047857),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _supportEmailFeedback!,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.isDark
                                ? AzadiColors.statusConnected
                                : const Color(0xFF047857),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_errorText != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: AzadiColors.statusError.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AzadiColors.statusError.withValues(alpha: 0.40),
                    ),
                  ),
                  child: Text(
                    _errorText!,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AzadiColors.statusError,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.closeConfirmCancelButton),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _submit,
          style: FilledButton.styleFrom(
            backgroundColor: palette.ctaBackground,
            foregroundColor: palette.onCta,
          ),
          child: Text(
            _isSubmitting
                ? l10n.reportIssueSending
                : l10n.reportIssueSubmitButton,
          ),
        ),
      ],
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.azadiColors;
    return AzadiHoverRegion(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? palette.activeTint
              : (hovered ? palette.cardHover : palette.canvas),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? palette.activeBorder : palette.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? palette.accent : palette.textMain,
          ),
        ),
      ),
    );
  }
}
