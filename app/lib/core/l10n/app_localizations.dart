import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fa.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('fa'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Azadi VPN'**
  String get appTitle;

  /// No description provided for @primaryTagline.
  ///
  /// In en, this message translates to:
  /// **'Azadi Means Digital Freedom'**
  String get primaryTagline;

  /// No description provided for @statusBadge.
  ///
  /// In en, this message translates to:
  /// **'No-Logs • Open Source'**
  String get statusBadge;

  /// No description provided for @milestoneBadge.
  ///
  /// In en, this message translates to:
  /// **'Milestone 5 — Remote Control & Zero-IP Telemetry'**
  String get milestoneBadge;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @connectLabel.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get connectLabel;

  /// No description provided for @disconnectedStatus.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get disconnectedStatus;

  /// No description provided for @unifiedExperienceHint.
  ///
  /// In en, this message translates to:
  /// **'Single unified connection experience (core engine arrives in M3/M4)'**
  String get unifiedExperienceHint;

  /// No description provided for @vpnIdleChip.
  ///
  /// In en, this message translates to:
  /// **'Ready to Connect'**
  String get vpnIdleChip;

  /// No description provided for @vpnIdleHeading.
  ///
  /// In en, this message translates to:
  /// **'Tap Azadi Tower to Connect'**
  String get vpnIdleHeading;

  /// No description provided for @vpnIdleSub.
  ///
  /// In en, this message translates to:
  /// **'Your traffic is not encrypted yet'**
  String get vpnIdleSub;

  /// No description provided for @vpnConnectingChip.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get vpnConnectingChip;

  /// No description provided for @vpnConnectingHeading.
  ///
  /// In en, this message translates to:
  /// **'Creating secure tunnel...'**
  String get vpnConnectingHeading;

  /// No description provided for @vpnConnectingSub.
  ///
  /// In en, this message translates to:
  /// **'Aether MASQUE Handshake • Tap to cancel'**
  String get vpnConnectingSub;

  /// No description provided for @vpnConnectedChip.
  ///
  /// In en, this message translates to:
  /// **'Connected & Protected'**
  String get vpnConnectedChip;

  /// No description provided for @vpnConnectedHeading.
  ///
  /// In en, this message translates to:
  /// **'Secure tunnel active'**
  String get vpnConnectedHeading;

  /// No description provided for @vpnErrorChip.
  ///
  /// In en, this message translates to:
  /// **'Connection Failed'**
  String get vpnErrorChip;

  /// No description provided for @vpnErrorHeading.
  ///
  /// In en, this message translates to:
  /// **'Could not establish tunnel'**
  String get vpnErrorHeading;

  /// No description provided for @vpnErrorHandshakeTimeout.
  ///
  /// In en, this message translates to:
  /// **'Endpoint did not respond — tap to retry'**
  String get vpnErrorHandshakeTimeout;

  /// No description provided for @vpnErrorGlobalNodeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Global node will be active soon — please switch to Turbo mode for now.'**
  String get vpnErrorGlobalNodeUnavailable;

  /// No description provided for @vpnErrorCoreUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Native core engine activates in Milestone 3/4'**
  String get vpnErrorCoreUnavailable;

  /// No description provided for @vpnErrorNetworkUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Network unavailable — check connectivity and retry'**
  String get vpnErrorNetworkUnavailable;

  /// No description provided for @vpnErrorPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'VPN permission was not granted — tap to allow'**
  String get vpnErrorPermissionDenied;

  /// No description provided for @vpnErrorDisclosureDeclined.
  ///
  /// In en, this message translates to:
  /// **'Please accept the VPN privacy notice to connect'**
  String get vpnErrorDisclosureDeclined;

  /// No description provided for @vpnReconnectingChip.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting...'**
  String get vpnReconnectingChip;

  /// No description provided for @vpnDisclosureTitle.
  ///
  /// In en, this message translates to:
  /// **'VPN Privacy & Permission Notice'**
  String get vpnDisclosureTitle;

  /// No description provided for @vpnDisclosureBody.
  ///
  /// In en, this message translates to:
  /// **'Azadi VPN uses Android\'s system VpnService to create an encrypted tunnel from your device to the open network. We NEVER log your browsing history, DNS queries, or destination IPs, and NEVER inspect or intercept traffic from other apps.'**
  String get vpnDisclosureBody;

  /// No description provided for @vpnDisclosureAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept & Continue'**
  String get vpnDisclosureAccept;

  /// No description provided for @vpnDisclosureDecline.
  ///
  /// In en, this message translates to:
  /// **'Not Now'**
  String get vpnDisclosureDecline;

  /// No description provided for @vpnRoutingSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Routing & System Protection'**
  String get vpnRoutingSectionTitle;

  /// No description provided for @smartRouteTitle.
  ///
  /// In en, this message translates to:
  /// **'Smart Route'**
  String get smartRouteTitle;

  /// No description provided for @smartRouteSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Keep local network (LAN) and regional domestic traffic direct outside the tunnel'**
  String get smartRouteSubtitle;

  /// No description provided for @androidKillSwitchTitle.
  ///
  /// In en, this message translates to:
  /// **'Always-on VPN & Kill Switch'**
  String get androidKillSwitchTitle;

  /// No description provided for @androidKillSwitchSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Open Android VPN settings to enable Always-on VPN and block unencrypted traffic'**
  String get androidKillSwitchSubtitle;

  /// No description provided for @openSystemVpnSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Android VPN Settings'**
  String get openSystemVpnSettings;

  /// No description provided for @windowsConnectionModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Windows Connection Mode'**
  String get windowsConnectionModeTitle;

  /// No description provided for @windowsConnectionModeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'TUN captures all device apps; System & Local Proxy work without administrator privileges'**
  String get windowsConnectionModeSubtitle;

  /// No description provided for @windowsModeTun.
  ///
  /// In en, this message translates to:
  /// **'TUN (All Traffic)'**
  String get windowsModeTun;

  /// No description provided for @windowsModeSystemProxy.
  ///
  /// In en, this message translates to:
  /// **'System Proxy'**
  String get windowsModeSystemProxy;

  /// No description provided for @windowsModeLocalProxy.
  ///
  /// In en, this message translates to:
  /// **'Local Proxy (:10808)'**
  String get windowsModeLocalProxy;

  /// No description provided for @windowsServiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Background Tunnel Service'**
  String get windowsServiceTitle;

  /// No description provided for @windowsServiceInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed (Zero daily UAC prompts)'**
  String get windowsServiceInstalled;

  /// No description provided for @windowsServiceNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Not installed (UAC needed once per TUN start or install permanently)'**
  String get windowsServiceNotInstalled;

  /// No description provided for @windowsServiceInstallBtn.
  ///
  /// In en, this message translates to:
  /// **'Install Service'**
  String get windowsServiceInstallBtn;

  /// No description provided for @windowsServiceUninstallBtn.
  ///
  /// In en, this message translates to:
  /// **'Uninstall Service'**
  String get windowsServiceUninstallBtn;

  /// No description provided for @launchOnStartupTitle.
  ///
  /// In en, this message translates to:
  /// **'Launch on Windows Startup'**
  String get launchOnStartupTitle;

  /// No description provided for @launchOnStartupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Start Azadi VPN minimized in the System Tray when you sign in'**
  String get launchOnStartupSubtitle;

  /// No description provided for @launchOnStartupOpenWindowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Open the main Azadi VPN window on screen when you sign in'**
  String get launchOnStartupOpenWindowSubtitle;

  /// No description provided for @launchOnStartupSilentInTray.
  ///
  /// In en, this message translates to:
  /// **'Silent in System Tray'**
  String get launchOnStartupSilentInTray;

  /// No description provided for @launchOnStartupOpenWindow.
  ///
  /// In en, this message translates to:
  /// **'Open Window'**
  String get launchOnStartupOpenWindow;

  /// No description provided for @autoConnectTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-Connect on Launch'**
  String get autoConnectTitle;

  /// No description provided for @autoConnectSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Establish the encrypted tunnel automatically when Azadi VPN opens'**
  String get autoConnectSubtitle;

  /// No description provided for @killSwitchTitle.
  ///
  /// In en, this message translates to:
  /// **'Kill Switch'**
  String get killSwitchTitle;

  /// No description provided for @killSwitchSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Block traffic if tunnel drops'**
  String get killSwitchSubtitle;

  /// No description provided for @connectButtonConnectSemantic.
  ///
  /// In en, this message translates to:
  /// **'Connect to Azadi VPN'**
  String get connectButtonConnectSemantic;

  /// No description provided for @connectButtonCancelSemantic.
  ///
  /// In en, this message translates to:
  /// **'Cancel VPN connection'**
  String get connectButtonCancelSemantic;

  /// No description provided for @connectButtonDisconnectSemantic.
  ///
  /// In en, this message translates to:
  /// **'Disconnect Azadi VPN'**
  String get connectButtonDisconnectSemantic;

  /// No description provided for @splashBootAnd0.
  ///
  /// In en, this message translates to:
  /// **'Initializing secure core...'**
  String get splashBootAnd0;

  /// No description provided for @splashBootAnd1.
  ///
  /// In en, this message translates to:
  /// **'Loading smart routing rules...'**
  String get splashBootAnd1;

  /// No description provided for @splashBootAnd2.
  ///
  /// In en, this message translates to:
  /// **'Ready to connect'**
  String get splashBootAnd2;

  /// No description provided for @splashBootWin0.
  ///
  /// In en, this message translates to:
  /// **'Starting network core service...'**
  String get splashBootWin0;

  /// No description provided for @splashBootWin1.
  ///
  /// In en, this message translates to:
  /// **'Verifying Windows TUN interface...'**
  String get splashBootWin1;

  /// No description provided for @splashBootWin2.
  ///
  /// In en, this message translates to:
  /// **'Ready to connect'**
  String get splashBootWin2;

  /// No description provided for @splashSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Splash Screen & Startup'**
  String get splashSectionTitle;

  /// No description provided for @skipSplashTitle.
  ///
  /// In en, this message translates to:
  /// **'Skip Splash Screen'**
  String get skipSplashTitle;

  /// No description provided for @skipSplashSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Launch directly into Home without the 1.7s Portal Awakening'**
  String get skipSplashSubtitle;

  /// No description provided for @windowsSplashModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Windows Splash Style'**
  String get windowsSplashModeTitle;

  /// No description provided for @windowsSplashInWindow.
  ///
  /// In en, this message translates to:
  /// **'In-Window Seamless (1140×740)'**
  String get windowsSplashInWindow;

  /// No description provided for @windowsSplashFloatingCard.
  ///
  /// In en, this message translates to:
  /// **'Floating Card (460×312)'**
  String get windowsSplashFloatingCard;

  /// No description provided for @debugControlsTitle.
  ///
  /// In en, this message translates to:
  /// **'M2 Debug State & Splash Simulator'**
  String get debugControlsTitle;

  /// No description provided for @debugStateIdle.
  ///
  /// In en, this message translates to:
  /// **'IDLE'**
  String get debugStateIdle;

  /// No description provided for @debugStateConnecting.
  ///
  /// In en, this message translates to:
  /// **'CONNECTING'**
  String get debugStateConnecting;

  /// No description provided for @debugStateConnected.
  ///
  /// In en, this message translates to:
  /// **'CONNECTED'**
  String get debugStateConnected;

  /// No description provided for @debugStateError.
  ///
  /// In en, this message translates to:
  /// **'ERROR'**
  String get debugStateError;

  /// No description provided for @debugSimulateConnect.
  ///
  /// In en, this message translates to:
  /// **'Simulate Connect'**
  String get debugSimulateConnect;

  /// No description provided for @debugSimulateError.
  ///
  /// In en, this message translates to:
  /// **'Simulate Error'**
  String get debugSimulateError;

  /// No description provided for @debugReplaySplash.
  ///
  /// In en, this message translates to:
  /// **'Replay Splash (1.7s)'**
  String get debugReplaySplash;

  /// No description provided for @themeSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Appearance & Theme'**
  String get themeSectionTitle;

  /// No description provided for @themeModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Color Theme'**
  String get themeModeLabel;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark (Midnight Lapis)'**
  String get themeDark;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light (Joshaghan Marble)'**
  String get themeLight;

  /// No description provided for @languageSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Language & Typography'**
  String get languageSectionTitle;

  /// No description provided for @languageLabel.
  ///
  /// In en, this message translates to:
  /// **'Interface Language'**
  String get languageLabel;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languagePersian.
  ///
  /// In en, this message translates to:
  /// **'فارسی'**
  String get languagePersian;

  /// No description provided for @audioSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Sonic Identity & Sound Effects'**
  String get audioSectionTitle;

  /// No description provided for @audioConnectionAlertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Connection & alert sounds'**
  String get audioConnectionAlertsTitle;

  /// No description provided for @audioConnectionAlertsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Play crystal cues on connect, disconnect, errors, and alerts'**
  String get audioConnectionAlertsSubtitle;

  /// No description provided for @audioSplashChimeTitle.
  ///
  /// In en, this message translates to:
  /// **'Splash screen startup chime'**
  String get audioSplashChimeTitle;

  /// No description provided for @audioSplashChimeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Play Portal Awakening sound on cold launch'**
  String get audioSplashChimeSubtitle;

  /// No description provided for @audioTactileClicksTitle.
  ///
  /// In en, this message translates to:
  /// **'Subtle UI toggle clicks'**
  String get audioTactileClicksTitle;

  /// No description provided for @audioTactileClicksSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Soft tactile tick when toggling settings'**
  String get audioTactileClicksSubtitle;

  /// No description provided for @audioPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Preview 6 Sound Effects'**
  String get audioPreviewTitle;

  /// No description provided for @soundSplash.
  ///
  /// In en, this message translates to:
  /// **'Splash'**
  String get soundSplash;

  /// No description provided for @soundConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get soundConnected;

  /// No description provided for @soundDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get soundDisconnected;

  /// No description provided for @soundError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get soundError;

  /// No description provided for @soundNotification.
  ///
  /// In en, this message translates to:
  /// **'Notification'**
  String get soundNotification;

  /// No description provided for @soundTap.
  ///
  /// In en, this message translates to:
  /// **'Tap'**
  String get soundTap;

  /// No description provided for @iconKitPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'48-Icon Kit (Pure Technical Monoline)'**
  String get iconKitPreviewTitle;

  /// No description provided for @iconKitCountSubtitle.
  ///
  /// In en, this message translates to:
  /// **'48 custom vector icons • zero third-party icon packs'**
  String get iconKitCountSubtitle;

  /// No description provided for @typographyCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Typography Weight Verification'**
  String get typographyCheckTitle;

  /// No description provided for @typographyRegularSample.
  ///
  /// In en, this message translates to:
  /// **'Regular (400): Azadi Means Digital Freedom'**
  String get typographyRegularSample;

  /// No description provided for @typographyBoldSample.
  ///
  /// In en, this message translates to:
  /// **'Bold (700): Azadi Means Digital Freedom'**
  String get typographyBoldSample;

  /// No description provided for @typographyTimerSample.
  ///
  /// In en, this message translates to:
  /// **'01:42:18 • 48 ms'**
  String get typographyTimerSample;

  /// No description provided for @dismissLabel.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get dismissLabel;

  /// No description provided for @learnMoreLabel.
  ///
  /// In en, this message translates to:
  /// **'Learn More'**
  String get learnMoreLabel;

  /// No description provided for @sponsoredBadge.
  ///
  /// In en, this message translates to:
  /// **'Sponsored'**
  String get sponsoredBadge;

  /// No description provided for @muteLabel.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get muteLabel;

  /// No description provided for @unmuteLabel.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get unmuteLabel;

  /// No description provided for @skipAdLabel.
  ///
  /// In en, this message translates to:
  /// **'Skip Ad'**
  String get skipAdLabel;

  /// No description provided for @skipAdCountdown.
  ///
  /// In en, this message translates to:
  /// **'Skip in {seconds}s'**
  String skipAdCountdown(int seconds);

  /// No description provided for @forcedUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Required Security Update'**
  String get forcedUpdateTitle;

  /// No description provided for @forcedUpdateBody.
  ///
  /// In en, this message translates to:
  /// **'Version {current} is no longer supported. Update to version {requiredVersion} or newer to keep using Azadi VPN safely.'**
  String forcedUpdateBody(String current, String requiredVersion);

  /// No description provided for @optionalUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Available ({version})'**
  String optionalUpdateTitle(String version);

  /// No description provided for @updateNowButton.
  ///
  /// In en, this message translates to:
  /// **'Update Now'**
  String get updateNowButton;

  /// No description provided for @updatingLabel.
  ///
  /// In en, this message translates to:
  /// **'Updating...'**
  String get updatingLabel;

  /// No description provided for @donateButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Support Azadi VPN (Donate)'**
  String get donateButtonLabel;

  /// No description provided for @diagnosticsSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy, Config & Links'**
  String get diagnosticsSectionTitle;

  /// No description provided for @anonymousDiagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Anonymous Diagnostics'**
  String get anonymousDiagnosticsTitle;

  /// No description provided for @anonymousDiagnosticsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Send IP-free connection metrics & scrubbed crash traces without usernames or domains'**
  String get anonymousDiagnosticsSubtitle;

  /// No description provided for @remoteConfigStatusTitle.
  ///
  /// In en, this message translates to:
  /// **'Signed Remote Configuration'**
  String get remoteConfigStatusTitle;

  /// No description provided for @remoteConfigRefreshButton.
  ///
  /// In en, this message translates to:
  /// **'Refresh Now'**
  String get remoteConfigRefreshButton;

  /// No description provided for @remoteConfigSourceDefault.
  ///
  /// In en, this message translates to:
  /// **'Built-in Safe Defaults'**
  String get remoteConfigSourceDefault;

  /// No description provided for @remoteConfigSourceCache.
  ///
  /// In en, this message translates to:
  /// **'Verified Local Cache (Ed25519)'**
  String get remoteConfigSourceCache;

  /// No description provided for @remoteConfigSourceRemote.
  ///
  /// In en, this message translates to:
  /// **'Live Verified Config (Ed25519)'**
  String get remoteConfigSourceRemote;

  /// No description provided for @officialLinksTitle.
  ///
  /// In en, this message translates to:
  /// **'Official Links'**
  String get officialLinksTitle;

  /// No description provided for @supportLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get supportLinkLabel;

  /// No description provided for @privacyPolicyLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicyLinkLabel;

  /// No description provided for @websiteLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Official Website'**
  String get websiteLinkLabel;

  /// No description provided for @closeButtonBehaviorTitle.
  ///
  /// In en, this message translates to:
  /// **'Close Button Behavior'**
  String get closeButtonBehaviorTitle;

  /// No description provided for @closeButtonBehaviorSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Action when clicking window × close button'**
  String get closeButtonBehaviorSubtitle;

  /// No description provided for @closeBehaviorAskEveryTime.
  ///
  /// In en, this message translates to:
  /// **'Ask every time'**
  String get closeBehaviorAskEveryTime;

  /// No description provided for @closeBehaviorMinimizeToTray.
  ///
  /// In en, this message translates to:
  /// **'Minimize to System Tray'**
  String get closeBehaviorMinimizeToTray;

  /// No description provided for @closeBehaviorQuitCompletely.
  ///
  /// In en, this message translates to:
  /// **'Quit completely'**
  String get closeBehaviorQuitCompletely;

  /// No description provided for @closeConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Close Azadi VPN?'**
  String get closeConfirmTitle;

  /// No description provided for @closeConfirmKeepOpenTooltip.
  ///
  /// In en, this message translates to:
  /// **'Cancel and keep window open'**
  String get closeConfirmKeepOpenTooltip;

  /// No description provided for @closeConfirmTunnelIs.
  ///
  /// In en, this message translates to:
  /// **'Tunnel is'**
  String get closeConfirmTunnelIs;

  /// No description provided for @closeConfirmStatusProtected.
  ///
  /// In en, this message translates to:
  /// **'Protected'**
  String get closeConfirmStatusProtected;

  /// No description provided for @closeConfirmStatusConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get closeConfirmStatusConnecting;

  /// No description provided for @closeConfirmStatusDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get closeConfirmStatusDisconnected;

  /// No description provided for @closeConfirmStatusError.
  ///
  /// In en, this message translates to:
  /// **'Connection Error'**
  String get closeConfirmStatusError;

  /// No description provided for @closeConfirmTrayTitle.
  ///
  /// In en, this message translates to:
  /// **'Minimize to System Tray'**
  String get closeConfirmTrayTitle;

  /// No description provided for @closeConfirmRecommendedBadge.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get closeConfirmRecommendedBadge;

  /// No description provided for @closeConfirmTraySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Close this window and keep your VPN tunnel active in the background.'**
  String get closeConfirmTraySubtitle;

  /// No description provided for @closeConfirmQuitTitle.
  ///
  /// In en, this message translates to:
  /// **'Quit Azadi VPN completely'**
  String get closeConfirmQuitTitle;

  /// No description provided for @closeConfirmQuitSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Disconnect the active tunnel and exit the app from the System Tray.'**
  String get closeConfirmQuitSubtitle;

  /// No description provided for @closeConfirmRememberLabel.
  ///
  /// In en, this message translates to:
  /// **'Remember my choice and don\'t ask again'**
  String get closeConfirmRememberLabel;

  /// No description provided for @closeConfirmRememberHint.
  ///
  /// In en, this message translates to:
  /// **'Changeable anytime in Settings → General.'**
  String get closeConfirmRememberHint;

  /// No description provided for @closeConfirmCancelButton.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get closeConfirmCancelButton;

  /// No description provided for @closeConfirmActionMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimize to Tray'**
  String get closeConfirmActionMinimize;

  /// No description provided for @closeConfirmActionQuit.
  ///
  /// In en, this message translates to:
  /// **'Quit Azadi VPN'**
  String get closeConfirmActionQuit;

  /// No description provided for @routeModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Connection Mode'**
  String get routeModeLabel;

  /// No description provided for @routeAutoDirect.
  ///
  /// In en, this message translates to:
  /// **'Aether (Direct)'**
  String get routeAutoDirect;

  /// No description provided for @aetherProtocolLabel.
  ///
  /// In en, this message translates to:
  /// **'Aether Protocol'**
  String get aetherProtocolLabel;

  /// No description provided for @protocolMasqueAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get protocolMasqueAuto;

  /// No description provided for @protocolMasqueH3.
  ///
  /// In en, this message translates to:
  /// **'MASQUE H3'**
  String get protocolMasqueH3;

  /// No description provided for @protocolMasqueH2.
  ///
  /// In en, this message translates to:
  /// **'MASQUE H2'**
  String get protocolMasqueH2;

  /// No description provided for @protocolGool.
  ///
  /// In en, this message translates to:
  /// **'Gool'**
  String get protocolGool;

  /// No description provided for @protocolMim.
  ///
  /// In en, this message translates to:
  /// **'MiM'**
  String get protocolMim;

  /// No description provided for @protocolWireguard.
  ///
  /// In en, this message translates to:
  /// **'WireGuard'**
  String get protocolWireguard;

  /// No description provided for @countrySelectorLabel.
  ///
  /// In en, this message translates to:
  /// **'Exit Location'**
  String get countrySelectorLabel;

  /// No description provided for @countryAutoSmart.
  ///
  /// In en, this message translates to:
  /// **'Auto / Smart'**
  String get countryAutoSmart;

  /// No description provided for @antiCensorshipSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Advanced Anti-Censorship'**
  String get antiCensorshipSectionTitle;

  /// No description provided for @dpiNoiseTitle.
  ///
  /// In en, this message translates to:
  /// **'DPI Noise Profile'**
  String get dpiNoiseTitle;

  /// No description provided for @dpiNoiseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Packet padding & obfuscation level'**
  String get dpiNoiseSubtitle;

  /// No description provided for @scanProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Gateway Scan Profile'**
  String get scanProfileTitle;

  /// No description provided for @scanProfileSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Turbo connects fastest; Thorough sweeps deeper'**
  String get scanProfileSubtitle;

  /// No description provided for @tlsFragmentTitle.
  ///
  /// In en, this message translates to:
  /// **'TLS Fragmentation'**
  String get tlsFragmentTitle;

  /// No description provided for @tlsFragmentSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Split TLS ClientHello to bypass SNI resets'**
  String get tlsFragmentSubtitle;

  /// No description provided for @tlsFragmentSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Chunk Size (bytes)'**
  String get tlsFragmentSizeLabel;

  /// No description provided for @tlsFragmentDelayLabel.
  ///
  /// In en, this message translates to:
  /// **'Delay (ms)'**
  String get tlsFragmentDelayLabel;

  /// No description provided for @echTitle.
  ///
  /// In en, this message translates to:
  /// **'Encrypted Client Hello (ECH)'**
  String get echTitle;

  /// No description provided for @echSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Encrypt SNI via --ech auto & ECH GREASE'**
  String get echSubtitle;

  /// No description provided for @ipPriorityTitle.
  ///
  /// In en, this message translates to:
  /// **'IP Family Priority'**
  String get ipPriorityTitle;

  /// No description provided for @ipPrioritySubtitle.
  ///
  /// In en, this message translates to:
  /// **'IPv4 Only (-4), Dual-Stack, or IPv6 Only (-6)'**
  String get ipPrioritySubtitle;

  /// No description provided for @customMtuTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom TUN MTU'**
  String get customMtuTitle;

  /// No description provided for @customMtuSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Wintun interface packet size (1200–1500)'**
  String get customMtuSubtitle;

  /// No description provided for @upstreamProxyTitle.
  ///
  /// In en, this message translates to:
  /// **'Upstream Chain Proxy'**
  String get upstreamProxyTitle;

  /// No description provided for @upstreamProxyHint.
  ///
  /// In en, this message translates to:
  /// **'Optional socks5://127.0.0.1:1080 or http://...'**
  String get upstreamProxyHint;

  /// No description provided for @rescanGatewayTooltip.
  ///
  /// In en, this message translates to:
  /// **'Rescan Gateway'**
  String get rescanGatewayTooltip;

  /// No description provided for @rescanGatewayProgress.
  ///
  /// In en, this message translates to:
  /// **'Rescanning Gateway...'**
  String get rescanGatewayProgress;

  /// No description provided for @smartReconnectStatus.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting Tunnel...'**
  String get smartReconnectStatus;

  /// No description provided for @freePlanSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Free Plan'**
  String get freePlanSectionTitle;

  /// No description provided for @freePlanSmartTitle.
  ///
  /// In en, this message translates to:
  /// **'Smart Connect'**
  String get freePlanSmartTitle;

  /// No description provided for @homePlanSmartTitle.
  ///
  /// In en, this message translates to:
  /// **'Smart Connect'**
  String get homePlanSmartTitle;

  /// No description provided for @freePlanSmartBadge.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get freePlanSmartBadge;

  /// No description provided for @freePlanSmartSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Fastest automatic path'**
  String get freePlanSmartSubtitle;

  /// No description provided for @freePlanTurboTitle.
  ///
  /// In en, this message translates to:
  /// **'WARP'**
  String get freePlanTurboTitle;

  /// No description provided for @homePlanTurboTitle.
  ///
  /// In en, this message translates to:
  /// **'WARP'**
  String get homePlanTurboTitle;

  /// No description provided for @freePlanTurboBadge.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get freePlanTurboBadge;

  /// No description provided for @freePlanTurboSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlimited • No Speed Limit'**
  String get freePlanTurboSubtitle;

  /// No description provided for @freePlanGlobalTitle.
  ///
  /// In en, this message translates to:
  /// **'Global'**
  String get freePlanGlobalTitle;

  /// No description provided for @homePlanGlobalTitle.
  ///
  /// In en, this message translates to:
  /// **'Global'**
  String get homePlanGlobalTitle;

  /// No description provided for @freePlanGlobalBadge.
  ///
  /// In en, this message translates to:
  /// **'Auto-Balanced'**
  String get freePlanGlobalBadge;

  /// No description provided for @freePlanGlobalSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Anti-Sanctions • Auto-Balanced'**
  String get freePlanGlobalSubtitle;

  /// No description provided for @warpStageScanning.
  ///
  /// In en, this message translates to:
  /// **'WARP is finding the best path...'**
  String get warpStageScanning;

  /// No description provided for @warpStageQuickReconnect.
  ///
  /// In en, this message translates to:
  /// **'WARP quick-reconnecting (~3s)...'**
  String get warpStageQuickReconnect;

  /// No description provided for @serversHeaderTitle.
  ///
  /// In en, this message translates to:
  /// **'Servers'**
  String get serversHeaderTitle;

  /// No description provided for @serversTabAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get serversTabAll;

  /// No description provided for @serversTabFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get serversTabFavorites;

  /// No description provided for @serversTabFree.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get serversTabFree;

  /// No description provided for @serversTabPro.
  ///
  /// In en, this message translates to:
  /// **'Pro'**
  String get serversTabPro;

  /// No description provided for @serversSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search country or city...'**
  String get serversSearchHint;

  /// No description provided for @serversTestPingButton.
  ///
  /// In en, this message translates to:
  /// **'Test Ping'**
  String get serversTestPingButton;

  /// No description provided for @serversTestingPingButton.
  ///
  /// In en, this message translates to:
  /// **'Testing...'**
  String get serversTestingPingButton;

  /// No description provided for @serversFreeSummary.
  ///
  /// In en, this message translates to:
  /// **'3 free modes • Smart Connect, WARP & Global'**
  String get serversFreeSummary;

  /// No description provided for @serversProSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} Pro countries • Stage 2 Coming Soon'**
  String serversProSummary(int count);

  /// No description provided for @serversAllSummary.
  ///
  /// In en, this message translates to:
  /// **'3 free modes • {count} Pro countries (Coming Soon)'**
  String serversAllSummary(int count);

  /// No description provided for @proTeaserTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock Pro Features'**
  String get proTeaserTitle;

  /// No description provided for @proTeaserSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manual country selection, clean dedicated IPs, and maximum speed.'**
  String get proTeaserSubtitle;

  /// No description provided for @proTeaserButton.
  ///
  /// In en, this message translates to:
  /// **'Upgrade to Pro'**
  String get proTeaserButton;

  /// No description provided for @serversEmptyFreeSearch.
  ///
  /// In en, this message translates to:
  /// **'No matching free modes found.'**
  String get serversEmptyFreeSearch;

  /// No description provided for @serversEmptyAllSearch.
  ///
  /// In en, this message translates to:
  /// **'No matching servers found.'**
  String get serversEmptyAllSearch;

  /// No description provided for @serversFavoritesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No favorite servers yet'**
  String get serversFavoritesEmptyTitle;

  /// No description provided for @serversFavoritesEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Dedicated Pro country nodes will support starring in Stage 2. Use the Free tab to switch between Smart Connect, WARP, and Global.'**
  String get serversFavoritesEmptySubtitle;

  /// No description provided for @serversViewFreeModesButton.
  ///
  /// In en, this message translates to:
  /// **'View Free Modes'**
  String get serversViewFreeModesButton;

  /// No description provided for @proLocationsSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Pro Countries'**
  String get proLocationsSectionTitle;

  /// No description provided for @proComingSoonBadge.
  ///
  /// In en, this message translates to:
  /// **'Coming Soon'**
  String get proComingSoonBadge;

  /// No description provided for @proBadge.
  ///
  /// In en, this message translates to:
  /// **'Pro'**
  String get proBadge;

  /// No description provided for @proLocationsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manual country selection, clean dedicated IP, maximum speed, and ad-free experience are coming in the Pro plan.'**
  String get proLocationsSubtitle;

  /// No description provided for @proComingSoonNotice.
  ///
  /// In en, this message translates to:
  /// **'{country} (Pro) is coming soon — your active Free connection remains untouched.'**
  String proComingSoonNotice(String country);

  /// No description provided for @reportIssueTitle.
  ///
  /// In en, this message translates to:
  /// **'Report an Issue'**
  String get reportIssueTitle;

  /// No description provided for @reportIssueSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Send feedback & scrubbed logs (Zero-IP)'**
  String get reportIssueSubtitle;

  /// No description provided for @reportIssueCategoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get reportIssueCategoryLabel;

  /// No description provided for @reportIssueMessageLabel.
  ///
  /// In en, this message translates to:
  /// **'Describe the issue'**
  String get reportIssueMessageLabel;

  /// No description provided for @reportIssueMessageHint.
  ///
  /// In en, this message translates to:
  /// **'What happened? (10–1000 characters)'**
  String get reportIssueMessageHint;

  /// No description provided for @reportIssueContactLabel.
  ///
  /// In en, this message translates to:
  /// **'Contact (optional)'**
  String get reportIssueContactLabel;

  /// No description provided for @reportIssueContactHint.
  ///
  /// In en, this message translates to:
  /// **'Optional Email or Telegram @handle for reply'**
  String get reportIssueContactHint;

  /// No description provided for @reportIssueAttachLogsTitle.
  ///
  /// In en, this message translates to:
  /// **'Attach scrubbed diagnostics log (No IP / No domains)'**
  String get reportIssueAttachLogsTitle;

  /// No description provided for @reportIssueSubmitButton.
  ///
  /// In en, this message translates to:
  /// **'Send Report'**
  String get reportIssueSubmitButton;

  /// No description provided for @reportIssueSending.
  ///
  /// In en, this message translates to:
  /// **'Sending...'**
  String get reportIssueSending;

  /// No description provided for @reportIssueSuccessMessage.
  ///
  /// In en, this message translates to:
  /// **'Thank you! Your Zero-IP report was sent.'**
  String get reportIssueSuccessMessage;

  /// No description provided for @splitTunnelingTitle.
  ///
  /// In en, this message translates to:
  /// **'Split Tunneling'**
  String get splitTunnelingTitle;

  /// No description provided for @splitTunnelingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose which apps, domains, or IPs bypass or use the VPN'**
  String get splitTunnelingSubtitle;

  /// No description provided for @splitTunnelingOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get splitTunnelingOff;

  /// No description provided for @splitTunnelingEnableLabel.
  ///
  /// In en, this message translates to:
  /// **'Enable Split Tunneling'**
  String get splitTunnelingEnableLabel;

  /// No description provided for @splitTunnelingStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get splitTunnelingStatusActive;

  /// No description provided for @splitTunnelingStatusPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get splitTunnelingStatusPaused;

  /// No description provided for @splitTunnelingHintActive.
  ///
  /// In en, this message translates to:
  /// **'Rules below apply immediately while connected.'**
  String get splitTunnelingHintActive;

  /// No description provided for @splitTunnelingHintPaused.
  ///
  /// In en, this message translates to:
  /// **'Enable Split Tunneling to activate these rules.'**
  String get splitTunnelingHintPaused;

  /// No description provided for @splitTunnelingModeBypass.
  ///
  /// In en, this message translates to:
  /// **'Bypass Selected'**
  String get splitTunnelingModeBypass;

  /// No description provided for @splitTunnelingModeBypassDesc.
  ///
  /// In en, this message translates to:
  /// **'Connect directly without VPN'**
  String get splitTunnelingModeBypassDesc;

  /// No description provided for @splitTunnelingModeOnly.
  ///
  /// In en, this message translates to:
  /// **'Only Selected'**
  String get splitTunnelingModeOnly;

  /// No description provided for @splitTunnelingModeOnlyDesc.
  ///
  /// In en, this message translates to:
  /// **'Only selected items use VPN'**
  String get splitTunnelingModeOnlyDesc;

  /// No description provided for @splitTunnelingProxyNote.
  ///
  /// In en, this message translates to:
  /// **'Per-app split tunneling works in TUN mode. Domain & IP rules work in all modes.'**
  String get splitTunnelingProxyNote;

  /// No description provided for @splitTunnelingTabApps.
  ///
  /// In en, this message translates to:
  /// **'Apps'**
  String get splitTunnelingTabApps;

  /// No description provided for @splitTunnelingTabDomainsIps.
  ///
  /// In en, this message translates to:
  /// **'Domains & IPs'**
  String get splitTunnelingTabDomainsIps;

  /// No description provided for @splitTunnelingClearSelected.
  ///
  /// In en, this message translates to:
  /// **'Clear selected'**
  String get splitTunnelingClearSelected;

  /// No description provided for @splitTunnelingSearchAppsHint.
  ///
  /// In en, this message translates to:
  /// **'Search installed or running apps...'**
  String get splitTunnelingSearchAppsHint;

  /// No description provided for @splitTunnelingAddExeButton.
  ///
  /// In en, this message translates to:
  /// **'Add .exe'**
  String get splitTunnelingAddExeButton;

  /// No description provided for @splitTunnelingBrowseExeButton.
  ///
  /// In en, this message translates to:
  /// **'Browse...'**
  String get splitTunnelingBrowseExeButton;

  /// No description provided for @splitTunnelingEnterExeHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. chrome.exe'**
  String get splitTunnelingEnterExeHint;

  /// No description provided for @splitTunnelingInvalidExe.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid executable ending in .exe (without path or quotes).'**
  String get splitTunnelingInvalidExe;

  /// No description provided for @splitTunnelingShowServicesCount.
  ///
  /// In en, this message translates to:
  /// **'Show background services ({count})'**
  String splitTunnelingShowServicesCount(int count);

  /// No description provided for @splitTunnelingPinnedNote.
  ///
  /// In en, this message translates to:
  /// **'Selected apps stay pinned at top'**
  String get splitTunnelingPinnedNote;

  /// No description provided for @splitTunnelingBadgeCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get splitTunnelingBadgeCustom;

  /// No description provided for @splitTunnelingBadgeService.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get splitTunnelingBadgeService;

  /// No description provided for @splitTunnelingRunningBadge.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get splitTunnelingRunningBadge;

  /// No description provided for @splitTunnelingInstalledBadge.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get splitTunnelingInstalledBadge;

  /// No description provided for @splitTunnelingNoAppsFound.
  ///
  /// In en, this message translates to:
  /// **'No matching apps found. Use Add .exe to enter a filename.'**
  String get splitTunnelingNoAppsFound;

  /// No description provided for @splitTunnelingExcludeLanTitle.
  ///
  /// In en, this message translates to:
  /// **'Exclude Local Network (LAN)'**
  String get splitTunnelingExcludeLanTitle;

  /// No description provided for @splitTunnelingDomainIpHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. *.local, 192.168.1.0/24, example.com'**
  String get splitTunnelingDomainIpHint;

  /// No description provided for @splitTunnelingAddRuleButton.
  ///
  /// In en, this message translates to:
  /// **'Add Rule'**
  String get splitTunnelingAddRuleButton;

  /// No description provided for @splitTunnelingInvalidDomainOrIp.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid domain (example.com / .ir) or IPv4 / CIDR (192.168.1.50).'**
  String get splitTunnelingInvalidDomainOrIp;

  /// No description provided for @splitTunnelingNoDomainIpRules.
  ///
  /// In en, this message translates to:
  /// **'No domain or IP rules added yet.'**
  String get splitTunnelingNoDomainIpRules;

  /// No description provided for @splitTunnelingRuleTypeDomain.
  ///
  /// In en, this message translates to:
  /// **'Domain'**
  String get splitTunnelingRuleTypeDomain;

  /// No description provided for @splitTunnelingRuleTypeIp.
  ///
  /// In en, this message translates to:
  /// **'IP / CIDR'**
  String get splitTunnelingRuleTypeIp;

  /// No description provided for @splitTunnelingFooterPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused • Rules will not apply until enabled'**
  String get splitTunnelingFooterPaused;

  /// No description provided for @splitTunnelingFooterModeBypass.
  ///
  /// In en, this message translates to:
  /// **'Bypass mode'**
  String get splitTunnelingFooterModeBypass;

  /// No description provided for @splitTunnelingFooterModeOnly.
  ///
  /// In en, this message translates to:
  /// **'Only-selected mode'**
  String get splitTunnelingFooterModeOnly;

  /// No description provided for @splitTunnelingFooterSummary.
  ///
  /// In en, this message translates to:
  /// **'{mode} • {apps} apps, {rules} rules'**
  String splitTunnelingFooterSummary(String mode, int apps, int rules);

  /// No description provided for @splitTunnelingSaveButton.
  ///
  /// In en, this message translates to:
  /// **'Save Changes'**
  String get splitTunnelingSaveButton;

  /// No description provided for @splitTunnelingCancelButton.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get splitTunnelingCancelButton;

  /// No description provided for @splitTunnelingCountApps.
  ///
  /// In en, this message translates to:
  /// **'{count} apps'**
  String splitTunnelingCountApps(int count);

  /// No description provided for @splitTunnelingCountDomains.
  ///
  /// In en, this message translates to:
  /// **'{count} domains'**
  String splitTunnelingCountDomains(int count);

  /// No description provided for @splitTunnelingCountIps.
  ///
  /// In en, this message translates to:
  /// **'{count} IPs'**
  String splitTunnelingCountIps(int count);

  /// No description provided for @serversUpdatedToastDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Servers updated'**
  String get serversUpdatedToastDisconnected;

  /// No description provided for @serversUpdatedToastConnected.
  ///
  /// In en, this message translates to:
  /// **'Servers updated — reconnect to apply changes'**
  String get serversUpdatedToastConnected;

  /// No description provided for @supportEmailCopiedMessage.
  ///
  /// In en, this message translates to:
  /// **'Support email copied: {email}'**
  String supportEmailCopiedMessage(String email);

  /// No description provided for @supportEmailCopyLabel.
  ///
  /// In en, this message translates to:
  /// **'Copy email'**
  String get supportEmailCopyLabel;

  /// No description provided for @licenseLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'License (AGPL-3.0)'**
  String get licenseLinkLabel;

  /// No description provided for @quickSettingsTileTitle.
  ///
  /// In en, this message translates to:
  /// **'Quick Settings Tile'**
  String get quickSettingsTileTitle;

  /// No description provided for @quickSettingsTileSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Connect or disconnect from Quick Settings'**
  String get quickSettingsTileSubtitle;

  /// No description provided for @quickSettingsTileAddedBadge.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get quickSettingsTileAddedBadge;

  /// No description provided for @quickSettingsTileAddAction.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get quickSettingsTileAddAction;

  /// No description provided for @quickSettingsTilePromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Quick Settings Tile?'**
  String get quickSettingsTilePromptTitle;

  /// No description provided for @quickSettingsTilePromptBody.
  ///
  /// In en, this message translates to:
  /// **'Connect or disconnect your VPN directly from your phone\'s Quick Settings panel without opening the app.'**
  String get quickSettingsTilePromptBody;

  /// No description provided for @quickSettingsTilePromptAccept.
  ///
  /// In en, this message translates to:
  /// **'Add Tile'**
  String get quickSettingsTilePromptAccept;

  /// No description provided for @quickSettingsTilePromptLater.
  ///
  /// In en, this message translates to:
  /// **'Not Now'**
  String get quickSettingsTilePromptLater;

  /// No description provided for @quickSettingsTileAddedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Azadi VPN tile added to Quick Settings'**
  String get quickSettingsTileAddedSuccess;

  /// No description provided for @quickSettingsTileAlreadyAdded.
  ///
  /// In en, this message translates to:
  /// **'Azadi VPN tile is already in Quick Settings'**
  String get quickSettingsTileAlreadyAdded;

  /// No description provided for @quickSettingsTileManualTitle.
  ///
  /// In en, this message translates to:
  /// **'Add from Quick Settings'**
  String get quickSettingsTileManualTitle;

  /// No description provided for @quickSettingsTileManualBody.
  ///
  /// In en, this message translates to:
  /// **'Swipe down twice from the top of your screen, tap the Edit (pencil) icon, and drag \"Azadi VPN\" into your active Quick Settings tiles.'**
  String get quickSettingsTileManualBody;

  /// No description provided for @quickSettingsTileManualGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got It'**
  String get quickSettingsTileManualGotIt;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'fa'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fa':
      return AppLocalizationsFa();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
