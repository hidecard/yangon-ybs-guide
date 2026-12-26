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

/// The [limit] nearest stops to (lat, lng), nearest first.
///
/// Stops without usable coordinates are skipped, and duplicates of the
/// same physical stop (same name + coordinates, listed by several
/// routes) appear once. Pure function — unit-tested.
List<NearestStop> nearestStops(
  List<BusStop> stops,
  double lat,
  double lng, {
  int limit = 5,
}) {
  if (limit <= 0) return const [];
  final seen = <String>{};
  final scored = <NearestStop>[];
  for (final stop in stops) {
    if (!stop.lat.isFinite || !stop.lng.isFinite) continue;
    if (stop.lat == 0 && stop.lng == 0) continue;
    if (stop.lat < -90 || stop.lat > 90) continue;
    if (stop.lng < -180 || stop.lng > 180) continue;
    final key =
        '${stop.nameMm}|${stop.lat.toStringAsFixed(5)}|'
        '${stop.lng.toStringAsFixed(5)}';
    if (!seen.add(key)) continue;
    scored.add(NearestStop(stop, getDistance(lat, lng, stop.lat, stop.lng)));
  }
  scored.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
  return scored.take(limit).toList(growable: false);
}
