import '../models.dart';
import 'route_finder.dart' show getDistance;

class NearestStop {
  final BusStop stop;

  /// Straight-line distance in kilometres.
  final double distanceKm;
  const NearestStop(this.stop, this.distanceKm);

  /// Walking minutes at a normal adult pace (kWalkSpeedKmh).
  int get walkMinutes => (distanceKm / kWalkSpeedKmh * 60).ceil();

  String get distanceLabel => distanceKm < 1
      ? '${(distanceKm * 1000).round()}m'
      : '${distanceKm.toStringAsFixed(1)}km';
}

/// Same-name stops closer than this are the same physical stop (the two
/// kerbs / direction entries of one stop, often 50-250 m apart in the
/// data). Beyond it, a repeated name is a genuinely different place.
const double kSameStopClusterKm = 0.35;

String _normalizedStopName(String name) =>
    name.replaceAll(RegExp(r'[\s\u200b\u200c\u200d]+'), '').trim();

/// The [limit] nearest stops to (lat, lng), nearest first.
///
/// Stops without usable coordinates are skipped. Duplicates of the same
/// physical stop appear once: exact name+coordinate repeats, and also
/// same-name entries within [kSameStopClusterKm] of a nearer kept entry
/// (opposite-kerb direction stops -- the home screen listed
/// the same market stop at 100 m and again at 189 m). The nearest entry
/// of each cluster wins. Pure function -- unit-tested.
List<NearestStop> nearestStops(
  List<BusStop> stops,
  double lat,
  double lng, {
  int limit = 5,
}) {
  if (limit <= 0) return const [];
  final scored = <NearestStop>[];
  for (final stop in stops) {
    if (!stop.lat.isFinite || !stop.lng.isFinite) continue;
    if (stop.lat == 0 && stop.lng == 0) continue;
    if (stop.lat < -90 || stop.lat > 90) continue;
    if (stop.lng < -180 || stop.lng > 180) continue;
    scored.add(NearestStop(stop, getDistance(lat, lng, stop.lat, stop.lng)));
  }
  scored.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
  final kept = <NearestStop>[];
  for (final entry in scored) {
    if (kept.length >= limit) break;
    final name = _normalizedStopName(entry.stop.nameMm);
    final duplicate = kept.any(
      (k) =>
          _normalizedStopName(k.stop.nameMm) == name &&
          getDistance(k.stop.lat, k.stop.lng, entry.stop.lat, entry.stop.lng) <=
              kSameStopClusterKm,
    );
    if (!duplicate) kept.add(entry);
  }
  return kept;
}
