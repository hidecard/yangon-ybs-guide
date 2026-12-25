import 'package:flutter_test/flutter_test.dart';
import 'package:ybs_guide/data/frequent_places.dart';
import 'package:ybs_guide/data/holidays.dart';
import 'package:ybs_guide/data/trip_share.dart';

void main() {
  group('holidays (52)', () {
    test('Thingyan range contains mid-festival day', () {
      final h = holidayOn(DateTime(2026, 4, 14));
      expect(h?.nameEn, 'Thingyan');
      expect(h?.approximate, isTrue);
    });

    test('ordinary day has no holiday', () {
      expect(holidayOn(DateTime(2026, 6, 15)), isNull);
      expect(upcomingHoliday(DateTime(2026, 6, 15)), isNull);
    });

    test('upcoming within window, not before', () {
      expect(upcomingHoliday(DateTime(2026, 4, 10))?.nameEn, 'Thingyan');
      expect(upcomingHoliday(DateTime(2026, 4, 9)), isNull);
      expect(
        upcomingHoliday(DateTime(2026, 4, 9), withinDays: 7)?.nameEn,
        'Thingyan',
      );
    });

    test('banner wording is non-specific', () {
      final h = holidayOn(DateTime(2026, 4, 14))!;
      final text = holidayBannerMm(h, DateTime(2026, 4, 14));
      expect(text, contains('အချိန်ဇယား ကွာနိုင်ပါတယ်'));
      expect(text, contains('သင်္ကြန်'));
    });
  });

  group('frequent places (53)', () {
    HistoryRecord rec(String from, String to, int ts, {String type = 'search'}) =>
        (type: type, label: from, subtitle: to, timestamp: ts);

    test('ranks by count then recency, min count 2', () {
      final history = [
        rec('A', 'B', 100),
        rec('A', 'B', 300),
        rec('A', 'B', 200),
        rec('C', 'D', 900),
        rec('C', 'D', 800),
        rec('E', 'F', 999), // once: not frequent
        rec('X', 'Y', 999, type: 'stop'), // not a search
        rec('G', 'G', 999), // self pair
        rec('G', 'G', 998),
      ];
      final pairs = rankFrequentPairs(history);
      expect(pairs.length, 2);
      expect(pairs.first.from, 'A');
      expect(pairs.first.count, 3);
      expect(pairs.first.promptMm, 'A ကနေ B ကို');
      expect(pairs.first.labelMm, contains('အမြဲသွားနေကျ'));
      expect(pairs[1].from, 'C');
    });

    test('destinations ranking', () {
      final history = [
        rec('A', 'B', 1),
        rec('C', 'B', 2),
        rec('A', 'D', 3),
      ];
      expect(rankFrequentDestinations(history), ['B']);
    });

    test('empty history is empty', () {
      expect(rankFrequentPairs(const []), isEmpty);
      expect(rankFrequentDestinations(const []), isEmpty);
    });
  });

  group('trip share (45)', () {
    test('builds Burmese text with all fields', () {
      final text = buildTripShareText(
        nextStop: 'ဆူးလေ',
        destination: 'မြေနီကုန်း',
        remaining: 5,
        routeLabel: 'YBS 36',
        distanceMeters: 420,
      );
      expect(text, contains('နောက်မှတ်တိုင်: ဆူးလေ'));
      expect(text, contains('ဆင်းမည့်မှတ်တိုင်: မြေနီကုန်း'));
      expect(text, contains('ကျန်မှတ်တိုင်: 5 ခု'));
      expect(text, contains('YBS 36'));
      expect(text, contains('play.google.com'));
    });

    test('omits unknown fields', () {
      final text = buildTripShareText(
        nextStop: '',
        destination: '',
        remaining: 0,
      );
      expect(text, isNot(contains('လိုင်း:')));
      expect(text, contains('ကျန်မှတ်တိုင်: 0 ခု'));
    });
  });
}
