import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/settings/settings_provider.dart';
import 'remote_config_models.dart';
import 'remote_config_service.dart';

/// Launches strictly validated HTTPS URLs externally using OS browser.
Future<bool> launchSafeExternalHttpsUrl(String url) async {
  if (!isSafeHttpsUrl(url)) return false;
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Object {
    return false;
  }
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
