import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:team_sync/features/data_import/services/bound_schedule_importer_service.dart';

void main() {
  test('BoundScheduleImporterService parses HTML schedule correctly', () async {
    const htmlContent = '''
<html>
<body>
  <table>
    <tr>
      <td>Thu 11/06/25</td>
      <td>Lo-Ma Boys Basketball Scrimmage</td>
      <td><a href="/ia/ihsaa/boysbasketball/2025-26/comps/h2025110606234134672cfc68b51ab44">9:00 AM</a></td>
      <td>Location</td>
      <td>Scrimmage</td>
    </tr>
    <tr>
      <td>Mon 11/17/25</td>
      <td><a href="/school">Exira-EHK</a></td>
      <td><a href="/ia/ihsaa/boysbasketball/2025-26/comps/h20251117051509798457e00d5097449">7:30 PM</a></td>
      <td>Home Gym</td>
    </tr>
    <tr>
      <td>Thu 07/10/25</td>
      <td>vs <a href="/school">Clarinda</a></td>
      <td><a href="/ia/ihsaa/boysbasketball/2025-26/comps/h20250710081657228e8e740bc38a14b">W 57-46</a></td>
      <td>Home Gym</td>
    </tr>
    <tr>
      <td>Mon 08/04/25</td>
      <td><a href="/school">Creston</a></td>
      <td><a href="/ia/ihsaa/boysbasketball/2025-26/comps/h202508041048080163f703f52a75542">W 76-45</a></td>
      <td>Home Gym</td>
    </tr>
    <tr>
      <td>Tue 04/08/25</td>
      <td>@ <a href="/school">Lewis Central</a></td>
      <td><a href="/ia/ihsaa/boysbasketball/2025-26/comps/h2025040803044294089aa4d0dcce444">L 51-63</a></td>
      <td>Away Gym</td>
    </tr>
  </table>
</body>
</html>
    ''';

    final mockClient = MockClient((request) async {
      return http.Response(htmlContent, 200);
    });

    final service = BoundScheduleImporterService(client: mockClient);
    final rows = await service.parseSchedule(
      url: 'https://bound.fake/schedule',
      seasonId: 1,
      homeTeamId: 100,
    );

    // Scrimmage row is skipped; 4 unique opponent Team rows + 4 Game rows = 8
    final teamRows = rows.where((r) => r.entityType == 'Team').toList();
    final gameRows = rows.where((r) => r.entityType == 'Game').toList();

    expect(teamRows.length, equals(4));
    expect(gameRows.length, equals(4));

    // Game 0: Exira-EHK (upcoming game)
    expect(gameRows[0].data['opponentName'], equals('Exira-EHK'));
    expect(gameRows[0].data['date'], contains('2025-11-17'));
    expect(gameRows[0].data['gameStatus'], equals('0')); // Not Started
    expect(
      gameRows[0].data['gameLinks'],
      equals(
        'https://www.gobound.com/ia/ihsaa/boysbasketball/2025-26/comps/h20251117051509798457e00d5097449',
      ),
    );

    // Game 1: Clarinda (vs prefix, home win)
    expect(gameRows[1].data['opponentName'], equals('Clarinda'));
    expect(gameRows[1].data['isHome'], isTrue);
    expect(gameRows[1].data['gameStatus'], equals('9')); // Final
    expect(gameRows[1].data['homeTeamScore'], equals(57));
    expect(gameRows[1].data['awayTeamScore'], equals(46));

    // Game 2: Creston (home win)
    expect(gameRows[2].data['opponentName'], equals('Creston'));
    expect(gameRows[2].data['homeTeamScore'], equals(76));
    expect(gameRows[2].data['awayTeamScore'], equals(45));

    // Game 3: Lewis Central (@ prefix, away loss: home=63 opponent, away=51 us)
    expect(gameRows[3].data['opponentName'], equals('Lewis Central'));
    expect(gameRows[3].data['isHome'], isFalse);
    expect(gameRows[3].data['homeTeamScore'], equals(63)); // Opponent (home)
    expect(gameRows[3].data['awayTeamScore'], equals(51)); // Us (away)
  });
}
