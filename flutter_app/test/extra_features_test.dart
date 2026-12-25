import 'package:flutter_test/flutter_test.dart';
import 'package:ybs_guide/data/daily_tips.dart';
import 'package:ybs_guide/data/emergency_numbers.dart';
import 'package:ybs_guide/data/nearby_places.dart';

void main() {
  group('nearby places (30)', () {
    test('categories cover market/hospital/school/bank', () {
      final queries = kNearbyPlaceCategories.map((c) => c.query).join(' ');
      expect(queries, contains('market'));
      expect(queries, contains('hospital'));
      expect(queries, contains('school'));
      expect(queries, contains('bank'));
    });

    test('search URI is centered on the stop, no invented places', () {
      final uri = nearbyPlacesSearchUri(
        kNearbyPlaceCategories.first,
        16.7744,
        96.1588,
      );
      expect(uri.host, 'www.google.com');
      expect(uri.queryParameters['api'], '1');
      expect(uri.queryParameters['query'], contains('16.7744,96.1588'));
    });
  });

  group('emergency numbers (36)', () {
    test('police/fire/ambulance numbers and tel URIs', () {
      expect(kEmergencyNumbers.map((e) => e.number), ['199', '191', '192']);
      for (final e in kEmergencyNumbers) {
        expect(e.dialUri.scheme, 'tel');
        expect(e.dialUri.path, e.number);
      }
    });
  });

  group('daily tips (37)', () {
    test('30 tips, rotation never repeats on consecutive days', () {
      expect(kDailyTipsMm.length, 30);
      var previous = dailyTipForDate(DateTime(2026, 12, 25));
      for (var i = 1; i <= 30; i++) {
        final tip = dailyTipForDate(DateTime(2026, 12, 25 + i));
        expect(tip, isNot(previous));
        previous = tip;
      }
      // Full cycle returns to the same tip.
      expect(
        dailyTipForDate(DateTime(2026, 12, 25 + 30)),
        dailyTipForDate(DateTime(2026, 12, 25)),
      );
    });

    test('next times start today before 8am, tomorrow after', () {
      final before = nextDailyTipTimes(DateTime(2026, 12, 25, 7, 30));
      expect(before.first, DateTime(2026, 12, 25, 8));
      expect(before.length, 30);
      final after = nextDailyTipTimes(DateTime(2026, 12, 25, 9));
      expect(after.first, DateTime(2026, 12, 26, 8));
      for (var i = 1; i < after.length; i++) {
        expect(after[i].difference(after[i - 1]).inDays, 1);
      }
    });
  });
}
