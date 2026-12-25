import '../models.dart';
import 'route_finder.dart';

/// One plan's comparable metrics (feature 43: route comparison).
class PlanComparison {
  final SearchResult result;
  final int minutes;
  final int transfers;
  final int stops;
  final int walkMinutes;
  final double walkKm;
  final bool isFastest;
  final bool isFewestTransfers;
  final bool isFewestStops;
  final bool isLeastWalking;

  const PlanComparison({
    required this.result,
    required this.minutes,
    required this.transfers,
    required this.stops,
    required this.walkMinutes,
    required this.walkKm,
    required this.isFastest,
    required this.isFewestTransfers,
    required this.isFewestStops,
    required this.isLeastWalking,
  });

  /// Burmese highlight badges; empty when this plan wins nothing.
  List<String> get badgesMm => [
    if (isFastest) 'အမြန်ဆုံး',
    if (isFewestTransfers) 'ပြောင်းစီး အနည်းဆုံး',
    if (isFewestStops) 'မှတ်တိုင် အနည်းဆုံး',
    if (isLeastWalking) 'လမ်းလျှောက် အနည်းဆုံး',
  ];
}

/// Compares [results] (already the distinct alternatives from
/// [buildAlternativePlans]) and flags the winner of each metric.
/// Ties share the badge. Order is preserved (first = recommended).
List<PlanComparison> comparePlans(List<SearchResult> results) {
  if (results.isEmpty) return const [];
  final minutes = [for (final r in results) estimateTravelMinutes(r)];
  final stops = [for (final r in results) planStopCount(r.steps)];
  final walkMin = [for (final r in results) planWalkMinutes(r.steps)];
  final walkKm = [for (final r in results) planWalkDistanceKm(r.steps)];

  int minInt(List<int> v) => v.reduce((a, b) => a < b ? a : b);
  final bestMinutes = minInt(minutes);
  final bestTransfers = minInt([for (final r in results) r.transferCount]);
  final bestStops = minInt(stops);
  final bestWalk = minInt(walkMin);
  // Only badge a metric when plans actually differ on it; otherwise
  // every card would claim every badge.
  final minutesDiffer = minutes.any((m) => m != bestMinutes);
  final transfersDiffer =
      results.any((r) => r.transferCount != bestTransfers);
  final stopsDiffer = stops.any((s) => s != bestStops);
  final walkDiffer = walkMin.any((w) => w != bestWalk);

  return [
    for (var i = 0; i < results.length; i++)
      PlanComparison(
        result: results[i],
        minutes: minutes[i],
        transfers: results[i].transferCount,
        stops: stops[i],
        walkMinutes: walkMin[i],
        walkKm: walkKm[i],
        isFastest: minutesDiffer && minutes[i] == bestMinutes,
        isFewestTransfers:
            transfersDiffer && results[i].transferCount == bestTransfers,
        isFewestStops: stopsDiffer && stops[i] == bestStops,
        isLeastWalking: walkDiffer && walkMin[i] == bestWalk,
      ),
  ];
}
