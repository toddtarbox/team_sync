import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:team_sync/core/services/app_update_service.dart';

class FakeShorebirdUpdater implements ShorebirdUpdater {
  @override
  bool isAvailable;

  Patch? currentPatch;
  Patch? nextPatch;
  UpdateStatus statusToReturn;
  UpdateStatus? statusAfterNoUpdateException;
  Object? updateError;
  Object? checkError;

  int checkForUpdateCalls = 0;
  int updateCalls = 0;

  FakeShorebirdUpdater({
    this.isAvailable = true,
    this.currentPatch,
    this.nextPatch,
    this.statusToReturn = UpdateStatus.upToDate,
    this.statusAfterNoUpdateException,
    this.updateError,
    this.checkError,
  });

  @override
  Future<Patch?> readCurrentPatch() async => currentPatch;

  @override
  Future<Patch?> readNextPatch() async => nextPatch;

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async {
    checkForUpdateCalls++;
    if (checkError != null) throw checkError!;
    return statusToReturn;
  }

  @override
  Future<void> update({UpdateTrack? track}) async {
    updateCalls++;
    if (updateError != null) {
      if (statusAfterNoUpdateException != null) {
        statusToReturn = statusAfterNoUpdateException!;
      }
      throw updateError!;
    }
    nextPatch = Patch(number: (currentPatch?.number ?? 0) + 1);
    statusToReturn = UpdateStatus.restartRequired;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppUpdateService version & patch detection', () {
    test('first launch records version silently without showing success banner',
        () async {
      final updater = FakeShorebirdUpdater(currentPatch: null);
      final service = AppUpdateService(
        updater: updater,
        appVersion: '1.14.14',
        appFullVersion: '1.14.14+160',
        isWebOverride: false,
      );

      await service.initialize(triggerBackgroundCheck: false);

      expect(service.didJustUpdate, isFalse);
      expect(service.showUpdateSuccessBanner, isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('last_seen_app_version_fingerprint'),
        equals('1.14.14+160'),
      );
    });

    test('detects app store update and shows success banner once', () async {
      SharedPreferences.setMockInitialValues({
        'last_seen_app_version_fingerprint': '1.14.13+159',
      });

      final service = AppUpdateService(
        updater: FakeShorebirdUpdater(currentPatch: null),
        appVersion: '1.14.14',
        appFullVersion: '1.14.14+160',
        isWebOverride: false,
      );

      await service.initialize(triggerBackgroundCheck: false);

      expect(service.didJustUpdate, isTrue);
      expect(service.showUpdateSuccessBanner, isTrue);

      service.dismissUpdateSuccessBanner();
      expect(service.showUpdateSuccessBanner, isFalse);

      // Next launch with same version should not show the banner again.
      final secondLaunch = AppUpdateService(
        updater: FakeShorebirdUpdater(currentPatch: null),
        appVersion: '1.14.14',
        appFullVersion: '1.14.14+160',
        isWebOverride: false,
      );
      await secondLaunch.initialize(triggerBackgroundCheck: false);
      expect(secondLaunch.didJustUpdate, isFalse);
      expect(secondLaunch.showUpdateSuccessBanner, isFalse);
    });

    test('detects Shorebird patch update on same store version', () async {
      SharedPreferences.setMockInitialValues({
        'last_seen_app_version_fingerprint': '1.14.14+160',
      });

      final service = AppUpdateService(
        updater: FakeShorebirdUpdater(currentPatch: const Patch(number: 1)),
        appVersion: '1.14.14',
        appFullVersion: '1.14.14+160',
        isWebOverride: false,
      );

      await service.initialize(triggerBackgroundCheck: false);

      expect(service.currentPatchNumber, equals(1));
      expect(service.didJustUpdate, isTrue);
      expect(service.showUpdateSuccessBanner, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('last_seen_app_version_fingerprint'),
        equals('1.14.14+160+patch.1'),
      );
    });

    test('detects store update even when updater is unavailable (web)',
        () async {
      SharedPreferences.setMockInitialValues({
        'last_seen_app_version_fingerprint': '1.14.13+159',
      });

      final service = AppUpdateService(
        updater: FakeShorebirdUpdater(isAvailable: false),
        appVersion: '1.14.14',
        appFullVersion: '1.14.14+160',
        isWebOverride: true,
      );

      await service.initialize(triggerBackgroundCheck: false);

      expect(service.isUpdaterAvailable, isFalse);
      expect(service.didJustUpdate, isTrue);
      expect(service.showUpdateSuccessBanner, isTrue);
    });

    test(
        'prefers installed OS PackageInfo version over newer AppVersion constants',
        () async {
      SharedPreferences.setMockInitialValues({
        'last_seen_app_version_fingerprint': '1.14.14+160',
      });

      final service = AppUpdateService(
        updater: FakeShorebirdUpdater(currentPatch: const Patch(number: 2)),
        packageInfoLoader: () async =>
            (version: '1.14.14', buildNumber: '160'),
        isWebOverride: false,
      );

      await service.initialize(triggerBackgroundCheck: false);

      expect(service.installedVersion, equals('1.14.14'));
      expect(service.installedBuildNumber, equals('160'));
      expect(service.installedFullVersion, equals('1.14.14+160'));
      expect(service.currentPatchNumber, equals(2));
      expect(service.didJustUpdate, isTrue);
      expect(service.showUpdateSuccessBanner, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('last_seen_app_version_fingerprint'),
        equals('1.14.14+160+patch.2'),
      );
    });

    test('falls back to AppVersion when PackageInfo throws MissingPluginException',
        () async {
      final service = AppUpdateService(
        updater: FakeShorebirdUpdater(currentPatch: const Patch(number: 1)),
        packageInfoLoader: () async =>
            throw Exception('MissingPluginException'),
        appVersion: '1.14.14',
        appBuildNumber: '160',
        isWebOverride: false,
      );

      await service.initialize(triggerBackgroundCheck: false);

      expect(service.installedVersion, equals('1.14.14'));
      expect(service.installedBuildNumber, equals('160'));
      expect(service.currentPatchNumber, equals(1));
    });
  });

  group('AppUpdateService Shorebird check & download', () {
    test('downloads patch when outdated and shows restart banner', () async {
      final updater = FakeShorebirdUpdater(
        currentPatch: const Patch(number: 1),
        statusToReturn: UpdateStatus.outdated,
      );
      final service = AppUpdateService(
        updater: updater,
        isWebOverride: false,
      );

      final result = await service.checkForUpdateAndDownload(isManual: true);

      expect(result, equals(AppUpdateCheckResult.updateDownloaded));
      expect(updater.updateCalls, equals(1));
      expect(service.isUpdateReady, isTrue);
      expect(service.showRestartBanner, isTrue);
      expect(service.nextPatchNumber, equals(2));
    });

    test('shows restart banner when patch is already pending restart',
        () async {
      final updater = FakeShorebirdUpdater(
        currentPatch: const Patch(number: 1),
        nextPatch: const Patch(number: 2),
        statusToReturn: UpdateStatus.restartRequired,
      );
      final service = AppUpdateService(
        updater: updater,
        isWebOverride: false,
      );

      final result = await service.checkForUpdateAndDownload(isManual: false);

      expect(result, equals(AppUpdateCheckResult.restartRequired));
      expect(updater.updateCalls, equals(0));
      expect(service.showRestartBanner, isTrue);

      service.dismissRestartBanner();
      expect(service.showRestartBanner, isFalse);

      // Manual check re-surfaces the restart banner if still pending restart.
      final manualResult =
          await service.checkForUpdateAndDownload(isManual: true);
      expect(manualResult, equals(AppUpdateCheckResult.restartRequired));
      expect(service.showRestartBanner, isTrue);
    });

    test('handles auto_update race where update() throws noUpdate', () async {
      final updater = FakeShorebirdUpdater(
        currentPatch: null,
        nextPatch: const Patch(number: 1),
        statusToReturn: UpdateStatus.outdated,
        updateError: const UpdateException(
          message: 'No update available',
          reason: UpdateFailureReason.noUpdate,
        ),
        statusAfterNoUpdateException: UpdateStatus.restartRequired,
      );
      final service = AppUpdateService(
        updater: updater,
        isWebOverride: false,
      );

      final result = await service.checkForUpdateAndDownload(isManual: true);

      expect(result, equals(AppUpdateCheckResult.restartRequired));
      expect(service.isUpdateReady, isTrue);
      expect(service.showRestartBanner, isTrue);
    });

    test('throttles automatic checks but allows manual checks', () async {
      var now = DateTime(2026, 12, 12, 12, 0);
      final updater = FakeShorebirdUpdater(statusToReturn: UpdateStatus.upToDate);
      final service = AppUpdateService(
        updater: updater,
        clock: () => now,
        autoCheckCooldown: const Duration(minutes: 5),
        isWebOverride: false,
      );

      await service.checkForUpdateAndDownload(isManual: false);
      expect(updater.checkForUpdateCalls, equals(1));

      // Within cooldown: auto check is skipped.
      now = now.add(const Duration(minutes: 2));
      await service.checkForUpdateAndDownload(isManual: false);
      expect(updater.checkForUpdateCalls, equals(1));

      // Manual check bypasses cooldown.
      await service.checkForUpdateAndDownload(isManual: true);
      expect(updater.checkForUpdateCalls, equals(2));

      // After cooldown expires: auto check runs again.
      now = now.add(const Duration(minutes: 6));
      await service.checkForUpdateAndDownload(isManual: false);
      expect(updater.checkForUpdateCalls, equals(3));
    });

    test('returns unavailable when Shorebird updater is unavailable', () async {
      final service = AppUpdateService(
        updater: FakeShorebirdUpdater(isAvailable: false),
        isWebOverride: false,
      );

      final result = await service.checkForUpdateAndDownload(isManual: true);
      expect(result, equals(AppUpdateCheckResult.unavailable));
    });

    test('returns failed on unexpected updater error', () async {
      final service = AppUpdateService(
        updater: FakeShorebirdUpdater(checkError: Exception('network down')),
        isWebOverride: false,
      );

      final result = await service.checkForUpdateAndDownload(isManual: true);
      expect(result, equals(AppUpdateCheckResult.failed));
      expect(service.isBusy, isFalse);
    });
  });
}
