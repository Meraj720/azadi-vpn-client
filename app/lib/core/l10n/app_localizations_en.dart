// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Azadi VPN';

  @override
  String get primaryTagline => 'Azadi Means Digital Freedom';

  @override
  String get statusBadge => 'No-Logs • Open Source';

  @override
  String get milestoneBadge =>
      'Milestone 5 — Remote Control & Zero-IP Telemetry';

  @override
  String get navHome => 'Home';

  @override
  String get navSettings => 'Settings';

  @override
  String get connectLabel => 'Connect';

  @override
  String get disconnectedStatus => 'Disconnected';

  @override
  String get unifiedExperienceHint =>
      'Single unified connection experience (core engine arrives in M3/M4)';

  @override
  String get vpnIdleChip => 'Ready to Connect';

  @override
  String get vpnIdleHeading => 'Tap Azadi Tower to Connect';

  @override
  String get vpnIdleSub => 'Your traffic is not encrypted yet';

  @override
  String get vpnConnectingChip => 'Connecting...';

  @override
  String get vpnConnectingHeading => 'Creating secure tunnel...';

  @override
  String get vpnConnectingSub => 'Aether MASQUE Handshake • Tap to cancel';

  @override
  String get vpnConnectedChip => 'Connected & Protected';

  @override
  String get vpnConnectedHeading => 'Secure tunnel active';

  @override
  String get vpnErrorChip => 'Connection Failed';

  @override
  String get vpnErrorHeading => 'Could not establish tunnel';

  @override
  String get vpnErrorHandshakeTimeout =>
      'Endpoint did not respond — tap to retry';

  @override
  String get vpnErrorGlobalNodeUnavailable =>
      'Global node will be active soon — please switch to Turbo mode for now.';

  @override
  String get vpnErrorCoreUnavailable =>
      'Native core engine activates in Milestone 3/4';

  @override
  String get vpnErrorNetworkUnavailable =>
      'Network unavailable — check connectivity and retry';

  @override
  String get vpnErrorPermissionDenied =>
      'VPN permission was not granted — tap to allow';

  @override
  String get vpnErrorDisclosureDeclined =>
      'Please accept the VPN privacy notice to connect';

  @override
  String get vpnReconnectingChip => 'Reconnecting...';

  @override
  String get vpnDisclosureTitle => 'VPN Privacy & Permission Notice';

  @override
  String get vpnDisclosureBody =>
      'Azadi VPN uses Android\'s system VpnService to create an encrypted tunnel from your device to the open network. We NEVER log your browsing history, DNS queries, or destination IPs, and NEVER inspect or intercept traffic from other apps.';

  @override
  String get vpnDisclosureAccept => 'Accept & Continue';

  @override
  String get vpnDisclosureDecline => 'Not Now';

  @override
  String get vpnRoutingSectionTitle => 'Routing & System Protection';

  @override
  String get smartRouteTitle => 'Smart Route';

  @override
  String get smartRouteSubtitle =>
      'Keep local network (LAN) and regional domestic traffic direct outside the tunnel';

  @override
  String get androidKillSwitchTitle => 'Always-on VPN & Kill Switch';

  @override
  String get androidKillSwitchSubtitle =>
      'Open Android VPN settings to enable Always-on VPN and block unencrypted traffic';

  @override
  String get openSystemVpnSettings => 'Open Android VPN Settings';

  @override
  String get windowsConnectionModeTitle => 'Windows Connection Mode';

  @override
  String get windowsConnectionModeSubtitle =>
      'TUN captures all device apps; System & Local Proxy work without administrator privileges';

  @override
  String get windowsModeTun => 'TUN (All Traffic)';

  @override
  String get windowsModeSystemProxy => 'System Proxy';

  @override
  String get windowsModeLocalProxy => 'Local Proxy (:10808)';

  @override
  String get windowsServiceTitle => 'Background Tunnel Service';

  @override
  String get windowsServiceInstalled => 'Installed (Zero daily UAC prompts)';

  @override
  String get windowsServiceNotInstalled =>
      'Not installed (UAC needed once per TUN start or install permanently)';

  @override
  String get windowsServiceInstallBtn => 'Install Service';

  @override
  String get windowsServiceUninstallBtn => 'Uninstall Service';

  @override
  String get launchOnStartupTitle => 'Launch on Windows Startup';

  @override
  String get launchOnStartupSubtitle =>
      'Start Azadi VPN minimized in the System Tray when you sign in';

  @override
  String get launchOnStartupOpenWindowSubtitle =>
      'Open the main Azadi VPN window on screen when you sign in';

  @override
  String get launchOnStartupSilentInTray => 'Silent in System Tray';

  @override
  String get launchOnStartupOpenWindow => 'Open Window';

  @override
  String get autoConnectTitle => 'Auto-Connect on Launch';

  @override
  String get autoConnectSubtitle =>
      'Establish the encrypted tunnel automatically when Azadi VPN opens';

  @override
  String get killSwitchTitle => 'Kill Switch';

  @override
  String get killSwitchSubtitle => 'Block traffic if tunnel drops';

  @override
  String get connectButtonConnectSemantic => 'Connect to Azadi VPN';

  @override
  String get connectButtonCancelSemantic => 'Cancel VPN connection';

  @override
  String get connectButtonDisconnectSemantic => 'Disconnect Azadi VPN';

  @override
  String get splashBootAnd0 => 'Initializing secure core...';

  @override
  String get splashBootAnd1 => 'Loading smart routing rules...';

  @override
  String get splashBootAnd2 => 'Ready to connect';

  @override
  String get splashBootWin0 => 'Starting network core service...';

  @override
  String get splashBootWin1 => 'Verifying Windows TUN interface...';

  @override
  String get splashBootWin2 => 'Ready to connect';

  @override
  String get splashSectionTitle => 'Splash Screen & Startup';

  @override
  String get skipSplashTitle => 'Skip Splash Screen';

  @override
  String get skipSplashSubtitle =>
      'Launch directly into Home without the 1.7s Portal Awakening';

  @override
  String get windowsSplashModeTitle => 'Windows Splash Style';

  @override
  String get windowsSplashInWindow => 'In-Window Seamless (1140×740)';

  @override
  String get windowsSplashFloatingCard => 'Floating Card (460×312)';

  @override
  String get debugControlsTitle => 'M2 Debug State & Splash Simulator';

  @override
  String get debugStateIdle => 'IDLE';

  @override
  String get debugStateConnecting => 'CONNECTING';

  @override
  String get debugStateConnected => 'CONNECTED';

  @override
  String get debugStateError => 'ERROR';

  @override
  String get debugSimulateConnect => 'Simulate Connect';

  @override
  String get debugSimulateError => 'Simulate Error';

  @override
  String get debugReplaySplash => 'Replay Splash (1.7s)';

  @override
  String get themeSectionTitle => 'Appearance & Theme';

  @override
  String get themeModeLabel => 'Color Theme';

  @override
  String get themeDark => 'Dark (Midnight Lapis)';

  @override
  String get themeLight => 'Light (Joshaghan Marble)';

  @override
  String get languageSectionTitle => 'Language & Typography';

  @override
  String get languageLabel => 'Interface Language';

  @override
  String get languageSystem => 'System';

  @override
  String get languageEnglish => 'English';

  @override
  String get languagePersian => 'فارسی';

  @override
  String get audioSectionTitle => 'Sonic Identity & Sound Effects';

  @override
  String get audioConnectionAlertsTitle => 'Connection & alert sounds';

  @override
  String get audioConnectionAlertsSubtitle =>
      'Play crystal cues on connect, disconnect, errors, and alerts';

  @override
  String get audioSplashChimeTitle => 'Splash screen startup chime';

  @override
  String get audioSplashChimeSubtitle =>
      'Play Portal Awakening sound on cold launch';

  @override
  String get audioTactileClicksTitle => 'Subtle UI toggle clicks';

  @override
  String get audioTactileClicksSubtitle =>
      'Soft tactile tick when toggling settings';

  @override
  String get audioPreviewTitle => 'Preview 6 Sound Effects';

  @override
  String get soundSplash => 'Splash';

  @override
  String get soundConnected => 'Connected';

  @override
  String get soundDisconnected => 'Disconnected';

  @override
  String get soundError => 'Error';

  @override
  String get soundNotification => 'Notification';

  @override
  String get soundTap => 'Tap';

  @override
  String get iconKitPreviewTitle => '48-Icon Kit (Pure Technical Monoline)';

  @override
  String get iconKitCountSubtitle =>
      '48 custom vector icons • zero third-party icon packs';

  @override
  String get typographyCheckTitle => 'Typography Weight Verification';

  @override
  String get typographyRegularSample =>
      'Regular (400): Azadi Means Digital Freedom';

  @override
  String get typographyBoldSample => 'Bold (700): Azadi Means Digital Freedom';

  @override
  String get typographyTimerSample => '01:42:18 • 48 ms';

  @override
  String get dismissLabel => 'Dismiss';

  @override
  String get learnMoreLabel => 'Learn More';

  @override
  String get sponsoredBadge => 'Sponsored';

  @override
  String get muteLabel => 'Mute';

  @override
  String get unmuteLabel => 'Unmute';

  @override
  String get skipAdLabel => 'Skip Ad';

  @override
  String skipAdCountdown(int seconds) {
    return 'Skip in ${seconds}s';
  }

  @override
  String get forcedUpdateTitle => 'Required Security Update';

  @override
  String forcedUpdateBody(String current, String requiredVersion) {
    return 'Version $current is no longer supported. Update to version $requiredVersion or newer to keep using Azadi VPN safely.';
  }

  @override
  String optionalUpdateTitle(String version) {
    return 'Update Available ($version)';
  }

  @override
  String get updateNowButton => 'Update Now';

  @override
  String get updatingLabel => 'Updating...';

  @override
  String get donateButtonLabel => 'Support Azadi VPN (Donate)';

  @override
  String get diagnosticsSectionTitle => 'Privacy, Config & Links';

  @override
  String get anonymousDiagnosticsTitle => 'Anonymous Diagnostics';

  @override
  String get anonymousDiagnosticsSubtitle =>
      'Send IP-free connection metrics & scrubbed crash traces without usernames or domains';

  @override
  String get remoteConfigStatusTitle => 'Signed Remote Configuration';

  @override
  String get remoteConfigRefreshButton => 'Refresh Now';

  @override
  String get remoteConfigSourceDefault => 'Built-in Safe Defaults';

  @override
  String get remoteConfigSourceCache => 'Verified Local Cache (Ed25519)';

  @override
  String get remoteConfigSourceRemote => 'Live Verified Config (Ed25519)';

  @override
  String get officialLinksTitle => 'Official Links';

  @override
  String get supportLinkLabel => 'Support';

  @override
  String get privacyPolicyLinkLabel => 'Privacy Policy';

  @override
  String get websiteLinkLabel => 'Official Website';

  @override
  String get closeButtonBehaviorTitle => 'Close Button Behavior';

  @override
  String get closeButtonBehaviorSubtitle =>
      'Action when clicking window × close button';

  @override
  String get closeBehaviorAskEveryTime => 'Ask every time';

  @override
  String get closeBehaviorMinimizeToTray => 'Minimize to System Tray';

  @override
  String get closeBehaviorQuitCompletely => 'Quit completely';

  @override
  String get closeConfirmTitle => 'Close Azadi VPN?';

  @override
  String get closeConfirmKeepOpenTooltip => 'Cancel and keep window open';

  @override
  String get closeConfirmTunnelIs => 'Tunnel is';

  @override
  String get closeConfirmStatusProtected => 'Protected';

  @override
  String get closeConfirmStatusConnecting => 'Connecting...';

  @override
  String get closeConfirmStatusDisconnected => 'Disconnected';

  @override
  String get closeConfirmStatusError => 'Connection Error';

  @override
  String get closeConfirmTrayTitle => 'Minimize to System Tray';

  @override
  String get closeConfirmRecommendedBadge => 'Recommended';

  @override
  String get closeConfirmTraySubtitle =>
      'Close this window and keep your VPN tunnel active in the background.';

  @override
  String get closeConfirmQuitTitle => 'Quit Azadi VPN completely';

  @override
  String get closeConfirmQuitSubtitle =>
      'Disconnect the active tunnel and exit the app from the System Tray.';

  @override
  String get closeConfirmRememberLabel =>
      'Remember my choice and don\'t ask again';

  @override
  String get closeConfirmRememberHint =>
      'Changeable anytime in Settings → General.';

  @override
  String get closeConfirmCancelButton => 'Cancel';

  @override
  String get closeConfirmActionMinimize => 'Minimize to Tray';

  @override
  String get closeConfirmActionQuit => 'Quit Azadi VPN';

  @override
  String get routeModeLabel => 'Connection Mode';

  @override
  String get routeAutoDirect => 'Aether (Direct)';

  @override
  String get aetherProtocolLabel => 'Aether Protocol';

  @override
  String get protocolMasqueAuto => 'Auto';

  @override
  String get protocolMasqueH3 => 'MASQUE H3';

  @override
  String get protocolMasqueH2 => 'MASQUE H2';

  @override
  String get protocolGool => 'Gool';

  @override
  String get protocolMim => 'MiM';

  @override
  String get protocolWireguard => 'WireGuard';

  @override
  String get countrySelectorLabel => 'Exit Location';

  @override
  String get countryAutoSmart => 'Auto / Smart';

  @override
  String get antiCensorshipSectionTitle => 'Advanced Anti-Censorship';

  @override
  String get dpiNoiseTitle => 'DPI Noise Profile';

  @override
  String get dpiNoiseSubtitle => 'Packet padding & obfuscation level';

  @override
  String get scanProfileTitle => 'Gateway Scan Profile';

  @override
  String get scanProfileSubtitle =>
      'Turbo connects fastest; Thorough sweeps deeper';

  @override
  String get tlsFragmentTitle => 'TLS Fragmentation';

  @override
  String get tlsFragmentSubtitle =>
      'Split TLS ClientHello to bypass SNI resets';

  @override
  String get tlsFragmentSizeLabel => 'Chunk Size (bytes)';

  @override
  String get tlsFragmentDelayLabel => 'Delay (ms)';

  @override
  String get echTitle => 'Encrypted Client Hello (ECH)';

  @override
  String get echSubtitle => 'Encrypt SNI via --ech auto & ECH GREASE';

  @override
  String get ipPriorityTitle => 'IP Family Priority';

  @override
  String get ipPrioritySubtitle =>
      'IPv4 Only (-4), Dual-Stack, or IPv6 Only (-6)';

  @override
  String get customMtuTitle => 'Custom TUN MTU';

  @override
  String get customMtuSubtitle => 'Wintun interface packet size (1200–1500)';

  @override
  String get upstreamProxyTitle => 'Upstream Chain Proxy';

  @override
  String get upstreamProxyHint =>
      'Optional socks5://127.0.0.1:1080 or http://...';

  @override
  String get rescanGatewayTooltip => 'Rescan Gateway';

  @override
  String get rescanGatewayProgress => 'Rescanning Gateway...';

  @override
  String get smartReconnectStatus => 'Reconnecting Tunnel...';

  @override
  String get freePlanSectionTitle => 'Free Plan';

  @override
  String get freePlanSmartTitle => 'Smart Connect';

  @override
  String get homePlanSmartTitle => 'Smart Connect';

  @override
  String get freePlanSmartBadge => 'Recommended';

  @override
  String get freePlanSmartSubtitle => 'Fastest automatic path';

  @override
  String get freePlanTurboTitle => 'WARP';

  @override
  String get homePlanTurboTitle => 'WARP';

  @override
  String get freePlanTurboBadge => 'Unlimited';

  @override
  String get freePlanTurboSubtitle => 'Unlimited • No Speed Limit';

  @override
  String get freePlanGlobalTitle => 'Global';

  @override
  String get homePlanGlobalTitle => 'Global';

  @override
  String get freePlanGlobalBadge => 'Auto-Balanced';

  @override
  String get freePlanGlobalSubtitle => 'Anti-Sanctions • Auto-Balanced';

  @override
  String get warpStageScanning => 'WARP is finding the best path...';

  @override
  String get warpStageQuickReconnect => 'WARP quick-reconnecting (~3s)...';

  @override
  String get serversHeaderTitle => 'Servers';

  @override
  String get serversTabAll => 'All';

  @override
  String get serversTabFavorites => 'Favorites';

  @override
  String get serversTabFree => 'Free';

  @override
  String get serversTabPro => 'Pro';

  @override
  String get serversSearchHint => 'Search country or city...';

  @override
  String get serversTestPingButton => 'Test Ping';

  @override
  String get serversTestingPingButton => 'Testing...';

  @override
  String get serversFreeSummary =>
      '3 free modes • Smart Connect, WARP & Global';

  @override
  String serversProSummary(int count) {
    return '$count Pro countries • Stage 2 Coming Soon';
  }

  @override
  String serversAllSummary(int count) {
    return '3 free modes • $count Pro countries (Coming Soon)';
  }

  @override
  String get proTeaserTitle => 'Unlock Pro Features';

  @override
  String get proTeaserSubtitle =>
      'Manual country selection, clean dedicated IPs, and maximum speed.';

  @override
  String get proTeaserButton => 'Upgrade to Pro';

  @override
  String get serversEmptyFreeSearch => 'No matching free modes found.';

  @override
  String get serversEmptyAllSearch => 'No matching servers found.';

  @override
  String get serversFavoritesEmptyTitle => 'No favorite servers yet';

  @override
  String get serversFavoritesEmptySubtitle =>
      'Dedicated Pro country nodes will support starring in Stage 2. Use the Free tab to switch between Smart Connect, WARP, and Global.';

  @override
  String get serversViewFreeModesButton => 'View Free Modes';

  @override
  String get proLocationsSectionTitle => 'Pro Countries';

  @override
  String get proComingSoonBadge => 'Coming Soon';

  @override
  String get proBadge => 'Pro';

  @override
  String get proLocationsSubtitle =>
      'Manual country selection, clean dedicated IP, maximum speed, and ad-free experience are coming in the Pro plan.';

  @override
  String proComingSoonNotice(String country) {
    return '$country (Pro) is coming soon — your active Free connection remains untouched.';
  }

  @override
  String get reportIssueTitle => 'Report an Issue';

  @override
  String get reportIssueSubtitle => 'Send feedback & scrubbed logs (Zero-IP)';

  @override
  String get reportIssueCategoryLabel => 'Category';

  @override
  String get reportIssueMessageLabel => 'Describe the issue';

  @override
  String get reportIssueMessageHint => 'What happened? (10–1000 characters)';

  @override
  String get reportIssueContactLabel => 'Contact (optional)';

  @override
  String get reportIssueContactHint =>
      'Optional Email or Telegram @handle for reply';

  @override
  String get reportIssueAttachLogsTitle =>
      'Attach scrubbed diagnostics log (No IP / No domains)';

  @override
  String get reportIssueSubmitButton => 'Send Report';

  @override
  String get reportIssueSending => 'Sending...';

  @override
  String get reportIssueSuccessMessage =>
      'Thank you! Your Zero-IP report was sent.';

  @override
  String get splitTunnelingTitle => 'Split Tunneling';

  @override
  String get splitTunnelingSubtitle =>
      'Choose which apps, domains, or IPs bypass or use the VPN';

  @override
  String get splitTunnelingOff => 'Off';

  @override
  String get splitTunnelingEnableLabel => 'Enable Split Tunneling';

  @override
  String get splitTunnelingStatusActive => 'Active';

  @override
  String get splitTunnelingStatusPaused => 'Paused';

  @override
  String get splitTunnelingHintActive =>
      'Rules below apply immediately while connected.';

  @override
  String get splitTunnelingHintPaused =>
      'Enable Split Tunneling to activate these rules.';

  @override
  String get splitTunnelingModeBypass => 'Bypass Selected';

  @override
  String get splitTunnelingModeBypassDesc => 'Connect directly without VPN';

  @override
  String get splitTunnelingModeOnly => 'Only Selected';

  @override
  String get splitTunnelingModeOnlyDesc => 'Only selected items use VPN';

  @override
  String get splitTunnelingProxyNote =>
      'Per-app split tunneling works in TUN mode. Domain & IP rules work in all modes.';

  @override
  String get splitTunnelingTabApps => 'Apps';

  @override
  String get splitTunnelingTabDomainsIps => 'Domains & IPs';

  @override
  String get splitTunnelingClearSelected => 'Clear selected';

  @override
  String get splitTunnelingSearchAppsHint =>
      'Search installed or running apps...';

  @override
  String get splitTunnelingAddExeButton => 'Add .exe';

  @override
  String get splitTunnelingBrowseExeButton => 'Browse...';

  @override
  String get splitTunnelingEnterExeHint => 'e.g. chrome.exe';

  @override
  String get splitTunnelingInvalidExe =>
      'Enter a valid executable ending in .exe (without path or quotes).';

  @override
  String splitTunnelingShowServicesCount(int count) {
    return 'Show background services ($count)';
  }

  @override
  String get splitTunnelingPinnedNote => 'Selected apps stay pinned at top';

  @override
  String get splitTunnelingBadgeCustom => 'Custom';

  @override
  String get splitTunnelingBadgeService => 'Service';

  @override
  String get splitTunnelingRunningBadge => 'Running';

  @override
  String get splitTunnelingInstalledBadge => 'Installed';

  @override
  String get splitTunnelingNoAppsFound =>
      'No matching apps found. Use Add .exe to enter a filename.';

  @override
  String get splitTunnelingExcludeLanTitle => 'Exclude Local Network (LAN)';

  @override
  String get splitTunnelingDomainIpHint =>
      'e.g. *.local, 192.168.1.0/24, example.com';

  @override
  String get splitTunnelingAddRuleButton => 'Add Rule';

  @override
  String get splitTunnelingInvalidDomainOrIp =>
      'Enter a valid domain (example.com / .ir) or IPv4 / CIDR (192.168.1.50).';

  @override
  String get splitTunnelingNoDomainIpRules =>
      'No domain or IP rules added yet.';

  @override
  String get splitTunnelingRuleTypeDomain => 'Domain';

  @override
  String get splitTunnelingRuleTypeIp => 'IP / CIDR';

  @override
  String get splitTunnelingFooterPaused =>
      'Paused • Rules will not apply until enabled';

  @override
  String get splitTunnelingFooterModeBypass => 'Bypass mode';

  @override
  String get splitTunnelingFooterModeOnly => 'Only-selected mode';

  @override
  String splitTunnelingFooterSummary(String mode, int apps, int rules) {
    return '$mode • $apps apps, $rules rules';
  }

  @override
  String get splitTunnelingSaveButton => 'Save Changes';

  @override
  String get splitTunnelingCancelButton => 'Cancel';

  @override
  String splitTunnelingCountApps(int count) {
    return '$count apps';
  }

  @override
  String splitTunnelingCountDomains(int count) {
    return '$count domains';
  }

  @override
  String splitTunnelingCountIps(int count) {
    return '$count IPs';
  }

  @override
  String get serversUpdatedToastDisconnected => 'Servers updated';

  @override
  String get serversUpdatedToastConnected =>
      'Servers updated — reconnect to apply changes';

  @override
  String supportEmailCopiedMessage(String email) {
    return 'Support email copied: $email';
  }

  @override
  String get supportEmailCopyLabel => 'Copy email';

  @override
  String get licenseLinkLabel => 'License (AGPL-3.0)';

  @override
  String get quickSettingsTileTitle => 'Quick Settings Tile';

  @override
  String get quickSettingsTileSubtitle =>
      'Connect or disconnect from Quick Settings';

  @override
  String get quickSettingsTileAddedBadge => 'Added';

  @override
  String get quickSettingsTileAddAction => 'Add';

  @override
  String get quickSettingsTilePromptTitle => 'Add Quick Settings Tile?';

  @override
  String get quickSettingsTilePromptBody =>
      'Connect or disconnect your VPN directly from your phone\'s Quick Settings panel without opening the app.';

  @override
  String get quickSettingsTilePromptAccept => 'Add Tile';

  @override
  String get quickSettingsTilePromptLater => 'Not Now';

  @override
  String get quickSettingsTileAddedSuccess =>
      'Azadi VPN tile added to Quick Settings';

  @override
  String get quickSettingsTileAlreadyAdded =>
      'Azadi VPN tile is already in Quick Settings';

  @override
  String get quickSettingsTileManualTitle => 'Add from Quick Settings';

  @override
  String get quickSettingsTileManualBody =>
      'Swipe down twice from the top of your screen, tap the Edit (pencil) icon, and drag \"Azadi VPN\" into your active Quick Settings tiles.';

  @override
  String get quickSettingsTileManualGotIt => 'Got It';
}
