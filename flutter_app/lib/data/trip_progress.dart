/// Single source of truth for "where am I in this trip".
///
/// The persisted trip state carries `index` = the next stop the tracker
/// is heading for (0 = the boarding stop, before it is reached). Every
/// surface -- trip hero, progress banner, floating overlay, persistent
/// notification, trip bar -- must derive current/next/remaining from
/// THIS function. Previously the hero read the tracker index while the
/// banner re-derived "current" from the nearest stop by GPS, so the
/// same screen said next=boarding/10 left and arrived-boarding/
/// next=the following stop/9 stops at once.
class TripProgressView {
  /// Index of the next stop to reach (into the trip stop list).
  final int index;

  /// Total stops in the trip list (boarding .. destination inclusive).
  final int total;

  /// Last stop the tracker has passed, or null before boarding.
  final String? currentStop;

  /// Next stop to reach ('' when the list is empty).
  final String nextStop;

  /// Stops still to ride until the destination, counting the
  /// destination. Before boarding (index 0, next = boarding stop) this
  /// equals the plan's stop count (total - 1), matching the Find Route
  /// card / plan summary; it then counts down to 1 at the destination.
  final int remaining;

  const TripProgressView({
    required this.index,
    required this.total,
    required this.currentStop,
    required this.nextStop,
    required this.remaining,
  });

  /// 0..1 for progress bars (0 before boarding, 1 at destination).
  double get fraction =>
      total <= 1 ? 1 : (index.clamp(0, total - 1)) / (total - 1);
}

/// Derives the view from the persisted trip stop names + tracker index.
/// [stopNames] is boarding..destination; [index] is clamped into range.
TripProgressView tripProgressView(List<String> stopNames, int index) {
  if (stopNames.isEmpty) {
    return const TripProgressView(
      index: 0,
      total: 0,
      currentStop: null,
      nextStop: '',
      remaining: 0,
    );
  }
  final i = index.clamp(0, stopNames.length - 1);
  return TripProgressView(
    index: i,
    total: stopNames.length,
    currentStop: i > 0 ? stopNames[i - 1] : null,
    nextStop: stopNames[i],
    // max(i,1): at i=0 the boarding stop itself is not a stop ridden,
    // so remaining = total-1 (the plan stop count); from i=1 on it is
    // simply the stops from next..destination inclusive.
    remaining: stopNames.length - (i < 1 ? 1 : i),
  );
}
