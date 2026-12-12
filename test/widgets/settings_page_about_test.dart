import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:team_sync/core/config/app_version.dart';
import 'package:team_sync/core/services/app_update_service.dart';
import 'package:team_sync/core/services/locale_notifier.dart';
import 'package:team_sync/features/settings/widgets/settings_page.dart';
import 'package:team_sync/features/sports/services/soccer_strategy.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/l10n/app_localizations.dart';
import 'package:team_sync/main_common.dart';

import '../helpers/firebase_mocks.dart';
import '../services/app_update_service_test.dart';

void main() {
  setUpAll(() async {
    await FirebaseMocks.setupFirebaseMocks(authenticatedUser: false);
    SportStrategy.initialize(SoccerStrategy());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppUpdateService.resetInstanceForTesting();
  });

  tearDown(() {
    AppUpdateService.resetInstanceForTesting();
  });

  test('AppVersion stays in sync with pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*([^\s]+)', multiLine: true)
        .firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml must declare version:');
    expect(AppVersion.fullVersion, equals(match!.group(1)));
  });

  testWidgets('SettingsPage shows About entry with version and build number',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeNotifier()),
          ChangeNotifierProvider(create: (_) => LocaleNotifier()),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsPage(team: null),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final aboutFinder = find.byKey(const ValueKey('settings_about'));
    await tester.scrollUntilVisible(
      aboutFinder,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(aboutFinder, findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    final expectedVersionText =
        'Version ${AppVersion.version} (Build ${AppVersion.buildNumber})';
    expect(find.text(expectedVersionText), findsOneWidget);

    await tester.tap(aboutFinder);
    await tester.pumpAndSettle();

    expect(find.byType(AboutDialog), findsOneWidget);
    expect(find.text('TeamSync - Soccer'), findsOneWidget);
    expect(find.text(expectedVersionText), findsNWidgets(2));
  });

  testWidgets(
      'SettingsPage displays installed OS version and active patch number rather than newer pubspec version',
      (WidgetTester tester) async {
    final fakeUpdater = FakeShorebirdUpdater(
      currentPatch: const Patch(number: 2),
      statusToReturn: UpdateStatus.outdated,
    );
    final updateService = AppUpdateService(
      updater: fakeUpdater,
      packageInfoLoader: () async => (version: '1.14.14', buildNumber: '160'),
      isWebOverride: false,
    );
    await updateService.initialize(triggerBackgroundCheck: false);
    AppUpdateService.setInstanceForTesting(updateService);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeNotifier()),
          ChangeNotifierProvider(create: (_) => LocaleNotifier()),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsPage(team: null),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final checkUpdatesFinder =
        find.byKey(const ValueKey('settings_check_for_updates'));
    await tester.scrollUntilVisible(
      checkUpdatesFinder,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(checkUpdatesFinder, findsOneWidget);
    expect(find.text('Check for Updates'), findsOneWidget);

    const expectedWithPatch = 'Version 1.14.14 (Build 160) • Patch 2';
    expect(find.text(expectedWithPatch), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings_about')));
    await tester.pumpAndSettle();
    expect(find.byType(AboutDialog), findsOneWidget);
    expect(find.text(expectedWithPatch), findsNWidgets(2));

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(checkUpdatesFinder);
    await tester.pumpAndSettle();

    expect(fakeUpdater.updateCalls, equals(1));
    expect(updateService.showRestartBanner, isTrue);
    expect(
      find.text('An update is ready! Close and reopen the app to apply it.'),
      findsOneWidget,
    );
  });
}
