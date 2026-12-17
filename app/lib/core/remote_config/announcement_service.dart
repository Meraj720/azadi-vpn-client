import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/settings/settings_provider.dart';
import '../constants/endpoint_constants.dart';
import 'remote_config_models.dart';
import 'remote_config_service.dart';

typedef ExternalUriLauncher = Future<bool> Function(Uri uri);

Future<bool> _defaultExternalUriLauncher(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// Injectable external URI launcher (`https://` and `mailto:`) so UI screens
/// can be verified deterministically in unit and widget tests.
final externalUrlLauncherProvider = Provider<ExternalUriLauncher>(
  (ref) => _defaultExternalUriLauncher,
);

/// Launches strictly validated HTTPS URLs externally using OS browser.
Future<bool> launchSafeExternalHttpsUrl(
  String url, {
  ExternalUriLauncher? launcher,
}) async {
  if (!isSafeHttpsUrl(url)) return false;
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  try {
    return await (launcher ?? _defaultExternalUriLauncher)(uri);
  } on Object {
    return false;
  }
}

/// Launches `mailto:<email>` externally on Windows and Android. If no email
/// client is configured or `launchUrl` fails/throws, automatically copies
/// [email] to the system clipboard and returns `false` so the caller can show
/// a clear bilingual confirmation.
Future<bool> launchSupportEmail({
  String email = EndpointConstants.supportEmail,
  String? subject,
  String? body,
  ExternalUriLauncher? launcher,
}) async {
  final trimmed = email.trim();
  final safeEmail = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(trimmed)
      ? trimmed
      : EndpointConstants.supportEmail;

  final queryParts = <String>[];
  if (subject != null && subject.isNotEmpty) {
    queryParts.add('subject=${Uri.encodeComponent(subject)}');
  }
  if (body != null && body.isNotEmpty) {
    queryParts.add('body=${Uri.encodeComponent(body)}');
  }
  final uri = Uri(
    scheme: 'mailto',
    path: safeEmail,
    query: queryParts.isEmpty ? null : queryParts.join('&'),
  );

  try {
    final launched = await (launcher ?? _defaultExternalUriLauncher)(uri);
    if (launched) return true;
  } on Object {
    // Fall through to deterministic clipboard fallback below.
  }

  try {
    await Clipboard.setData(ClipboardData(text: safeEmail));
  } on Object {
    // Ignore clipboard channel errors in headless environments.
  }
  return false;
}

Future<String> resolveCurrentAppVersion() async {
  try {
    final info = await PackageInfo.fromPlatform();
    if (info.version.trim().isNotEmpty) {
      return info.version.trim();
    }
  } on Object {
    // Headless unit/widget tests fall back cleanly to build version.
  }
  return '1.0.0';
}

String currentTargetPlatformKey() {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'android';
  }
  return 'windows';
}

class AnnouncementNotifier extends Notifier<List<RemoteAnnouncement>> {
  final Set<String> _sessionDismissed = <String>{};
  String _appVersion = '1.0.0';

  @override
  List<RemoteAnnouncement> build() {
    final rcState = ref.watch(remoteConfigProvider);
    Future<void>.microtask(_syncAppVersion);
    return _filterActive(rcState.config.announcements);
  }

  Future<void> _syncAppVersion() async {
    final version = await resolveCurrentAppVersion();
    if (version != _appVersion) {
      _appVersion = version;
      state = _filterActive(ref.read(remoteConfigProvider).config.announcements);
    }
  }

  List<RemoteAnnouncement> _filterActive(List<RemoteAnnouncement> all) {
    final platform = currentTargetPlatformKey();
    final repo = ref.read(settingsRepositoryProvider);
    final persistedDismissed = repo.loadDismissedAnnouncementIds().toSet();

    return all.where((a) {
      if (!a.appliesTo(platformKey: platform, appVersion: _appVersion)) {
        return false;
      }
      if (!a.persistent &&
          (persistedDismissed.contains(a.id) ||
              _sessionDismissed.contains(a.id))) {
        return false;
      }
      if (a.persistent && _sessionDismissed.contains(a.id)) {
        return false;
      }
      return true;
    }).toList(growable: false);
  }

  Future<void> dismiss(RemoteAnnouncement announcement) async {
    if (announcement.persistent) {
      return;
    }
    _sessionDismissed.add(announcement.id);
    await ref
        .read(settingsRepositoryProvider)
        .addDismissedAnnouncementId(announcement.id);
    state = _filterActive(ref.read(remoteConfigProvider).config.announcements);
  }
}

final activeAnnouncementsProvider =
    NotifierProvider<AnnouncementNotifier, List<RemoteAnnouncement>>(
  AnnouncementNotifier.new,
);
