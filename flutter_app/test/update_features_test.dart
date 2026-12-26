import 'package:flutter_test/flutter_test.dart';

import 'package:ybs_guide/data/nearest_stops.dart';
import 'package:ybs_guide/models.dart';
import 'package:ybs_guide/services/data_update_service.dart';
import 'package:ybs_guide/services/voice_service.dart';

BusStop _stop(int id, String name, double lat, double lng) => BusStop(
  id: id,
  lat: lat,
  lng: lng,
  nameEn: name,
  nameMm: name,
  roadEn: '',
  roadMm: '',
  townshipEn: '',
  townshipMm: '',
);

void main() {
  group('voice test result mapping', () {
    test('played on device is ok with Burmese success message', () {
      const result = VoiceTestResult(VoiceOutcome.played, 'device', true);
      expect(result.ok, isTrue);
      expect(result.messageMm, contains('အသံ ထွက်ပါတယ်'));
    });

    test('played online is ok', () {
      const result = VoiceTestResult(VoiceOutcome.played, 'online', false);
      expect(result.ok, isTrue);
      expect(result.messageMm, contains('online'));
    });

    test('no voice is not ok and explains the fix', () {
      const result = VoiceTestResult(
        VoiceOutcome.noVoiceAvailable,
        'online',
        false,
      );
      expect(result.ok, isFalse);
      expect(result.messageMm, contains('အသံ မထွက်ပါ'));
      expect(result.messageMm, contains('Offline'));
    });

    test('unverified and failed are not ok', () {
      expect(
        const VoiceTestResult(VoiceOutcome.unverified, 'device', true).ok,
        isFalse,
      );
      expect(
        const VoiceTestResult(VoiceOutcome.playbackFailed, 'online', false).ok,
        isFalse,
      );
    });

    test('announcement phrases match background-service phrasing', () {
      // Exactly the three phrases background_alert_service speaks:
      // arrival, trip next-stop, two-stops-away pre-alert. The pack
      // must cache what is actually announced, nothing else.
      expect(VoiceService.announcementPhrasesForStop('လှည်းတန်း'), [
        'လှည်းတန်း မှတ်တိုင်အနီးရောက်ပါပြီ',
        'နောက် မှတ်တိုင် လှည်းတန်း ပါ',
        'လှည်းတန်း မှတ်တိုင် ၂ မှတ်တိုင်အလိုမှာ ရောက်နေပါပြီ၊ ပြင်ဆင်ထားပါ',
      ]);
    });
  });

  group('data manifest version compare', () {
    test('newer remote version is an update', () {
      expect(isNewerDataVersion(2, 1), isTrue);
      expect(isNewerDataVersion(1, 1), isFalse);
      expect(isNewerDataVersion(1, 2), isFalse);
    });

    test('manifest parses valid JSON', () {
      final manifest = DataManifest.fromJson({
        'dataVersion': 3,
        'routesUrl': 'https://example.com/routes.bin',
        'sha256': 'abc',
        'notesMm': 'အသစ်',
      });
      expect(manifest, isNotNull);
      expect(manifest!.dataVersion, 3);
      expect(manifest.sha256, 'abc');
    });

    test('manifest rejects missing/invalid fields', () {
      expect(DataManifest.fromJson(null), isNull);
      expect(DataManifest.fromJson({'dataVersion': 2}), isNull);
      expect(
        DataManifest.fromJson({
          'dataVersion': 'x',
          'routesUrl': 'https://example.com/r.bin',
        }),
        isNull,
      );
      expect(
        DataManifest.fromJson({
          'dataVersion': 2,
          'routesUrl': 'http://example.com/r.bin',
        }),
        isNull,
      );
    });

    test('check messages are Burmese', () {
      expect(
        const DataUpdateCheck(DataUpdateStatus.upToDate, 1).messageMm,
        contains('နောက်ဆုံးဗားရှင်း'),
      );
      expect(
        const DataUpdateCheck(DataUpdateStatus.noManifest, 1).messageMm,
        contains('မထုတ်ရသေးပါ'),
      );
    });
  });

  group('nearest stops ordering', () {
    // Around Hledan, Yangon.
    const lat = 16.8245;
    const lng = 96.1298;
    final stops = [
      _stop(1, 'ဝေးသောမှတ်တိုင်', 16.90, 96.20),
      _stop(2, 'အနီးဆုံးမှတ်တိုင်', 16.8250, 96.1300),
      _stop(3, 'အလယ်မှတ်တိုင်', 16.8300, 96.1350),
      _stop(4, 'နေရာမရှိမှတ်တိုင်', 0, 0),
      // Duplicate of the nearest stop from another route.
      _stop(5, 'အနီးဆုံးမှတ်တိုင်', 16.8250, 96.1300),
    ];

    test('orders nearest first, skips no-coords, dedupes', () {
      final result = nearestStops(stops, lat, lng);
      expect(result.map((e) => e.stop.nameMm).toList(), [
        'အနီးဆုံးမှတ်တိုင်',
        'အလယ်မှတ်တိုင်',
        'ဝေးသောမှတ်တိုင်',
      ]);
      expect(result.first.distanceKm, lessThan(result.last.distanceKm));
    });

    test('respects limit', () {
      expect(nearestStops(stops, lat, lng, limit: 2).length, 2);
      expect(nearestStops(stops, lat, lng, limit: 0), isEmpty);
    });

    test('walking minutes and label', () {
      final near = nearestStops(stops, lat, lng).first;
      expect(near.walkMinutes, greaterThanOrEqualTo(1));
      expect(near.distanceLabel, endsWith('m'));
      final far = nearestStops(stops, lat, lng).last;
      expect(far.distanceLabel, endsWith('km'));
    });
  });
}
