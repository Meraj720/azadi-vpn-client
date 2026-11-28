import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/settings_provider.dart';
import 'announcement_service.dart';
import 'remote_config_models.dart';
import 'remote_config_service.dart';

enum AdSlotType {
  popup,
  video,
}

sealed class EligiblePopupAd {
  const EligiblePopupAd({
    required this.slotType,
    required this.campaignId,
    required this.clickUrl,
  });

  final AdSlotType slotType;
  final String campaignId;
  final String clickUrl;
}

class EligibleImagePopupAd extends EligiblePopupAd {
  EligibleImagePopupAd({
    required this.ad,
  }) : super(
          slotType: AdSlotType.popup,
          campaignId: ad.campaignId,
          clickUrl: ad.clickUrl,
        );

  final RemotePopupAd ad;
}

class EligibleVideoPopupAd extends EligiblePopupAd {
  EligibleVideoPopupAd({
    required this.ad,
  }) : super(
          slotType: AdSlotType.video,
          campaignId: ad.campaignId,
          clickUrl: ad.clickUrl,
        );

  final RemoteVideoAd ad;
}

/// Manages Stage 1 popup ad scheduling strictly honoring:
/// - ONLY 2 popup formats (`popup` & `video`), BOTH off by default
/// - ZERO fixed/inline home banners
/// - Local-only frequency caps (`max_per_day`, `cooldown_hours`) with no device fingerprinting
class AdManager {
  AdManager({
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  bool _shownThisSession = false;

  EligiblePopupAd? selectNextPopup({
    required RemoteAdsConfig ads,
    required String platformKey,
    required List<int> Function(String campaignId) readImpressionEpochs,
  }) {
    if (_shownThisSession) return null;

    if (ads.video.isEligibleFor(platformKey) &&
        _passesFrequencyCap(
          campaignId: ads.video.campaignId,
          maxPerDay: ads.video.maxPerDay,
          cooldownHours: ads.video.cooldownHours,
          readEpochs: readImpressionEpochs,
        )) {
      return EligibleVideoPopupAd(ad: ads.video);
    }

    if (ads.popup.isEligibleFor(platformKey) &&
        _passesFrequencyCap(
          campaignId: ads.popup.campaignId,
          maxPerDay: ads.popup.maxPerDay,
          cooldownHours: ads.popup.cooldownHours,
          readEpochs: readImpressionEpochs,
        )) {
      return EligibleImagePopupAd(ad: ads.popup);
    }

    return null;
  }

  bool _passesFrequencyCap({
    required String campaignId,
    required int maxPerDay,
    required int cooldownHours,
    required List<int> Function(String campaignId) readEpochs,
  }) {
    final nowUtc = _clock().toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final dayCutoffMs = nowMs - const Duration(hours: 24).inMilliseconds;
    final cooldownCutoffMs =
        nowMs - Duration(hours: cooldownHours).inMilliseconds;

    final epochs = readEpochs(campaignId);
    final recentDayCount = epochs.where((t) => t >= dayCutoffMs).length;
    if (recentDayCount >= maxPerDay) {
      return false;
    }

    if (epochs.isNotEmpty) {
      final lastShown = epochs.reduce((a, b) => a > b ? a : b);
      if (lastShown > cooldownCutoffMs) {
        return false;
      }
    }
    return true;
  }

  void markShownInSession() {
    _shownThisSession = true;
  }
}

final adManagerProvider = Provider<AdManager>((ref) => AdManager());

final nextEligiblePopupAdProvider = Provider<EligiblePopupAd?>((ref) {
  final rc = ref.watch(remoteConfigProvider);
  final manager = ref.watch(adManagerProvider);
  final repo = ref.read(settingsRepositoryProvider);

  return manager.selectNextPopup(
    ads: rc.config.ads,
    platformKey: currentTargetPlatformKey(),
    readImpressionEpochs: repo.loadAdImpressionEpochs,
  );
});
