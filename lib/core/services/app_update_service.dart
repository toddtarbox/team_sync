import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:team_sync/core/config/app_version.dart';

/// Outcome of an explicit or automatic update check.
enum AppUpdateCheckResult {
  /// A new patch was downloaded and is ready once the app restarts.
  updateDownloaded,

  /// A patch was already downloaded (e.g. by auto-update) and requires restart.
  restartRequired,

  /// The app is already running the latest release/patch.
  upToDate,

  /// Shorebird updater is unavailable (web, debug, or non-Shorebird build).
  unavailable,

  /// An error occurred while checking for or downloading an update.
  failed,
}

/// Manages Shorebird OTA update checks, restart prompts, and post-update
/// confirmation across both Shorebird patches and app store releases.
class AppUpdateService extends ChangeNotifier {
  static const String _lastSeenVersionKey = 'last_seen_app_version_fingerprint';
  static const Duration defaultAutoCheckCooldown = Duration(minutes: 5);

  static AppUpdateService _instance = AppUpdateService();

  /// Shared singleton instance used by the app.
  static AppUpdateService get instance => _instance;

  /// Replaces the singleton instance in tests.
  @visibleForTesting
  static void setInstanceForTesting(AppUpdateService service) {
    _instance = service;
  }

  /// Restores a fresh default singleton instance in tests.
  @visibleForTesting
  static void resetInstanceForTesting() {
    _instance = AppUpdateService();
  }

  AppUpdateService({
    ShorebirdUpdater? updater,
    Future<SharedPreferences> Function()? preferencesLoader,
    Future<({String version, String buildNumber})> Function()?
        packageInfoLoader,
    String? appVersion,
    String? appBuildNumber,
    String? appFullVersion,
    Duration autoCheckCooldown = defaultAutoCheckCooldown,
    DateTime Function()? clock,
    bool? isWebOverride,
  })  : _injectedUpdater = updater,
        _preferencesLoader =
            preferencesLoader ?? SharedPreferences.getInstance,
        _packageInfoLoader = packageInfoLoader,
        _hasExplicitVersionOverride =
            appVersion != null || appBuildNumber != null || appFullVersion != null,
        _installedVersion = appVersion ??
            (appFullVersion != null
                ? appFullVersion.split('+').first
                : AppVersion.version),
        _installedBuildNumber = appBuildNumber ??
            (appFullVersion != null && appFullVersion.contains('+')
                ? appFullVersion.split('+').last
                : AppVersion.buildNumber),
        _autoCheckCooldown = autoCheckCooldown,
        _clock = clock ?? DateTime.now,
        _isWeb = isWebOverride ?? kIsWeb;

  final ShorebirdUpdater? _injectedUpdater;
  ShorebirdUpdater? _lazyUpdater;
  final Future<SharedPreferences> Function() _preferencesLoader;
  final Future<({String version, String buildNumber})> Function()?
      _packageInfoLoader;
  final bool _hasExplicitVersionOverride;
  String _installedVersion;
  String _installedBuildNumber;
  final Duration _autoCheckCooldown;
  final DateTime Function() _clock;
  final bool _isWeb;

  bool _initialized = false;
  Future<void>? _initFuture;
  Future<AppUpdateCheckResult>? _inFlightCheck;

  int? _currentPatchNumber;
  int? _nextPatchNumber;
  bool _isCheckingForUpdates = false;
  bool _isDownloadingUpdate = false;
  bool _isUpdateReady = false;
  bool _restartBannerDismissed = false;
  bool _justUpdated = false;
  bool _updateSuccessDismissed = false;
  DateTime? _lastAutoCheckAt;

  ShorebirdUpdater? get _updater {
    if (_isWeb) return null;
    if (_injectedUpdater != null) return _injectedUpdater;
    return _lazyUpdater ??= ShorebirdUpdater();
  }

  /// Whether Shorebird OTA updates are supported in the current build.
  bool get isUpdaterAvailable => _updater?.isAvailable ?? false;

  /// Currently active Shorebird patch number, or `null` if on the base release.
  int? get currentPatchNumber => _currentPatchNumber;

  /// Downloaded Shorebird patch waiting for restart, if known.
  int? get nextPatchNumber => _nextPatchNumber;

  /// Installed binary semantic version (e.g. `1.14.14`).
  ///
  /// Read from the OS package metadata (`PackageInfo`) when available, falling
  /// back to [AppVersion.version].
  String get installedVersion => _installedVersion;

  /// Installed binary build number (e.g. `160`).
  String get installedBuildNumber => _installedBuildNumber;

  /// Installed binary full version string (e.g. `1.14.14+160`).
  String get installedFullVersion => '$_installedVersion+$_installedBuildNumber';

  /// Semantic version (alias for [installedVersion]).
  String get appVersion => _installedVersion;

  /// Full version string (alias for [installedFullVersion]).
  String get appFullVersion => installedFullVersion;

  bool get isCheckingForUpdates => _isCheckingForUpdates;
  bool get isDownloadingUpdate => _isDownloadingUpdate;
  bool get isBusy => _isCheckingForUpdates || _isDownloadingUpdate;

  /// True once a downloaded patch is waiting for an app restart.
  bool get isUpdateReady => _isUpdateReady;

  /// Whether the "restart to apply update" top banner should be shown.
  bool get showRestartBanner => _isUpdateReady && !_restartBannerDismissed;

  /// Whether the "app updated successfully" top banner should be shown.
  bool get showUpdateSuccessBanner => _justUpdated && !_updateSuccessDismissed;

  /// True if the app just launched into a newer store version or patch.
  bool get didJustUpdate => _justUpdated;

  /// Builds a stable fingerprint combining store version+build and Shorebird patch.
  static String buildVersionFingerprint({
    required String fullVersion,
    int? patchNumber,
  }) {
    if (patchNumber != null && patchNumber > 0) {
      return '$fullVersion+patch.$patchNumber';
    }
    return fullVersion;
  }

  /// Initializes patch info, checks whether this launch completed an update
  /// (either store release or Shorebird patch), and triggers a non-blocking
  /// background check for new Shorebird patches.
  Future<void> initialize({bool triggerBackgroundCheck = true}) {
    if (_initialized) return Future.value();
    return _initFuture ??= _runInitialize(
      triggerBackgroundCheck: triggerBackgroundCheck,
    );
  }

  Future<void> _runInitialize({required bool triggerBackgroundCheck}) async {
    try {
      await _readInstalledVersionSafely();
      await _readCurrentPatchSafely();
      await _checkAndRecordVersionUpdate();
      _initialized = true;
      notifyListeners();

      if (triggerBackgroundCheck) {
        // Never block startup on network calls.
        unawaited(checkForUpdateAndDownload(isManual: false));
      }
    } catch (e) {
      debugPrint('AppUpdateService.initialize failed: $e');
    } finally {
      _initFuture = null;
    }
  }

  Future<void> _readInstalledVersionSafely() async {
    if (_hasExplicitVersionOverride && _packageInfoLoader == null) {
      return;
    }
    try {
      final info = _packageInfoLoader != null
          ? await _packageInfoLoader()
          : await PackageInfo.fromPlatform().then(
              (p) => (version: p.version, buildNumber: p.buildNumber),
            );
      if (info.version.isNotEmpty) {
        _installedVersion = info.version;
      }
      if (info.buildNumber.isNotEmpty) {
        _installedBuildNumber = info.buildNumber;
      }
    } catch (e) {
      // Expected on older binaries receiving an OTA patch before
      // package_info_plus is compiled in, or in unit tests without mocks.
      debugPrint('Falling back to AppVersion constants: $e');
    }
  }

  Future<void> _readCurrentPatchSafely() async {
    final updater = _updater;
    if (updater == null || !updater.isAvailable) {
      _currentPatchNumber = null;
      return;
    }

    try {
      final patch = await updater.readCurrentPatch();
      _currentPatchNumber = patch?.number;
    } catch (e) {
      debugPrint('Failed to read current Shorebird patch: $e');
    }
  }

  Future<void> _readNextPatchSafely() async {
    final updater = _updater;
    if (updater == null || !updater.isAvailable) return;

    try {
      final patch = await updater.readNextPatch();
      _nextPatchNumber = patch?.number;
    } catch (e) {
      debugPrint('Failed to read next Shorebird patch: $e');
    }
  }

  Future<void> _checkAndRecordVersionUpdate() async {
    try {
      final prefs = await _preferencesLoader();
      final currentFingerprint = buildVersionFingerprint(
        fullVersion: installedFullVersion,
        patchNumber: _currentPatchNumber,
      );
      final lastSeen = prefs.getString(_lastSeenVersionKey);

      if (lastSeen == null) {
        // First launch with update tracking: record silently so new installs
        // don't see an "App updated!" banner.
        await prefs.setString(_lastSeenVersionKey, currentFingerprint);
      } else if (lastSeen != currentFingerprint) {
        await prefs.setString(_lastSeenVersionKey, currentFingerprint);
        _justUpdated = true;
        _updateSuccessDismissed = false;
      }
    } catch (e) {
      debugPrint('Failed to check/record app version update: $e');
    }
  }

  /// Checks Shorebird for an available patch and downloads it if outdated.
  ///
  /// When [isManual] is `false`, checks are throttled by [_autoCheckCooldown]
  /// and skipped if an update is already ready for restart.
  Future<AppUpdateCheckResult> checkForUpdateAndDownload({
    bool isManual = false,
  }) async {
    final updater = _updater;
    if (updater == null || !updater.isAvailable) {
      return AppUpdateCheckResult.unavailable;
    }

    // If a check is already running, reuse its result so concurrent callers
    // (e.g. startup auto-check + Settings button) never collide.
    if (_inFlightCheck != null) {
      final result = await _inFlightCheck!;
      if (isManual &&
          (result == AppUpdateCheckResult.restartRequired ||
              result == AppUpdateCheckResult.updateDownloaded)) {
        _restartBannerDismissed = false;
        notifyListeners();
      }
      return result;
    }

    if (!isManual) {
      if (_isUpdateReady) {
        return AppUpdateCheckResult.restartRequired;
      }
      if (_lastAutoCheckAt != null &&
          _clock().difference(_lastAutoCheckAt!) < _autoCheckCooldown) {
        return AppUpdateCheckResult.upToDate;
      }
    }

    final future = _performCheckAndDownload(
      updater: updater,
      isManual: isManual,
    );
    _inFlightCheck = future;
    try {
      return await future;
    } finally {
      _inFlightCheck = null;
    }
  }

  Future<AppUpdateCheckResult> _performCheckAndDownload({
    required ShorebirdUpdater updater,
    required bool isManual,
  }) async {
    _isCheckingForUpdates = true;
    notifyListeners();

    try {
      final status = await updater.checkForUpdate();
      _lastAutoCheckAt = _clock();

      switch (status) {
        case UpdateStatus.upToDate:
          return AppUpdateCheckResult.upToDate;

        case UpdateStatus.unavailable:
          return AppUpdateCheckResult.unavailable;

        case UpdateStatus.restartRequired:
          await _readNextPatchSafely();
          _isUpdateReady = true;
          if (isManual) {
            _restartBannerDismissed = false;
          }
          return AppUpdateCheckResult.restartRequired;

        case UpdateStatus.outdated:
          _isCheckingForUpdates = false;
          _isDownloadingUpdate = true;
          notifyListeners();

          try {
            await updater.update();
            await _readNextPatchSafely();
            _isUpdateReady = true;
            _restartBannerDismissed = false;
            return AppUpdateCheckResult.updateDownloaded;
          } on UpdateException catch (e) {
            // If Shorebird's background auto_update already finished installing
            // the patch right before our explicit update() call, re-check status.
            if (e.reason == UpdateFailureReason.noUpdate) {
              final recheck = await updater.checkForUpdate();
              if (recheck == UpdateStatus.restartRequired) {
                await _readNextPatchSafely();
                _isUpdateReady = true;
                _restartBannerDismissed = false;
                return AppUpdateCheckResult.restartRequired;
              }
              return AppUpdateCheckResult.upToDate;
            }
            debugPrint('Shorebird update failed: $e');
            return AppUpdateCheckResult.failed;
          }
      }
    } catch (e) {
      debugPrint('Shorebird checkForUpdate failed: $e');
      return AppUpdateCheckResult.failed;
    } finally {
      _isCheckingForUpdates = false;
      _isDownloadingUpdate = false;
      notifyListeners();
    }
  }

  /// Dismisses the "restart required" banner for the current session.
  void dismissRestartBanner() {
    if (!_restartBannerDismissed) {
      _restartBannerDismissed = true;
      notifyListeners();
    }
  }

  /// Dismisses the "app updated successfully" banner.
  void dismissUpdateSuccessBanner() {
    if (!_updateSuccessDismissed) {
      _updateSuccessDismissed = true;
      notifyListeners();
    }
  }
}
