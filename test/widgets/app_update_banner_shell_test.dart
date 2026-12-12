import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:team_sync/core/services/app_update_service.dart';
import 'package:team_sync/core/widgets/app_update_banner_shell.dart';
import 'package:team_sync/l10n/app_localizations.dart';

import '../services/app_update_service_test.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestApp(AppUpdateService service) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AppUpdateBannerShell(
        updateService: service,
        autoInitialize: false,
        child: const Scaffold(
          body: Center(child: Text('Home Content')),
        ),
      ),
    );
  }

  testWidgets('shows no banner when up to date and not newly updated',
      (WidgetTester tester) async {
    final service = AppUpdateService(
      updater: FakeShorebirdUpdater(statusToReturn: UpdateStatus.upToDate),
      appVersion: '1.14.15',
      appBuildNumber: '161',
      isWebOverride: false,
    );
    await service.initialize(triggerBackgroundCheck: false);

    await tester.pumpWidget(buildTestApp(service));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app_update_restart_banner')),
        findsNothing);
    expect(find.byKey(const ValueKey('app_update_success_banner')),
        findsNothing);
    expect(find.text('Home Content'), findsOneWidget);
  });

  testWidgets('shows dismissible restart banner when update is ready',
      (WidgetTester tester) async {
    final service = AppUpdateService(
      updater: FakeShorebirdUpdater(statusToReturn: UpdateStatus.outdated),
      appVersion: '1.14.15',
      appBuildNumber: '161',
      isWebOverride: false,
    );
    await service.initialize(triggerBackgroundCheck: false);
    await service.checkForUpdateAndDownload(isManual: true);

    await tester.pumpWidget(buildTestApp(service));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app_update_restart_banner')),
        findsOneWidget);
    expect(
      find.text('An update is ready! Close and reopen the app to apply it.'),
      findsOneWidget,
    );

    await tester
        .tap(find.byKey(const ValueKey('app_update_restart_banner_dismiss')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app_update_restart_banner')),
        findsNothing);
  });

  testWidgets(
      'shows dismissible success banner with patch number after update',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_fingerprint': '1.14.14+160',
    });

    final service = AppUpdateService(
      updater: FakeShorebirdUpdater(currentPatch: const Patch(number: 3)),
      appVersion: '1.14.14',
      appFullVersion: '1.14.14+160',
      isWebOverride: false,
    );
    await service.initialize(triggerBackgroundCheck: false);

    await tester.pumpWidget(buildTestApp(service));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app_update_success_banner')),
        findsOneWidget);
    expect(find.text('App updated to v1.14.14! (Patch 3)'), findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey('app_update_success_banner_dismiss')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app_update_success_banner')),
        findsNothing);
  });

  testWidgets(
      'prioritizes restart banner over success banner and reveals success on dismiss',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_fingerprint': '1.14.13+159',
    });

    final service = AppUpdateService(
      updater: FakeShorebirdUpdater(
        currentPatch: null,
        statusToReturn: UpdateStatus.restartRequired,
      ),
      appVersion: '1.14.14',
      appFullVersion: '1.14.14+160',
      isWebOverride: false,
    );
    await service.initialize(triggerBackgroundCheck: false);
    await service.checkForUpdateAndDownload(isManual: true);

    await tester.pumpWidget(buildTestApp(service));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app_update_restart_banner')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('app_update_success_banner')),
        findsNothing);

    await tester
        .tap(find.byKey(const ValueKey('app_update_restart_banner_dismiss')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app_update_restart_banner')),
        findsNothing);
    expect(find.byKey(const ValueKey('app_update_success_banner')),
        findsOneWidget);
    expect(find.text('App updated to v1.14.14!'), findsOneWidget);
  });
}
