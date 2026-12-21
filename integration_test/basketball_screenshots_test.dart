import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:team_sync/main_basketball.dart' as app;

/// Live simulator / device screenshot automation for TeamSync Basketball.
///
/// Run on a booted simulator/emulator via:
///   flutter drive \
///     --flavor basketball \
///     --target=integration_test/basketball_screenshots_test.dart \
///     --driver=test_driver/integration_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester, [int seconds = 2]) async {
    await Future<void>.delayed(Duration(seconds: seconds));
    await tester.pumpAndSettle();
  }

  Future<void> capture(
    WidgetTester tester,
    String name,
  ) async {
    await tester.pumpAndSettle();
    try {
      await binding.convertFlutterSurfaceToImage();
    } catch (_) {
      // convertFlutterSurfaceToImage is only required on Android/iOS surfaces once
    }
    await tester.pumpAndSettle();
    await binding.takeScreenshot(name);
  }

  testWidgets('Capture Basketball App Store & Play Store Screenshots',
      (WidgetTester tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isFirstLaunch', false);
    await prefs.setBool('hasSeenNoDatabasePrompt', true);
    await prefs.setBool('team_recent_games_expanded', true);
    await prefs.setBool('team_analytics_expanded', true);
    await prefs.setBool('team_accomplishments_expanded', true);

    app.main();
    await settle(tester, 4);

    // 1. Team Home Page
    await capture(tester, '01_team_home');

    // 2. Navigate to Record Holders if menu exists
    final menuIcon = find.byIcon(Icons.more_vert);
    if (menuIcon.evaluate().isNotEmpty) {
      await tester.tap(menuIcon.first);
      await settle(tester, 1);

      final recordsItem = find.byIcon(Icons.leaderboard);
      if (recordsItem.evaluate().isNotEmpty) {
        await tester.tap(recordsItem.first);
        await settle(tester, 2);
        await capture(tester, '04_record_holders');

        final backButton = find.byTooltip('Back');
        if (backButton.evaluate().isNotEmpty) {
          await tester.tap(backButton.first);
          await settle(tester, 1);
        }
      }
    }

    // 3. Navigate into first Season if available
    final seasonCards = find.byType(Card);
    if (seasonCards.evaluate().isNotEmpty) {
      await tester.tap(seasonCards.first);
      await settle(tester, 2);
      await capture(tester, '05_season_schedule');

      // 4. Season Stats
      final statsIcon = find.byIcon(Icons.analytics);
      if (statsIcon.evaluate().isNotEmpty) {
        await tester.tap(statsIcon.first);
        await settle(tester, 2);
        await capture(tester, '03_season_stats');

        final backButton = find.byTooltip('Back');
        if (backButton.evaluate().isNotEmpty) {
          await tester.tap(backButton.first);
          await settle(tester, 1);
        }
      }
    }
  });
}
