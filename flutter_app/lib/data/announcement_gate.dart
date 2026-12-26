/// Pure announcement policy (Smith, 2026-12-26): during a trip the
/// voice says ONLY three things, each at most once per stop —
///   1. arrived at stop X,
///   2. next stop is Y (spoken right after 1, same announcement),
///   3. your destination stop is near (once, before arriving).
/// No "prepare / get ready" pre-alerts, no near-every-stop warnings,
/// no trip-complete line, and never the same announcement twice.
///
/// Before this, four announcers ran at once for one trip (plan-page UI
/// near+arrived, background trip next-stop, background alert-queue
/// pre-alert + near, final arrival + complete), each isolate with its
/// own voice queue — so voices overlapped and repeated every stop.
library;

/// What the trip tracker should announce on this GPS tick.
enum TripAnnouncement { none, arrived, destinationNear, arrivedDestination }

/// Decision for one tick. [index] is the next unpassed stop,
/// [distanceKm] the distance to it, [thresholdKm] the user's arrival
/// distance, [preKm] the wider destination-near radius.
TripAnnouncement decideTripAnnouncement({
  required int index,
  required int stopCount,
  required double distanceKm,
  required double thresholdKm,
  required double preKm,
}) {
  if (stopCount <= 0 || index < 0 || index >= stopCount) {
    return TripAnnouncement.none;
  }
  final isDestination = index == stopCount - 1 && index > 0;
  if (distanceKm <= thresholdKm) {
    return isDestination
        ? TripAnnouncement.arrivedDestination
        : TripAnnouncement.arrived;
  }
  // The ONLY "near" warning: the user's own destination, once.
  if (isDestination && distanceKm <= preKm) {
    return TripAnnouncement.destinationNear;
  }
  return TripAnnouncement.none;
}

/// Dedupe keys, persisted across isolates (see LocalStore) so the UI
/// and background service can never speak the same announcement.
String arrivedAnnouncementKey(String tripId, int index) =>
    'trip:$tripId:arrived:$index';

String destinationNearAnnouncementKey(String tripId) => 'trip:$tripId:destNear';

String standaloneAlertAnnouncementKey(String alertId) => 'alert:$alertId';

/// In-memory dedupe with the same semantics as the persisted store;
/// used by tests and as the pure core of the claim logic.
class AnnouncementDedupe {
  AnnouncementDedupe([Iterable<String> alreadyClaimed = const []])
    : _claimed = {...alreadyClaimed};

  final Set<String> _claimed;

  /// Returns true exactly once per [key]; false for every repeat.
  bool claim(String key) => _claimed.add(key);

  bool isClaimed(String key) => _claimed.contains(key);

  List<String> get claimedKeys => _claimed.toList();

  /// Drops keys of other trips so the persisted list stays bounded.
  void pruneExceptTrip(String tripId) {
    _claimed.removeWhere(
      (k) => k.startsWith('trip:') && !k.startsWith('trip:$tripId:'),
    );
  }
}

/// The exact phrases spoken. The offline voice pack caches exactly
/// these forms (see VoiceService.announcementPhrasesForStop).
String arrivedPhrase(String stopName, {String stopWord = 'မှတ်တိုင်'}) =>
    '$stopName $stopWord ရောက်ပါပြီ';

String nextStopPhrase(String stopName, {String stopWord = 'မှတ်တိုင်'}) =>
    'နောက် $stopWord $stopName ပါ';

String destinationNearPhrase(
  String stopName, {
  String stopWord = 'မှတ်တိုင်',
}) => 'သင်ဆင်းရမည့် $stopWord $stopName ရောက်ခါနီးပါပြီ';
