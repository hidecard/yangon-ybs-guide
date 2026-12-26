import 'package:flutter_test/flutter_test.dart';
import 'package:ybs_guide/data/announcement_gate.dart';

void main() {
  group('decideTripAnnouncement', () {
    TripAnnouncement decide({
      int index = 2,
      int stopCount = 8,
      double d = 1.0,
    }) => decideTripAnnouncement(
      index: index,
      stopCount: stopCount,
      distanceKm: d,
      thresholdKm: 0.2,
      preKm: 0.6,
    );

    test('intermediate stop: silent until arrived, no near warning', () {
      expect(decide(d: 0.5), TripAnnouncement.none);
      expect(decide(d: 0.21), TripAnnouncement.none);
      expect(decide(d: 0.2), TripAnnouncement.arrived);
      expect(decide(d: 0.05), TripAnnouncement.arrived);
    });

    test('destination: near warning once in pre radius, then arrived', () {
      expect(decide(index: 7, d: 0.61), TripAnnouncement.none);
      expect(decide(index: 7, d: 0.6), TripAnnouncement.destinationNear);
      expect(decide(index: 7, d: 0.3), TripAnnouncement.destinationNear);
      expect(decide(index: 7, d: 0.2), TripAnnouncement.arrivedDestination);
    });

    test('boarding stop arrival announces arrived+next, not destination', () {
      expect(decide(index: 0, d: 0.1), TripAnnouncement.arrived);
      expect(decide(index: 0, stopCount: 1, d: 0.1), TripAnnouncement.arrived);
    });

    test('invalid index/count is silent', () {
      expect(decide(index: -1, d: 0), TripAnnouncement.none);
      expect(decide(index: 8, d: 0), TripAnnouncement.none);
      expect(decide(stopCount: 0, d: 0), TripAnnouncement.none);
    });
  });

  group('AnnouncementDedupe', () {
    test('same announcement claimed exactly once', () {
      final d = AnnouncementDedupe();
      final key = arrivedAnnouncementKey('trip1', 3);
      expect(d.claim(key), isTrue);
      expect(d.claim(key), isFalse);
      expect(d.claim(key), isFalse);
      // Different stop / type still announce.
      expect(d.claim(arrivedAnnouncementKey('trip1', 4)), isTrue);
      expect(d.claim(destinationNearAnnouncementKey('trip1')), isTrue);
      expect(d.claim(destinationNearAnnouncementKey('trip1')), isFalse);
    });

    test('persisted keys restore dedupe across isolates/restarts', () {
      final first = AnnouncementDedupe();
      first.claim(arrivedAnnouncementKey('t', 1));
      final restored = AnnouncementDedupe(first.claimedKeys);
      expect(restored.claim(arrivedAnnouncementKey('t', 1)), isFalse);
    });

    test('prune drops other trips only', () {
      final d = AnnouncementDedupe([
        arrivedAnnouncementKey('old', 1),
        arrivedAnnouncementKey('new', 1),
        standaloneAlertAnnouncementKey('a1'),
      ]);
      d.pruneExceptTrip('new');
      expect(d.isClaimed(arrivedAnnouncementKey('old', 1)), isFalse);
      expect(d.isClaimed(arrivedAnnouncementKey('new', 1)), isTrue);
      expect(d.isClaimed(standaloneAlertAnnouncementKey('a1')), isTrue);
    });
  });

  test('phrases are exactly arrived / next / destination-near', () {
    expect(arrivedPhrase('ကမ်းနားဈေး'), 'ကမ်းနားဈေး မှတ်တိုင် ရောက်ပါပြီ');
    expect(
      nextStopPhrase('ကြည့်မြင်တိုင်ဈေး'),
      'နောက် မှတ်တိုင် ကြည့်မြင်တိုင်ဈေး ပါ',
    );
    expect(
      destinationNearPhrase('ဆင်မင်းဈေး'),
      'သင်ဆင်းရမည့် မှတ်တိုင် ဆင်မင်းဈေး ရောက်ခါနီးပါပြီ',
    );
  });
}
