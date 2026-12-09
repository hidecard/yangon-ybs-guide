/// Bus + Train combined routing (offline only).
///
/// The train side reuses the already-bundled train data
/// (`assets/train/route_details.json`, loaded by [TrainDataRepository]).
/// Only the Yangon city routes may be used for combined city routing:
/// a route qualifies when EVERY station on its schedule lies inside the
/// Yangon box below. All other routes are intercity (Pyay / Bago /
/// Mandalay, up to ~13 h 30 m) and are excluded — see [isYangonTrainRoute].
///
/// A qualifying train route is converted to a synthetic [BusRoute]
/// ([trainRouteAsBusRoute]) so the existing BFS planner, detail page,
/// trip mode and favorites keep working unchanged: the planner only
/// sees routes + stops, and the synthetic route id (`train:<slug>`)
/// marks train legs. Train stations enter the stops list, so the
/// existing ≤300 m walking-transfer logic connects a bus stop to a
/// nearby station (and vice versa) with no planner changes.
///
/// Pure functions in this file do not depend on Flutter widgets and are
/// covered by `test/combined_routes_test.dart`. [loadCombinedRoutesAndStops]
/// is the only entry point that touches the asset bundle, and it never
/// throws: when train data fails to load the caller gets bus-only lists.
library;

import '../models.dart';
import '../train_models.dart';
import 'train_repository.dart';

// ---------------------------------------------------------------------------
// Yangon city box (verified against the bundled train data, 2026-12-08:
// exactly 23 of 74 routes have ALL stations inside this box).
// ---------------------------------------------------------------------------

const double kYangonTrainLatMin = 16.65;
const double kYangonTrainLatMax = 16.95;
const double kYangonTrainLngMin = 96.0;
const double kYangonTrainLngMax = 96.35;

/// Prefix marking a synthetic train route id (`train:<slug>`). Defined
/// in models.dart ([kTrainRouteIdPrefix]); check with [isTrainRouteId]
/// instead of comparing the prefix inline, so the rule lives in exactly
/// one place.
String _trainRouteId(String slug) => '$kTrainRouteIdPrefix$slug';

/// A train route may be used for combined city routing only when it has
/// at least one station AND every station schedule carries a parseable
/// latitude/longitude inside the Yangon box. Anything else is an
/// intercity route and must be excluded.
bool isYangonTrainRoute(TrainRoute route) {
  if (route.stationSchedules.isEmpty) return false;
  for (final s in route.stationSchedules) {
    final lat = s.latitude;
    final lng = s.longitude;
    if (lat == null ||
        lng == null ||
        lat < kYangonTrainLatMin ||
        lat > kYangonTrainLatMax ||
        lng < kYangonTrainLngMin ||
        lng > kYangonTrainLngMax) {
      return false;
    }
  }
  return true;
}

/// The Yangon city train routes from [routes], in bundle order.
List<TrainRoute> yangonTrainRoutes(List<TrainRoute> routes) =>
    routes.where(isYangonTrainRoute).toList(growable: false);

// ---------------------------------------------------------------------------
// Registry: slug -> TrainRoute, for schedule lookups (ETA) by route id.
// Populated when synthetic routes are built ([combinedRoutesAndStops]).
// Main-isolate only: [estimateTravelMinutes] runs on the main isolate,
// while the BFS itself runs in a `compute` isolate and never consults it.
// A plan restored from storage (favorites) before any combined load
// simply misses the registry and falls back to the distance estimate.
// ---------------------------------------------------------------------------

final Map<String, TrainRoute> _trainRoutesBySlug = {};

/// Replace the registry contents with [routes] (keyed by slug).
void registerTrainRoutes(List<TrainRoute> routes) {
  _trainRoutesBySlug
    ..clear()
    ..addEntries(routes.map((r) => MapEntry(r.slug, r)));
}

TrainRoute? trainRouteBySlug(String slug) => _trainRoutesBySlug[slug];

/// The slug encoded in a synthetic train route id, or null for bus ids.
String? trainSlugForRouteId(String routeId) =>
    isTrainRouteId(routeId) ? routeId.substring(kTrainRouteIdPrefix.length) : null;

/// The [TrainRoute] behind a synthetic train route id, or null when the
/// id is a bus route or the route is not in the registry.
TrainRoute? trainRouteById(String routeId) {
  final slug = trainSlugForRouteId(routeId);
  return slug == null ? null : trainRouteBySlug(slug);
}

/// Short display title of a train route for badges / summaries, e.g.
/// `ဇ-၂` for `train:za-2`. Falls back to the synthetic route's line name
/// (minus the `ရထား ` prefix) when the registry has no entry, and to the
/// raw slug as a last resort — never the full `train:<slug>` id.
String trainRouteTitle(BusRoute route) {
  final train = trainRouteById(route.id);
  if (train != null && train.title.isNotEmpty) return train.title;
  final line = route.lineName;
  if (line != null && line.startsWith('ရထား ')) {
    return line.substring('ရထား '.length);
  }
  return trainSlugForRouteId(route.id) ?? route.id;
}

// ---------------------------------------------------------------------------
// Synthetic bus route conversion.
// ---------------------------------------------------------------------------

/// Base for synthetic train-stop ids. Real bus stop ids are positive, so
/// negative ids can never collide with them. Each Yangon route gets its
/// own 1000-wide block (`base - routeIndex * 1000`); no route has more
/// than 39 stations, so ids are unique across routes and stable as long
/// as the train bundle order is unchanged.
const int kTrainStopIdBase = -100000;

/// Convert a Yangon [TrainRoute] to a synthetic [BusRoute] the existing
/// planner/detail/trip code can consume as-is.
///
/// - id `train:<slug>`, line name `ရထား <title>` (e.g. `ရထား ဇ-၂`);
/// - stops = station titles in schedule order;
/// - stopsDetailed = one [BusStop] per schedule entry (name = station
///   title, coordinates from the schedule, road/township empty, id =
///   [firstStationId] minus the station index).
///
/// [firstStationId] defaults to [kTrainStopIdBase]; callers building
/// several routes pass a per-route base (see [combinedRoutesAndStops]).
/// A schedule entry without coordinates yields a (0, 0) stop — the
/// Yangon filter guarantees coordinates for routes built through
/// [combinedRoutesAndStops], so this only guards direct misuse.
BusRoute trainRouteAsBusRoute(
  TrainRoute route, {
  int firstStationId = kTrainStopIdBase,
}) {
  final detailed = <BusStop>[];
  for (var i = 0; i < route.stationSchedules.length; i++) {
    final s = route.stationSchedules[i];
    detailed.add(
      BusStop(
        id: firstStationId - i,
        lat: s.latitude ?? 0.0,
        lng: s.longitude ?? 0.0,
        nameEn: s.slug,
        nameMm: s.title,
        roadEn: '',
        roadMm: '',
        townshipEn: '',
        townshipMm: '',
      ),
    );
  }
  return BusRoute(
    id: _trainRouteId(route.slug),
    color: route.color,
    lineName: 'ရထား ${route.title}',
    stops: route.stationSchedules.map((s) => s.title).toList(growable: false),
    stopsDetailed: detailed,
  );
}

// ---------------------------------------------------------------------------
// Schedule times.
// ---------------------------------------------------------------------------

final _trainTimePattern = RegExp(r'^(\d{1,2}):(\d{2})\s*([AaPp][Mm])$');

/// Parse a bundled schedule time such as `07:05 AM` to minutes since
/// midnight. Returns null for anything unparseable — never invent a time.
int? parseTrainTimeMinutes(String time) {
  final m = _trainTimePattern.firstMatch(time.trim());
  if (m == null) return null;
  final hour = int.tryParse(m.group(1)!);
  final minute = int.tryParse(m.group(2)!);
  if (hour == null || minute == null) return null;
  if (hour < 1 || hour > 12 || minute < 0 || minute > 59) return null;
  final hour24 = hour % 12 + (m.group(3)!.toUpperCase() == 'PM' ? 12 : 0);
  return hour24 * 60 + minute;
}

/// Real scheduled ride minutes on [route] from [fromStation] to
/// [toStation], in schedule order: the first occurrence of [fromStation],
/// then the first occurrence of [toStation] after it (this also handles
/// circular routes, where the origin station repeats at the end).
/// Returns null when either time is unparseable or [toStation] is not
/// after [fromStation] in the schedule — the caller must fall back to
/// the distance estimate instead of inventing a time.
int? trainLegMinutes(
  TrainRoute route,
  String fromStation,
  String toStation,
) {
  final schedules = route.stationSchedules;
  int? fromMinutes;
  var fromIndex = -1;
  for (var i = 0; i < schedules.length; i++) {
    if (schedules[i].title == fromStation) {
      fromIndex = i;
      fromMinutes = parseTrainTimeMinutes(schedules[i].time);
      break;
    }
  }
  if (fromIndex < 0 || fromMinutes == null) return null;
  for (var i = fromIndex + 1; i < schedules.length; i++) {
    if (schedules[i].title == toStation) {
      final toMinutes = parseTrainTimeMinutes(schedules[i].time);
      if (toMinutes == null || toMinutes <= fromMinutes) return null;
      return toMinutes - fromMinutes;
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Combined lists.
// ---------------------------------------------------------------------------

/// Bus routes + stops with the Yangon train routes merged in as synthetic
/// routes. Train stations are included in the stops list so the existing
/// ≤300 m walk-neighbour logic connects bus stops and stations. Also
/// populates the train-route registry used for schedule-based ETAs.
///
/// The returned lists are fresh objects each call; callers that search
/// repeatedly should cache the result (see [CombinedRoutesCache]) so the
/// planner's walk-neighbour cache (keyed by list identity) stays warm.
({List<BusRoute> routes, List<BusStop> stops}) combinedRoutesAndStops(
  List<BusRoute> busRoutes,
  List<BusStop> busStops,
  List<TrainRoute> trainRoutes,
) {
  final yangon = yangonTrainRoutes(trainRoutes);
  registerTrainRoutes(yangon);
  final synthetic = <BusRoute>[];
  for (var i = 0; i < yangon.length; i++) {
    synthetic.add(
      trainRouteAsBusRoute(
        yangon[i],
        firstStationId: kTrainStopIdBase - i * 1000,
      ),
    );
  }
  final stops = <BusStop>[
    ...busStops,
    for (final r in synthetic) ...r.stopsDetailed,
  ];
  return (
    routes: <BusRoute>[...busRoutes, ...synthetic],
    stops: stops,
  );
}

/// Load the train bundle and merge it with the bus lists. Never throws:
/// when the train data fails to load (missing/corrupt bundle) the caller
/// gets the bus-only lists, so combined search degrades to today's
/// bus-only behaviour instead of crashing.
Future<({List<BusRoute> routes, List<BusStop> stops})>
loadCombinedRoutesAndStops(
  List<BusRoute> busRoutes,
  List<BusStop> busStops,
) async {
  try {
    await TrainDataRepository.instance.load();
    return combinedRoutesAndStops(
      busRoutes,
      busStops,
      TrainDataRepository.instance.routes,
    );
  } catch (_) {
    return (routes: busRoutes, stops: busStops);
  }
}

/// Per-page cache for the combined lists: the train bundle is loaded once
/// and the merged lists are rebuilt only when the underlying bus lists
/// change identity (DataRepository replaces them wholesale on load).
/// [current] is the synchronous view for build methods that cannot await
/// (bus-only until the first load completes); [load] is the async view
/// for searches.
class CombinedRoutesCache {
  List<BusRoute>? _busRoutes;
  List<BusStop>? _busStops;
  List<BusRoute>? _routes;
  List<BusStop>? _stops;

  Future<({List<BusRoute> routes, List<BusStop> stops})> load(
    List<BusRoute> busRoutes,
    List<BusStop> busStops,
  ) async {
    if (identical(_busRoutes, busRoutes) &&
        identical(_busStops, busStops) &&
        _routes != null &&
        _stops != null) {
      return (routes: _routes!, stops: _stops!);
    }
    final combined = await loadCombinedRoutesAndStops(busRoutes, busStops);
    _busRoutes = busRoutes;
    _busStops = busStops;
    _routes = combined.routes;
    _stops = combined.stops;
    return combined;
  }

  ({List<BusRoute> routes, List<BusStop> stops}) current(
    List<BusRoute> busRoutes,
    List<BusStop> busStops,
  ) {
    if (identical(_busRoutes, busRoutes) &&
        identical(_busStops, busStops) &&
        _routes != null &&
        _stops != null) {
      return (routes: _routes!, stops: _stops!);
    }
    return (routes: busRoutes, stops: busStops);
  }
}

/// Routes for a RETURN (end → start) search: bus routes are reversed, as
/// today, but train routes are NOT reversed — a train only runs in its
/// bundled direction. The return trip is served by the opposite-direction
/// train route (e.g. kha-1 for za-1) or, on circular routes, by riding
/// the same route forward the long way round. Reversing a train route
/// would invent a service that does not run.
List<BusRoute> reversedRoutesForSearch(List<BusRoute> routes) => routes
    .map((r) => isTrainRouteId(r.id) ? r : reversedBusRoute(r))
    .toList(growable: false);
