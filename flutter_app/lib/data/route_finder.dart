import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;

import '../models.dart';
import 'combined_routes.dart';

double getDistance(double lat1, double lon1, double lat2, double lon2) {
  const R = 6371.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  // Clamp: float error can push `a` a hair past 1 for (near-)antipodal
  // points, making sqrt(1 - a) NaN and poisoning every downstream sort.
  final clamped = a.clamp(0.0, 1.0);
  final c = 2 * math.atan2(math.sqrt(clamped), math.sqrt(1 - clamped));
  return R * c;
}

/// Calculates the geographic distance covered by each leg of a planned trip.
/// Shared by the search UI and the assistant so direct routes are not shown as
/// zero-distance results.
double calculatePathDistance(List<PathStep> path, List<BusStop> allStops) {
  // ONE distance definition everywhere (Find Route card, leg row, detail
  // page, Assistant): distance actually travelled along the route's
  // consecutive stops, plus walking legs. Previously this returned the
  // straight-line endpoint distance while the detail page showed the
  // leg-sum, so the same plan showed 4.2 km on the card and 4.38 km in
  // the leg row.
  final travelled = estimatePlanDistanceKm(path);
  if (travelled > 0) return travelled;
  // Fallback for routes without detailed stop coordinates. The
  // name->stop map is identity-cached: this runs inside the BFS cost
  // function (once per explored node), so rebuilding it per call made
  // coordinate-less searches O(nodes x stops).
  final byName = _stopByNameFor(allStops);
  var total = 0.0;
  for (final step in path) {
    final from = byName[step.fromStop];
    final to = byName[step.toStop];
    if (from != null && to != null) {
      total += getDistance(from.lat, from.lng, to.lat, to.lng);
    }
    total += step.walkDistanceKm;
  }
  return total;
}

/// Total walking distance (km) of all walking-transfer legs in [steps].
double planWalkDistanceKm(List<PathStep> steps) {
  var total = 0.0;
  for (final step in steps) {
    total += step.walkDistanceKm;
  }
  return total;
}

/// Total walking time (minutes) of all walking-transfer legs in [steps],
/// at [kWalkSpeedKmh].
int planWalkMinutes(List<PathStep> steps) {
  // Per-leg ceil, summed -- the same numbers the leg rows show
  // (step.walkMinutes). Ceil-of-total made two 100 m walks read
  // 2+2 in the rows but 3 in the summary.
  var total = 0;
  for (final step in steps) {
    total += step.walkMinutes;
  }
  return total;
}

/// Maximum distance (km) for a walking transfer between two different
/// stops: close enough to walk in about 4 minutes.
const double kMaxWalkTransferKm = 0.3;

/// Maximum walking-transfer neighbours kept per stop (the closest ones),
/// to bound the extra BFS branching a dense stop cluster would add.
const int kMaxWalkNeighbours = 8;

// Cache for [_walkNeighboursFor], keyed by the identity of the stops
// list: DataRepository replaces the list wholesale on every load, so an
// identical() check is a reliable invalidation signal (the same trick
// FindRoutePage uses for its autocomplete index). Inside a `compute`
// isolate the cache simply starts empty, which is fine.
List<BusStop>? _walkCacheSource;
Map<String, List<({String name, double km})>>? _walkCache;

// Identity-keyed single-entry caches over the stops list (same
// invalidation trick as the walk cache above): DataRepository replaces
// the list wholesale on reload, so identical() means "same data".
List<BusStop>? _stopIndexSource;
Map<String, BusStop>? _stopByNameCache;
Set<String>? _duplicateStopNamesCache;

/// First stop per Burmese name, cached by stops-list identity.
Map<String, BusStop> _stopByNameFor(List<BusStop> allStops) {
  if (!identical(_stopIndexSource, allStops) || _stopByNameCache == null) {
    _stopIndexSource = allStops;
    _duplicateStopNamesCache = null;
    final byName = <String, BusStop>{};
    for (final stop in allStops) {
      byName.putIfAbsent(stop.nameMm, () => stop);
    }
    _stopByNameCache = byName;
  }
  return _stopByNameCache!;
}

/// Names carried by more than one distinct stop id, cached by
/// stops-list identity. [getDisambiguatedStopDisplay] is called per
/// rendered stop row; scanning all stops for duplicates each time made
/// a route-detail build O(stops^2).
Set<String> _duplicateStopNamesFor(List<BusStop> allStops) {
  _stopByNameFor(allStops); // ensures the identity slot is current
  var dup = _duplicateStopNamesCache;
  if (dup == null) {
    final firstId = <String, int>{};
    dup = <String>{};
    for (final s in allStops) {
      final prev = firstId[s.nameMm];
      if (prev == null) {
        firstId[s.nameMm] = s.id;
      } else if (prev != s.id) {
        dup.add(s.nameMm);
      }
    }
    _duplicateStopNamesCache = dup;
  }
  return dup;
}

/// Precomputed walking-transfer edges between UNIQUE stop names: for each
/// stop name, the other stop names whose representative coordinates are
/// within [kMaxWalkTransferKm]. Built with grid/cell bucketing (cell
/// ~440 m) so it is O(n) over the ~3.2k unique stops instead of an O(n²)
/// all-pairs scan; stops that share a name collapse to one representative
/// (first occurrence), exactly like the name-keyed maps the planner uses.
Map<String, List<({String name, double km})>> _walkNeighboursFor(
  List<BusStop> allStops,
) {
  if (identical(_walkCacheSource, allStops) && _walkCache != null) {
    return _walkCache!;
  }
  final unique = <String, BusStop>{};
  for (final s in allStops) {
    unique.putIfAbsent(s.nameMm, () => s);
  }
  const cellDeg = 0.004;
  final cells = <(int, int), List<BusStop>>{};
  (int, int) cellOf(BusStop s) =>
      ((s.lat / cellDeg).floor(), (s.lng / cellDeg).floor());
  for (final s in unique.values) {
    cells.putIfAbsent(cellOf(s), () => []).add(s);
  }
  final result = <String, List<({String name, double km})>>{};
  for (final s in unique.values) {
    final (cx, cy) = cellOf(s);
    final found = <({String name, double km})>[];
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        for (final other in cells[(cx + dx, cy + dy)] ?? const <BusStop>[]) {
          if (other.nameMm == s.nameMm) continue;
          final d = getDistance(s.lat, s.lng, other.lat, other.lng);
          if (d <= kMaxWalkTransferKm) found.add((name: other.nameMm, km: d));
        }
      }
    }
    if (found.isEmpty) continue;
    found.sort((a, b) => a.km.compareTo(b.km));
    result[s.nameMm] = found.take(kMaxWalkNeighbours).toList(growable: false);
  }
  _walkCacheSource = allStops;
  _walkCache = result;
  return result;
}

/// BFS route planner (max 4 transfers, matching the web app), mirrors
/// performBFS in App.tsx. Uses a stop->routes index built once and a
/// [ListQueue] (O(1) dequeue) instead of repeated full scans and
/// `List.removeAt(0)`; a node budget keeps the wider transfer search
/// bounded on large inputs.
List<SearchResult> performBFS(
  String start,
  String end,
  List<BusRoute> allRoutes,
  List<BusStop> allStops,
) {
  // Same origin/destination (or a blank endpoint) is not a bus trip:
  // without this guard a loop/out-and-back route "finds" a ride that
  // leaves the stop and comes back to it, and the transfer search
  // burns its whole node budget proving a circuit exists. Callers
  // surface the empty result as "no route / already there".
  if (start.isEmpty || end.isEmpty || start == end) return const [];

  final routeStopPositions = <String, Map<String, List<int>>>{};
  for (final r in allRoutes) {
    final idxMap = <String, List<int>>{};
    for (int i = 0; i < r.stops.length; i++) {
      idxMap.putIfAbsent(r.stops[i], () => []).add(i);
    }
    routeStopPositions[r.id] = idxMap;
  }

  double calcPathDistance(List<PathStep> path) =>
      calculatePathDistance(path, allStops);

  // Walking-transfer edges between distinct stop names (≤300 m apart).
  // Empty when no stop coordinates are available (e.g. unit-test
  // fixtures), in which case the search behaves exactly as before.
  final walkNeighbours = _walkNeighboursFor(allStops);

  // stop name -> routes serving it, built once per search (previously
  // every node expansion re-scanned allRoutes with .where(...)).
  final routesByStop = <String, List<BusRoute>>{};
  for (final r in allRoutes) {
    // Unique names per route: a loop route listing the same stop 3x
    // was expanded 3x at that stop (positions already cover every
    // occurrence), tripling queue churn for identical work.
    for (final stopName in r.stops.toSet()) {
      routesByStop.putIfAbsent(stopName, () => []).add(r);
    }
  }

  final queue = ListQueue<_QueueItem>()
    ..add(_QueueItem(currentStop: start, path: [], usedRouteIds: {}));
  // The trip may also START with a short walk: board the first bus at a
  // stop within walking distance of the origin stop instead of only at
  // the origin stop itself.
  for (final w
      in walkNeighbours[start] ?? const <({String name, double km})>[]) {
    // Walking straight to the destination is a walk-only trip, which
    // has no ride step to render (steps.first invariant) — and
    // boarding AT the destination only ever produced ride-away-and-
    // back loop plans. Skip it; a direct bus from `start` is still
    // found via the origin queue item.
    if (w.name == end) continue;
    queue.add(
      _QueueItem(
        currentStop: w.name,
        path: [],
        usedRouteIds: {},
        pendingWalkFrom: start,
        pendingWalkKm: w.km,
      ),
    );
  }
  // Best (fewest transfers, then shortest distance) cost seen to reach a stop
  // via a given set of used routes. Lets us re-explore a stop only when it
  // yields a genuinely better plan, instead of a single global `visited` set
  // that permanently blocks valid transfer points.
  final bestCost = <String, int>{};
  final finalResults = <SearchResult>[];
  // Web parity: the web planner advertises up to 4 transfers. This is
  // only safe with the index + queue above, plus the node budget below.
  const maxTransfers = 4;
  const maxExploredNodes = 60000;
  var exploredNodes = 0;

  int costOf(List<PathStep> path) =>
      path.length * 1000000 + (calcPathDistance(path) * 1000).round();

  while (queue.isNotEmpty) {
    final item = queue.removeFirst();
    if (++exploredNodes > maxExploredNodes) break;
    final currentStop = item.currentStop;

    if (item.path.length > maxTransfers + 1) continue;

    // Skip only if a cheaper path to this exact state already exists.
    // A state reached on foot is a DIFFERENT state from the same stop
    // reached by bus (the walk still has to be paid for in the next
    // ride's step), so the pending walk is part of the key and its
    // distance part of the cost.
    // Sort the used-route ids: Set iteration order is insertion order,
    // so the same set reached via a different boarding order produced
    // a different key and was re-explored as a "new" state.
    final usedKey = (item.usedRouteIds.toList()..sort()).join(',');
    final key = '$currentStop|$usedKey|${item.pendingWalkFrom ?? ''}';
    final c = costOf(item.path) + (item.pendingWalkKm * 1000).round();
    final prev = bestCost[key];
    if (prev != null && prev <= c) continue;
    bestCost[key] = c;

    // Stops this plan has already alighted at (plus the origin and any
    // walk-from stop). Riding/walking BACK to one is a transfer loop:
    // whatever could be boarded there could have been boarded the
    // first time, for strictly less distance. Pruning these keeps
    // dense clusters from filling the node budget with circuits.
    final visitedStops = <String>{
      start,
      if (item.pendingWalkFrom != null) item.pendingWalkFrom!,
      for (final step in item.path) step.fromStop,
      for (final step in item.path) step.toStop,
    };

    // Walking transfer: from the stop we just alighted at, walk to a
    // nearby DIFFERENT stop and board there. The walk is not a step yet —
    // it is attached to the next ride step when that ride is boarded
    // (see PathStep.walkFromStop). One walk per boarding, and only while
    // another boarding is still allowed, so the search stays bounded.
    if (item.pendingWalkFrom == null && item.path.length <= maxTransfers) {
      for (final w
          in walkNeighbours[currentStop] ??
              const <({String name, double km})>[]) {
        // Never walk to the destination itself (walk-only arrival has
        // no ride step; boarding there loops away and back) or back to
        // a stop this plan already visited.
        if (w.name == end || visitedStops.contains(w.name)) continue;
        queue.add(
          _QueueItem(
            currentStop: w.name,
            path: item.path,
            usedRouteIds: item.usedRouteIds,
            pendingWalkFrom: currentStop,
            pendingWalkKm: w.km,
          ),
        );
      }
    }

    final availableRoutes = routesByStop[currentStop] ?? const <BusRoute>[];
    for (final route in availableRoutes) {
      if (item.usedRouteIds.contains(route.id)) continue;

      final newUsed = {...item.usedRouteIds, route.id};
      final positions = routeStopPositions[route.id]?[currentStop] ?? [];

      for (final pos in positions) {
        final destIdx = route.stops.indexOf(end, pos + 1);
        if (destIdx != -1) {
          final stepPath = [
            ...item.path,
            PathStep(
              route: route,
              fromStop: currentStop,
              toStop: end,
              isTrain: isTrainRouteId(route.id),
              walkFromStop: item.pendingWalkFrom,
              walkDistanceKm: item.pendingWalkKm,
            ),
          ];
          finalResults.add(
            SearchResult(
              steps: stepPath,
              transferCount: stepPath.length - 1,
              totalDistance: calcPathDistance(stepPath),
            ),
          );
          // No `continue`: alighting BEFORE the destination to transfer
          // (e.g. onto a train) can be faster than riding this route
          // all the way, so downstream transfer stops are still queued.
        }

        if (item.path.length <= maxTransfers) {
          // Visit EVERY downstream stop on the route (no step skipping),
          // so no valid transfer point is missed. When this route
          // reaches the destination, only stops before it are useful
          // transfer points.
          final lastTransferIdx = destIdx != -1 ? destIdx : route.stops.length;
          for (int i = pos + 1; i < lastTransferIdx; i++) {
            final nextStop = route.stops[i];
            // Skip zero-length legs (consecutive duplicate stop names
            // in route data) and transfer loops back to a stop this
            // plan already alighted at.
            if (nextStop == currentStop || visitedStops.contains(nextStop)) {
              continue;
            }
            final stepPath = [
              ...item.path,
              PathStep(
                route: route,
                fromStop: currentStop,
                toStop: nextStop,
                isTrain: isTrainRouteId(route.id),
                walkFromStop: item.pendingWalkFrom,
                walkDistanceKm: item.pendingWalkKm,
              ),
            ];
            queue.add(
              _QueueItem(
                currentStop: nextStop,
                path: stepPath,
                usedRouteIds: {...newUsed},
              ),
            );
          }
        }
      }
    }
    if (finalResults.length >= 40) break;
  }

  finalResults.sort(comparePlansByScore);
  return dedupePlans(finalResults);
}

/// Top-level entry point for [performBFSAsync] (`compute` requires a
/// top-level or static callback taking a single argument).
List<SearchResult> _performBFSEntry(
  ({String start, String end, List<BusRoute> routes, List<BusStop> stops})
  request,
) => performBFS(request.start, request.end, request.routes, request.stops);

/// Runs [performBFS] on a background isolate so a wide transfer search
/// (up to 60,000 explored nodes over ~17k stop entries) never blocks the
/// UI thread — previously the search spinner could not even animate
/// while a search ran. Results, ordering and the maxTransfers behaviour
/// are identical to calling [performBFS] directly; only the execution
/// thread differs. The model objects are plain immutable data (strings,
/// numbers, Color) and are copied to the worker isolate by value.
Future<List<SearchResult>> performBFSAsync(
  String start,
  String end,
  List<BusRoute> routes,
  List<BusStop> stops,
) => compute(_performBFSEntry, (
  start: start,
  end: end,
  routes: routes,
  stops: stops,
));

class _QueueItem {
  final String currentStop;
  final List<PathStep> path;
  final Set<String> usedRouteIds;

  /// Set when [currentStop] was reached ON FOOT from [pendingWalkFrom]:
  /// the walk is attached to the next ride step boarded from here.
  final String? pendingWalkFrom;
  final double pendingWalkKm;
  _QueueItem({
    required this.currentStop,
    required this.path,
    required this.usedRouteIds,
    this.pendingWalkFrom,
    this.pendingWalkKm = 0,
  });
}

/// Resolve the precise [BusStop] for a name when several stops share the
/// same name (e.g. the same stop on a route's forward + backward leg, or two
/// physically different stops with identical names in different areas).
///
/// [hint] is the user's intended location (e.g. current GPS, or the other
/// end of the trip). When provided we pick the same-named stop closest to it,
/// which also keeps the chosen direction consistent with the trip. Without a
/// hint we return the first match by id order.
BusStop? resolveStopByName(
  String name,
  List<BusStop> allStops, {
  ({double lat, double lng})? hint,
}) {
  BusStop? best;
  double bestScore = double.infinity;
  for (final s in allStops) {
    if (s.nameMm != name) continue;
    double score;
    if (hint != null) {
      // Prefer the stop nearest the hint; break ties by id for stability.
      score = getDistance(hint.lat, hint.lng, s.lat, s.lng);
    } else {
      score = s.id.toDouble();
    }
    if (score < bestScore) {
      bestScore = score;
      best = s;
    }
  }
  return best;
}

/// Build disambiguated stop options for autocomplete (name [road · township]).
///
/// Dedupe is by name + road/township AND by proximity: same-named
/// entries within 350 m are opposite kerbs of one stop and collapse
/// to one option (the first), while a same-named stop in another
/// township stays a separate, township-labelled option. Each option
/// carries its English name / road / township / coordinates so
/// search can match English text and rank nearest-first.
List<StopOption> buildDisambiguatedStops(
  List<BusStop> stops, {
  List<BusRoute> routes = const [],
}) {
  // Lines serving each stop for the picker rows, matched by name
  // AND proximity (<=400 m): keying by name alone gave every
  // same-named stop in another township the union of all lines.
  // Labels are preformatted ("YBS 30"; non-numeric services keep
  // their own name, never "YBS Dala - Twante").
  final detailedByName = <String, List<(BusStop, String)>>{};
  if (routes.isNotEmpty) {
    for (final route in routes) {
      final number = publicLineNumber(route.id);
      final label = number != null
          ? 'YBS $number'
          : isTrainRouteId(route.id)
          ? 'ရထား ${trainRouteTitle(route)}'
          : route.id;
      for (final stop in route.stopsDetailed) {
        (detailedByName[stop.nameMm] ??= []).add((stop, label));
      }
    }
  }
  List<String> linesFor(BusStop stop) {
    final entries = detailedByName[stop.nameMm];
    if (entries == null) return const [];
    final labels = <String>{};
    for (final (detailed, label) in entries) {
      if (getDistance(stop.lat, stop.lng, detailed.lat, detailed.lng) <= 0.4) {
        labels.add(label);
      }
    }
    final sorted = labels.toList()
      ..sort((a, b) {
        final na = int.tryParse(a.replaceFirst('YBS ', ''));
        final nb = int.tryParse(b.replaceFirst('YBS ', ''));
        if (na != null && nb != null && na != nb) return na - nb;
        if (na != null) return -1;
        if (nb != null) return 1;
        return a.compareTo(b);
      });
    return sorted;
  }

  final seen = <String>{};
  final options = <StopOption>[];
  final keptByName = <String, List<StopOption>>{};
  for (final stop in stops) {
    final road = stop.roadMm.isNotEmpty ? stop.roadMm : null;
    final township = stop.townshipMm.isNotEmpty ? stop.townshipMm : null;
    // Prefer "road · township"; fall back to whichever is available so a
    // same-named stop in a different area/township is still distinguishable.
    final suffix = road != null && township != null && road != township
        ? '$road · $township'
        : (road ?? township ?? '');
    final key = '${stop.nameMm}|$suffix';
    if (seen.contains(key)) continue;
    final sameName = keptByName[stop.nameMm] ?? const <StopOption>[];
    final isKerbDuplicate = sameName.any(
      (o) =>
          o.lat != null &&
          getDistance(o.lat!, o.lng!, stop.lat, stop.lng) < 0.35,
    );
    if (isKerbDuplicate) continue;
    seen.add(key);
    final option = StopOption(
      raw: stop.nameMm,
      display: suffix.isNotEmpty ? '${stop.nameMm} [$suffix]' : stop.nameMm,
      id: stop.id,
      nameEn: stop.nameEn,
      road: road ?? '',
      township: township ?? '',
      lat: stop.lat,
      lng: stop.lng,
      lines: linesFor(stop),
    );
    options.add(option);
    keptByName.putIfAbsent(stop.nameMm, () => []).add(option);
  }
  options.sort((a, b) => a.display.compareTo(b.display));
  return options;
}

/// Get disambiguated display for a stop (adds road/township if needed).
/// Returns a tuple of (displayName, subtitle) where subtitle is the road/township.
(String, String?) getDisambiguatedStopDisplay(
  BusStop stop,
  List<BusStop> allStops,
) {
  // Cached duplicate-name set (was a full stops scan per rendered row).
  final hasDuplicates = _duplicateStopNamesFor(allStops).contains(stop.nameMm);

  if (!hasDuplicates) {
    return (stop.nameMm, null);
  }

  final parts = <String>[];
  if (stop.roadMm.isNotEmpty) parts.add(stop.roadMm);
  if (stop.townshipMm.isNotEmpty && stop.townshipMm != stop.roadMm) {
    parts.add(stop.townshipMm);
  }

  if (parts.isEmpty) return (stop.nameMm, null);
  if (parts.length == 1) return (stop.nameMm, parts.first);
  return (stop.nameMm, '${parts[0]} · ${parts[1]}');
}

// Identity-keyed single-entry index over a stop-name list, shared by
// the Assistant parser and fuzzy resolver. Callers pass the SAME list
// object for every query in a session (Assistant memoises it), so the
// dedupe/sort/normalize work happens once instead of per message:
// the raw list carries one entry per stop occurrence (~17k, mostly
// duplicates), and the old code copied+sorted+rescanned it — plus
// re-normalized every name in up to five passes — on every question.
List<String>? _nameIndexSource;
List<String>? _uniqueNamesByLengthDesc;
List<String>? _normalizedNamesParallel;

({List<String> uniqueByLengthDesc, List<String> normalizedParallel})
_nameIndexFor(List<String> allStopNames) {
  if (!identical(_nameIndexSource, allStopNames) ||
      _uniqueNamesByLengthDesc == null ||
      _normalizedNamesParallel == null) {
    _nameIndexSource = allStopNames;
    // Normalized form parallel to the ORIGINAL list (resolveStopName
    // semantics depend on original order for first-match rules).
    _normalizedNamesParallel = [
      for (final n in allStopNames) _normalizeStopText(n),
    ];
    final unique = <String>{
      for (final n in allStopNames)
        if (n.trim().isNotEmpty) n,
    }.toList()..sort((a, b) => b.length.compareTo(a.length));
    _uniqueNamesByLengthDesc = unique;
  }
  return (
    uniqueByLengthDesc: _uniqueNamesByLengthDesc!,
    normalizedParallel: _normalizedNamesParallel!,
  );
}

/// Whether [after] (text right after a stop name) starts with an
/// origin particle (ကနေ / မှ). မှန် ("correct") is not the particle မှ.
bool _startsWithOriginParticle(String after) {
  final t = after.trimLeft();
  if (t.startsWith('ကနေ')) return true;
  // Bare က + space ("လှည်းတန်းက စီးမယ်") is also origin.
  if (t.startsWith('က ')) return true;
  // မှ is origin only when it ends the syllable: မှာ/မှန်/မှန်း continue
  // the word and are not the particle.
  if (t.startsWith('မှ')) {
    // မှ is 2 code units; the character after it decides.
    if (t.length == 2) return true;
    if (t.startsWith('မှန်')) return false;
    final next = t[2];
    return !'ာင်ူိီေဲုံ့း'.contains(next);
  }
  return false;
}

/// Whether [after] starts with a destination particle (ကို / သို့).
/// ကိုယ် ("oneself") is not the particle ကို.
bool _startsWithDestParticle(String after) {
  final t = after.trimLeft();
  if (t.startsWith('သို့') ||
      t.startsWith('အထိ') ||
      t.startsWith('ဆီကို') ||
      t.startsWith('ဆီသို့') ||
      t.startsWith('ဘက်ကို')) {
    return true;
  }
  // ကို is destination only when it ends the syllable: ကိုယ်/ကိုင်/ကိုး
  // continue the word.
  if (t.startsWith('ကို')) {
    // ကို is 3 code units; ကိုယ်/ကိုင်/ကိုး continue the syllable.
    if (t.length == 3) return true;
    final next = t[3];
    return !'ငး့ယ်'.contains(next);
  }
  return false;
}

/// Local NLP: extract start/end stop names from Burmese text.
/// Mirrors extractStopsFromText in App.tsx.
Map<String, String?>? extractStopsFromText(
  String text,
  List<String> allStopNames,
) {
  final exact = _extractStops(text, allStopNames, stripSpaces: false);
  if (exact != null && exact['start'] != null && exact['end'] != null) {
    return exact;
  }
  // Spacing/ZWSP variants ("လှည်း တန်း ကနေ ဆူး လေ ကို") match nothing
  // exactly; retry with spaces/ZWSP stripped from text and names.
  final stripped = _extractStops(text, allStopNames, stripSpaces: true);
  if (stripped != null &&
      (exact == null ||
          (stripped['start'] != null && stripped['end'] != null))) {
    return stripped;
  }
  return exact ?? stripped;
}

Map<String, String?>? _extractStops(
  String text,
  List<String> allStopNames, {
  required bool stripSpaces,
}) {
  String clean(String v) =>
      stripSpaces ? v.replaceAll(RegExp(r'[\s\u200b\u200c\u200d]+'), '') : v;
  final normalized = clean(text.trim());
  if (normalized.isEmpty) return null;
  final sorted = _nameIndexFor(allStopNames).uniqueByLengthDesc;

  final found = <_FoundStop>[];
  for (final name in sorted) {
    final key = clean(name);
    if (key.isEmpty) continue;
    // Consider EVERY occurrence, preferring one immediately followed
    // by a role particle: in "ဆူးလေ အနီးက မြေနီကုန်းကနေ ဆူးလေကို"
    // the first ဆူးလေ is just a landmark mention; the trip endpoint
    // is the second, particle-marked occurrence. The old indexOf-only
    // scan assigned roles from the first mention.
    int? chosen;
    var hasOriginOccurrence = false;
    var hasDestOccurrence = false;
    var searchFrom = 0;
    while (true) {
      final index = normalized.indexOf(key, searchFrom);
      if (index < 0) break;
      chosen ??= index;
      final after = normalized.substring(index + key.length);
      final origin = _startsWithOriginParticle(after);
      final dest = _startsWithDestParticle(after);
      hasOriginOccurrence = hasOriginOccurrence || origin;
      hasDestOccurrence = hasDestOccurrence || dest;
      if ((origin || dest) && chosen == index) {
        // Keep scanning: a later occurrence may carry the other role
        // (same stop as both origin and destination).
      } else if (origin || dest) {
        chosen = index;
      }
      searchFrom = index + 1;
    }
    if (chosen == null) continue;
    // Same stop named as both origin and destination: return both so
    // the caller can say "already there" instead of silently filling
    // the other end from conversation memory.
    if (hasOriginOccurrence && hasDestOccurrence) {
      return {'start': name, 'end': name};
    }
    final index = chosen;
    final overlapping = found.any(
      (s) =>
          (index >= s.index && index < s.index + s.keyLength) ||
          (index + key.length > s.index &&
              index + key.length <= s.index + s.keyLength),
    );
    if (!overlapping) {
      found.add(_FoundStop(name, index, key.length));
    }
  }

  found.sort((a, b) => a.index.compareTo(b.index));
  if (found.isEmpty) return null;

  String? start;
  String? end;

  if (found.length >= 2) {
    // Burmese particles decide roles, not word order: "Y ကို X ကနေ"
    // (destination first) must not swap the trip. A stop followed by
    // ကနေ/မှ is the origin; followed by ကို/သို့ is the destination.
    String afterOf(_FoundStop f) => normalized.substring(f.index + f.keyLength);
    bool isOrigin(_FoundStop f) => _startsWithOriginParticle(afterOf(f));
    bool isDest(_FoundStop f) => _startsWithDestParticle(afterOf(f));
    final origins = found.where(isOrigin).toList();
    final dests = found.where(isDest).toList();
    if (origins.isNotEmpty &&
        dests.isNotEmpty &&
        origins.first.name != dests.first.name) {
      start = origins.first.name;
      end = dests.first.name;
    } else if (origins.isNotEmpty) {
      start = origins.first.name;
      end = found.firstWhere((f) => f.name != start).name;
    } else if (dests.isNotEmpty) {
      end = dests.first.name;
      start = found.firstWhere((f) => f.name != end).name;
    } else {
      start = found[0].name;
      end = found[1].name;
    }
  } else {
    final after = normalized.substring(found[0].index + found[0].keyLength);
    final isOrigin = _startsWithOriginParticle(after);
    final isDest =
        !isOrigin &&
        (_startsWithDestParticle(after) ||
            after.contains('သွားချင်') ||
            after.contains('သွားမယ်'));
    if (isDest) {
      end = found[0].name;
    } else {
      start = found[0].name;
    }
  }

  return {'start': start, 'end': end};
}

class _FoundStop {
  final String name;
  final int index;
  final int keyLength;
  _FoundStop(this.name, this.index, this.keyLength);
}

/// Levenshtein edit distance (used for fuzzy Burmese stop-name matching).
int _levenshtein(String a, String b) {
  final m = a.length;
  final n = b.length;
  if (m == 0) return n;
  if (n == 0) return m;
  var prev = List<int>.generate(n + 1, (i) => i);
  var curr = List<int>.filled(n + 1, 0);
  for (int i = 1; i <= m; i++) {
    curr[0] = i;
    for (int j = 1; j <= n; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      curr[j] = [
        prev[j] + 1,
        curr[j - 1] + 1,
        prev[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
    }
    final tmp = prev;
    prev = curr;
    curr = tmp;
  }
  return prev[n];
}

/// Canonicalizes Burmese text for comparison so that common typing
/// variations of the SAME name compare equal:
/// - all whitespace and zero-width characters are removed (Burmese text is
///   often typed with spurious spaces / ZWSP between syllables);
/// - ဉ (U+1009) is folded to ဥ (U+1025) — the two are routinely confused
///   on Burmese keyboards;
/// - a run of medial consonant signs (ျ U+103B, ြ U+103C, ွ U+103D,
///   ှ U+103E) is sorted into canonical storage order, since IMEs differ
///   in the order they emit them.
final RegExp _whitespaceRun = RegExp(r'\s+');

/// Public wrapper so other searches (train stations/routes) fold
/// spaces/ZWSP/digits/spelling variants exactly like stop search.
String normalizeStopSearchText(String value) => _normalizeStopText(value);

String _normalizeStopText(String value) {
  var s = value.trim().toLowerCase();
  s = s
      .replaceAll('\u200B', '')
      .replaceAll('\u200C', '')
      .replaceAll('\u200D', '')
      // Static pattern: constructing a RegExp per call (thousands per
      // keystroke in the old search path) dominated the cost.
      .replaceAll(_whitespaceRun, '');
  s = s.replaceAll('\u1009', '\u1025');
  // စျေး typed for ဈေး ("market") is the commonest Burmese spelling
  // variant in stop names (ဆင်မင်းဈေး, လှည်းကူးဈေး, ...).
  s = s.replaceAll('စျ', 'ဈ');
  // Fold Burmese digits to Latin so '35' finds '၃၅' and '၃၅' finds
  // a stop stored with Latin digits (and vice versa).
  s = burmeseDigitsToLatin(s);
  const medials = {0x103B, 0x103C, 0x103D, 0x103E};
  final runes = s.runes.toList();
  final out = StringBuffer();
  var i = 0;
  while (i < runes.length) {
    if (medials.contains(runes[i])) {
      final run = <int>[];
      while (i < runes.length && medials.contains(runes[i])) {
        run.add(runes[i]);
        i++;
      }
      run.sort();
      for (final r in run) {
        out.writeCharCode(r);
      }
    } else {
      out.writeCharCode(runes[i]);
      i++;
    }
  }
  return out.toString();
}

/// Normalized similarity in [0, 1] between two stop-name fragments
/// (1 = identical after [_normalizeStopText]). Used as the fuzzy fallback
/// ranking when neither exact nor substring matching produces a hit.
double stopNameSimilarity(String a, String b) {
  final na = _normalizeStopText(a);
  final nb = _normalizeStopText(b);
  if (na.isEmpty || nb.isEmpty) return 0;
  if (na == nb) return 1;
  final maxLen = na.length > nb.length ? na.length : nb.length;
  final d = _levenshtein(na, nb);
  return 1 - d / maxLen;
}

/// Resolve a (possibly partial / misspelled) user query fragment to the
/// closest known stop name. Tries exact containment first, then prefix /
/// substring, then a fuzzy Levenshtein match within a small threshold scaled
/// to the name length. Returns null if nothing is close enough.
String? resolveStopName(String query, List<String> allStopNames) {
  final q = _normalizeStopText(query);
  if (q.isEmpty) return null;
  // Normalized names cached by list identity (see _nameIndexFor): the
  // old version re-normalized every name in each pass below.
  final normalized = _nameIndexFor(allStopNames).normalizedParallel;

  // 1) Exact match (case/space insensitive).
  for (var i = 0; i < allStopNames.length; i++) {
    if (normalized[i] == q) return allStopNames[i];
  }

  // 2) The query contains a full known stop name (handles fragments like
  //    "မြေနီကုန်း" embedded in a longer sentence).
  String? bestContained;
  int bestLen = 0;
  for (var i = 0; i < allStopNames.length; i++) {
    final n = normalized[i];
    if (n.isNotEmpty && n.length > bestLen && q.contains(n)) {
      bestContained = allStopNames[i];
      bestLen = n.length;
    }
  }
  if (bestContained != null) return bestContained;

  // 3) Prefix match first (shortest name wins), then substring
  //    (earliest match position, then shortest). The old scan took
  //    the first list entry that merely CONTAINED the query, so a
  //    partial name could resolve to a longer unrelated stop that
  //    happened to be listed earlier.
  String? bestPrefix;
  String? bestContains;
  var bestContainsAt = 1 << 30;
  for (var i = 0; i < allStopNames.length; i++) {
    final n = normalized[i];
    if (n.startsWith(q)) {
      if (bestPrefix == null || n.length < bestPrefix.length) {
        bestPrefix = allStopNames[i];
      }
    } else {
      final at = n.indexOf(q);
      if (at >= 0 &&
          (at < bestContainsAt ||
              (at == bestContainsAt &&
                  (bestContains == null || n.length < bestContains.length)))) {
        bestContainsAt = at;
        bestContains = allStopNames[i];
      }
    }
  }
  if (bestPrefix != null) return bestPrefix;
  if (bestContains != null) return bestContains;

  // 3b) Suffix-tolerant match: users often append (or omit) generic
  // suffixes like မှတ်တိုင် ("bus stop") that are not part of the stored
  // name. Compare with those suffixes stripped from both sides.
  String stripSuffix(String s) {
    var out = s;
    for (final suffix in const ['မှတ်တိုင်', 'ဂိတ်']) {
      if (out.endsWith(suffix) && out.length > suffix.length) {
        out = out.substring(0, out.length - suffix.length);
      }
    }
    return out;
  }

  final qStripped = stripSuffix(q);
  if (qStripped != q && qStripped.isNotEmpty) {
    for (var i = 0; i < allStopNames.length; i++) {
      final n = stripSuffix(normalized[i]);
      if (n == qStripped || n.startsWith(qStripped) || n.contains(qStripped)) {
        return allStopNames[i];
      }
    }
  }

  // 4) Fuzzy match with a length-scaled threshold. For longer names a
  // high normalized similarity (>= 0.85) is also accepted, which covers
  // multi-syllable names with two small typing slips.
  final threshold = q.length <= 4 ? 1 : (q.length <= 8 ? 2 : 3);
  String? fuzzy;
  int fuzzyDist = threshold + 1;
  String? bestSimName;
  double fuzzySim = 0;
  // Unique normalized names only: duplicates cannot change the outcome
  // (the raw list repeats each name once per serving route).
  final seen = <String>{};
  for (var i = 0; i < allStopNames.length; i++) {
    final n = normalized[i];
    if (n.isEmpty || !seen.add(n)) continue;
    final maxLen = q.length > n.length ? q.length : n.length;
    final lenDiff = (q.length - n.length).abs();
    // Edit distance is at least the length difference, so a name whose
    // length alone busts both the threshold and the 0.85 similarity
    // bar can never win — skip its Levenshtein entirely. This prunes
    // almost every name for a typical query.
    if (lenDiff > threshold && lenDiff / maxLen > 0.15) continue;
    final d = _levenshtein(q, n);
    if (d < fuzzyDist) {
      fuzzyDist = d;
      fuzzy = allStopNames[i];
    }
    if (q.length >= 6) {
      final sim = 1 - d / maxLen;
      if (sim > fuzzySim) {
        fuzzySim = sim;
        bestSimName = allStopNames[i];
      }
    }
  }
  if (fuzzyDist <= threshold) return fuzzy;
  if (fuzzySim >= 0.85) return bestSimName;
  return null;
}

/// Ranked stop-picker search over [StopOption]s.
///
/// Ranking (v3.7.2 -- the old version returned prefix hits in
/// alphabetical order and substring hits in list order, matched
/// only the Burmese name + bracket suffix, and never used the
/// English name, so partial Burmese queries surfaced wrong stops
/// first):
///   0 exact name, 1 name prefix, 2 word-start (a token of the
///   name / English name / road / township starts with the query),
///   3 name contains, 4 context (English/road/township) contains.
/// Within a tier: nearest first when [nearLat]/[nearLng] are known
/// (same-named stops), then shorter name, then display order.
/// Matching is space/ZWSP/digit/spelling-variant insensitive (see
/// [_normalizeStopText]) and a trailing မှတ်တိုင်/ဂိတ် in the query
/// is ignored. Fuzzy similarity is only a fallback when nothing
/// above matches. Display strings carry "road · township", so
/// same-named stops stay distinguishable in the results.
List<StopOption> searchStopOptions(
  String query,
  List<StopOption> options, {
  int limit = 50,
  double? nearLat,
  double? nearLng,
}) {
  var q = _normalizeStopText(query);
  // Landmark aliases (v3.7.3, from real-data probing): English
  // "mile" stops are stored as (၁၀) မိုင် / "Sal Mile"; the Dagon
  // University terminus is ရုံးရှေ့ on Dagon University road, so the
  // Burmese university name must match the English road context;
  // there is no airport stop in the data, so လေဆိပ် must return
  // the honest empty state, not fuzzy-match လေတပ်.
  q = q
      .replaceAll('ဒဂုံတက္ကသိုလ်', 'dagonuniversity')
      .replaceAll('လေဆိပ်', 'airport')
      .replaceAll('mile', 'မိုင်')
      // Township spelling variants in the bundled data itself.
      .replaceAll('mingaladon', 'mingalardon')
      .replaceAll('dagomseikkan', 'dagonseikkan');
  for (final suffix in const ['မှတ်တိုင်', 'ဂိတ်']) {
    if (q.endsWith(suffix) && q.length > suffix.length) {
      q = q.substring(0, q.length - suffix.length);
    }
  }
  if (q.isEmpty || limit <= 0) return const [];
  // Normalized fields cached by options-list identity: this runs on
  // EVERY keystroke in the stop picker, and re-normalizing thousands
  // of options per keystroke was the typing jank. The picker passes
  // the same cached list object.
  final normalized = _normalizedOptionsFor(options);

  // 3 = a whole token equals the query (township လှိုင်), 4 = a
  // token merely starts with it (လှိုင်သာယာ for query လှိုင် -- a
  // different township that must not outrank the exact one).
  int? tokenTier(String field) {
    var prefix = false;
    for (final token in field.split(RegExp(r'[·\[\]\-/(),]'))) {
      if (token == q) return 3;
      if (token.startsWith(q)) prefix = true;
    }
    return prefix ? 4 : null;
  }

  final hits = <({int tier, int at, StopOption option})>[];
  for (var i = 0; i < options.length; i++) {
    final f = normalized[i];
    final int? tier;
    var at = 0;
    if (f.raw == q) {
      tier = 0;
    } else if (f.raw.startsWith(q)) {
      tier = 1;
    } else if (f.nameEn == q || f.nameEn.startsWith(q)) {
      // English name prefix beats road/township word-start: "sule"
      // must surface ဆူးလေ… before a stop merely on Sule Pagoda Rd,
      // "kabar aye" ကမ္ဘာအေးဘုရားလမ်း before (၁၀၆) on that road.
      tier = 2;
    } else if (tokenTier(f.tokens) != null) {
      tier = tokenTier(f.tokens);
    } else if (f.raw.contains(q)) {
      tier = 5;
      at = f.raw.indexOf(q);
    } else if (f.nameEn.contains(q) ||
        f.context.contains(q) ||
        f.display.contains(q)) {
      tier = 6;
    } else {
      tier = null;
    }
    if (tier != null) hits.add((tier: tier, at: at, option: options[i]));
  }

  double distanceOf(StopOption o) =>
      (nearLat != null && nearLng != null && o.lat != null && o.lng != null)
      ? getDistance(nearLat, nearLng, o.lat!, o.lng!)
      : double.infinity;

  if (hits.isNotEmpty) {
    hits.sort((a, b) {
      if (a.tier != b.tier) return a.tier - b.tier;
      if (a.at != b.at) return a.at - b.at;
      final da = distanceOf(a.option);
      final db = distanceOf(b.option);
      if (da != db) return da.compareTo(db);
      // Context/word-start tiers (township, road, landmark): the
      // hub stop served by most lines first -- "ဒဂုံတက္ကသိုလ်"
      // surfaced ၃၅ (shortest name) over the ရုံးရှေ့ terminus.
      if (a.tier >= 3 && a.option.lines.length != b.option.lines.length) {
        return b.option.lines.length - a.option.lines.length;
      }
      final byLength = a.option.raw.length.compareTo(b.option.raw.length);
      return byLength != 0
          ? byLength
          : a.option.display.compareTo(b.option.display);
    });
    return [for (final h in hits.take(limit)) h.option];
  }

  // Fuzzy fallback: rank unique stop names by similarity, then expand
  // back to every option carrying a well-scoring name (nearest
  // first). Similarity is computed on the cached normalized forms,
  // once per unique name, with a length-ratio prune.
  final scored = <String, double>{};
  for (var i = 0; i < options.length; i++) {
    final rawName = options[i].raw;
    if (scored.containsKey(rawName)) continue;
    double similarity(String n) {
      if (n.isEmpty) return 0;
      final minLen = q.length < n.length ? q.length : n.length;
      final maxLen = q.length > n.length ? q.length : n.length;
      if (minLen / maxLen < 0.55) return 0;
      return n == q ? 1 : 1 - _levenshtein(q, n) / maxLen;
    }

    // Burmese name, English name and individual context tokens all
    // count: "dalla" must find Dala stops (township token) even
    // though no stop name resembles it.
    var best = similarity(normalized[i].raw);
    final byEn = similarity(normalized[i].nameEn);
    if (byEn > best) best = byEn;
    for (final token in normalized[i].tokens.split('·')) {
      final byToken = similarity(token);
      if (byToken > best) best = byToken;
    }
    scored[rawName] = best;
  }
  final names = scored.keys.where((n) => scored[n]! >= 0.55).toList()
    ..sort((a, b) {
      final c = scored[b]!.compareTo(scored[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  final goodNames = names.take(5).toSet();
  final fuzzy = options.where((o) => goodNames.contains(o.raw)).toList()
    ..sort((a, b) {
      final byScore = scored[b.raw]!.compareTo(scored[a.raw]!);
      if (byScore != 0) return byScore;
      final byDistance = distanceOf(a).compareTo(distanceOf(b));
      return byDistance != 0 ? byDistance : a.display.compareTo(b.display);
    });
  return fuzzy.take(limit).toList();
}

typedef _NormalizedOption = ({
  String raw,
  String display,
  String nameEn,
  String context,

  /// Every searchable field tokenized (split on spaces/separators,
  /// each token normalized, joined with '·') for word-start matches
  /// like "zay" in "Hlegu Zay" -- plain normalization strips spaces
  /// and would lose the word boundary.
  String tokens,
});

String _normalizedTokens(String value) => value
    .split(RegExp(r'[\s·\[\]\-/(),]+'))
    .where((t) => t.isNotEmpty)
    .map(_normalizeStopText)
    .join('·');

/// Burmese township names for the English township values in the
/// bundled data. Without these, typing လှိုင် / အင်းစိန် / တာမွေ
/// (township names users actually type) matched nothing in context
/// and fell through to fuzzy garbage (လှိုင် -> ဆီဆိုင်).
const Map<String, String> _townshipMmAliases = {
  'mingalardon': 'မင်္ဂလာဒုံ',
  'mingaladon': 'မင်္ဂလာဒုံ',
  'insein': 'အင်းစိန်',
  'northdagon': 'ဒဂုံမြို့သစ်မြောက်ပိုင်း မြောက်ဒဂုံ',
  'southdagon': 'ဒဂုံမြို့သစ်တောင်ပိုင်း တောင်ဒဂုံ',
  'eastdagon': 'ဒဂုံမြို့သစ်အရှေ့ပိုင်း အရှေ့ဒဂုံ',
  'thaketa': 'သာကေတ',
  'shwepyithar': 'ရွှေပြည်သာ',
  'mayangone': 'မရမ်းကုန်း',
  'hlaingtharyar': 'လှိုင်သာယာ',
  'hlaingtharya': 'လှိုင်သာယာ',
  'northokkalapa': 'မြောက်ဥက္ကလာပ',
  'southokkalapa': 'တောင်ဥက္ကလာပ',
  'thanlyin': 'သန်လျင်',
  'thingangyun': 'သင်္ဃန်းကျွန်း',
  'bahan': 'ဗဟန်း',
  'dagonseikkan': 'ဒဂုံဆိပ်ကမ်း',
  'hlaing': 'လှိုင်',
  'hmawbi': 'မှော်ဘီ',
  'htaukkyant': 'ထောက်ကြန့်',
  'mingalartaungnyunt': 'မင်္ဂလာတောင်ညွန့်',
  'mingalataungnyunt': 'မင်္ဂလာတောင်ညွန့်',
  'kyeemyindaing': 'ကြည့်မြင်တိုင်',
  'ahlone': 'အလုံ',
  'kamayut': 'ကမာရွတ်',
  'tamwe': 'တာမွေ',
  'pazundaung': 'ပုဇွန်တောင်',
  'yankin': 'ရန်ကင်း',
  'taikkyi': 'တိုက်ကြီး',
  'sanchaung': 'စမ်းချောင်း',
  'hlegu': 'လှည်းကူး',
  'kyauktada': 'ကျောက်တံတား',
  'botahtaung': 'ဗိုလ်တထောင်',
  'dawbon': 'ဒေါပုံ',
  'htantabin': 'ထန်းတပင်',
  'phaunggyi': 'ဖောင်ကြီး',
  'latha': 'လသာ',
  'dala': 'ဒလ',
  'pabedan': 'ပန်းဘဲတန်း',
  'lanmadaw': 'လမ်းမတော်',
  'kyauktan': 'ကျောက်တန်း',
  'seikkan': 'ဆိပ်ကမ်း',
  'kayan': 'ခရမ်း',
  'twante': 'တွံတေး',
  'dagon': 'ဒဂုံ',
};

List<StopOption>? _optionsIndexSource;
List<_NormalizedOption>? _normalizedOptionsCache;

List<_NormalizedOption> _normalizedOptionsFor(List<StopOption> options) {
  if (!identical(_optionsIndexSource, options) ||
      _normalizedOptionsCache == null) {
    _optionsIndexSource = options;
    _normalizedOptionsCache = [
      for (final o in options)
        (
          raw: _normalizeStopText(o.raw),
          display: _normalizeStopText(o.display),
          nameEn: _normalizeStopText(o.nameEn),
          context: _normalizeStopText(
            '${o.road} ${o.township} '
            '${_townshipMmAliases[_normalizeStopText(o.township)] ?? ''}',
          ),
          tokens: [
            _normalizedTokens(o.raw),
            _normalizedTokens(o.nameEn),
            _normalizedTokens(o.road),
            // Township as ONE token: splitting "Hlaing Tharyar"
            // made query "hlaing" an exact-token match there too.
            _normalizeStopText(o.township),
            _normalizedTokens(
              _townshipMmAliases[_normalizeStopText(o.township)] ?? '',
            ),
          ].join('·'),
        ),
    ];
  }
  return _normalizedOptionsCache!;
}

/// Converts Burmese digits (၀-၉) in [value] to Latin digits so line
/// numbers typed on a Burmese keyboard still parse.
String burmeseDigitsToLatin(String value) {
  const burmese = '၀၁၂၃၄၅၆၇၈၉';
  final out = StringBuffer();
  for (final rune in value.runes) {
    final ch = String.fromCharCode(rune);
    final idx = burmese.indexOf(ch);
    out.write(idx >= 0 ? '$idx' : ch);
  }
  return out.toString();
}

/// The public YBS line number of a route: the leading number of its id
/// ('89' for both '89' and '89 (Min Nanda Rd.)'). Null when the id does
/// not start with a number.
String? publicLineNumber(String routeId) {
  final latin = burmeseDigitsToLatin(routeId).trim();
  final match = RegExp(r'^\d+').firstMatch(latin);
  return match?.group(0);
}

/// Parses a line-number query such as '89', 'YBS 89', 'ybs-89' or '၈၉'
/// and returns the matching routes (a line can have several variants,
/// e.g. 89 Min Nanda Rd. vs 89 Myin Taw Thar Rd.). Returns an empty list
/// when [query] is not purely a line-number query.
final RegExp _linePrefix = RegExp(r'^(ybs|bus)\s*[- ]?');
final RegExp _digitsOnly = RegExp(r'^\d+$');

List<BusRoute> routesForLineQuery(String query, List<BusRoute> routes) {
  var q = burmeseDigitsToLatin(query).trim().toLowerCase();
  q = q.replaceAll(_linePrefix, '');
  if (q.isEmpty || !_digitsOnly.hasMatch(q)) return const [];
  // Compare numerically so '089' / '၀၈၉' still finds line 89.
  final wanted = int.tryParse(q);
  if (wanted == null) return const [];
  return routes
      .where((r) => int.tryParse(publicLineNumber(r.id) ?? '') == wanted)
      .toList();
}

/// Routes-tab search: filter [routes] by a free-text [query] and
/// sort favorites first, then match tier, then line number, then id
/// (deterministic for variants sharing a number).
///
/// v3.7.2: matching is space/ZWSP/digit/spelling-variant
/// insensitive like stop search (the old plain lowercase contains
/// missed "လှည်းကူး ဈေး" / "35" for "၃၅"), and a stop name matches
/// EVERY route serving that stop, not only routes whose first/last
/// stop it is -- typing a stop in the Routes tab now finds its
/// lines. Tiers: 0 line id/operator, 1 first/last stop (or its
/// English/township), 2 any other stop on the route.
///
/// The per-route normalized haystacks are identity-cached on the
/// routes/stops lists (built once, not per keystroke).
List<BusRoute> filterRoutesForQuery(
  List<BusRoute> routes,
  List<BusStop> stops,
  String query,
  Set<String> favRouteIds,
) {
  final term = _normalizeStopText(query);
  final index = _routeSearchIndexFor(routes, stops);
  int? tierOf(int i) {
    if (term.isEmpty) return 0;
    final e = index[i];
    if (e.head.contains(term)) return 0;
    if (e.ends.contains(term)) return 1;
    if (e.allStops.contains(term)) return 2;
    return null;
  }

  final matched = <({int i, int tier})>[
    for (var i = 0; i < routes.length; i++)
      if (tierOf(i) != null) (i: i, tier: tierOf(i)!),
  ];
  matched.sort((a, b) {
    final af = favRouteIds.contains(routes[a.i].id);
    final bf = favRouteIds.contains(routes[b.i].id);
    if (af != bf) return af ? -1 : 1;
    if (a.tier != b.tier) return a.tier - b.tier;
    final c = index[a.i].lineNumber.compareTo(index[b.i].lineNumber);
    return c != 0 ? c : routes[a.i].id.compareTo(routes[b.i].id);
  });
  return [for (final m in matched) routes[m.i]];
}

List<BusRoute>? _routeSearchRoutesSource;
List<BusStop>? _routeSearchStopsSource;
List<({String head, String ends, String allStops, int lineNumber})>?
_routeSearchIndexCache;

List<({String head, String ends, String allStops, int lineNumber})>
_routeSearchIndexFor(List<BusRoute> routes, List<BusStop> stops) {
  if (!identical(_routeSearchRoutesSource, routes) ||
      !identical(_routeSearchStopsSource, stops) ||
      _routeSearchIndexCache == null) {
    _routeSearchRoutesSource = routes;
    _routeSearchStopsSource = stops;
    final stopInfo = _stopByNameFor(stops);
    String norm(Iterable<String> parts) => _normalizeStopText(parts.join('\n'));
    _routeSearchIndexCache = [
      for (final r in routes)
        (
          head: norm([r.id, r.operator ?? '', r.lineName ?? '']),
          ends: norm([
            if (r.stops.isNotEmpty) r.stops.first,
            if (r.stops.isNotEmpty) r.stops.last,
            if (r.stops.isNotEmpty) stopInfo[r.stops.first]?.townshipMm ?? '',
            if (r.stops.isNotEmpty) stopInfo[r.stops.last]?.townshipMm ?? '',
            if (r.stops.isNotEmpty) stopInfo[r.stops.first]?.nameEn ?? '',
            if (r.stops.isNotEmpty) stopInfo[r.stops.last]?.nameEn ?? '',
          ]),
          // Every stop name on the route (unique), so a stop search
          // in the Routes tab finds all lines serving it.
          allStops: norm(r.stops.toSet()),
          lineNumber: int.tryParse(publicLineNumber(r.id) ?? '') ?? 999,
        ),
    ];
  }
  return _routeSearchIndexCache!;
}

/// Assumed average in-traffic city bus speed used for travel-time
/// estimates (km/h). Yangon buses average roughly 15–18 km/h in mixed
/// traffic; 16 is the middle of that range.
const double kAvgBusSpeedKmh = 16.0;

/// Minutes added per transfer (alighting, waiting for and boarding the
/// next bus) in travel-time estimates.
const int kTransferPenaltyMinutes = 5;

/// Finds the (fromIdx, toIdx) span of a leg inside an ordered stop-name
/// list: the shortest forward span from [fromStop] to [toStop], matching
/// the detail page's leg resolution for out-and-back routes.
(int, int)? _legSpan(List<String> stops, String fromStop, String toStop) {
  // O(n) single pass (was O(n^2) nested loops, inside the BFS cost
  // function): for each `toStop` occurrence the shortest span ending
  // there starts at the LATEST `fromStop` before it.
  int bestFrom = -1;
  int bestTo = -1;
  int bestLen = 1 << 30;
  int lastFrom = -1;
  for (int i = 0; i < stops.length; i++) {
    if (stops[i] == fromStop) lastFrom = i;
    if (stops[i] == toStop && lastFrom >= 0 && lastFrom < i) {
      final len = i - lastFrom;
      if (len < bestLen) {
        bestLen = len;
        bestFrom = lastFrom;
        bestTo = i;
      }
    }
  }
  if (bestFrom < 0) return null;
  return (bestFrom, bestTo);
}

/// Geographic distance actually travelled along one leg, in km: the sum
/// of the haversine distances between CONSECUTIVE stops on that leg (not
/// the straight-line endpoint distance that [calculatePathDistance]
/// reports, which understates winding routes).
// Leg-distance memo, keyed by the route OBJECT (Expando entries die
// with the route, so a data reload cannot serve stale distances; a
// reversed route is a different object with its own entry). The BFS
// cost function and the plan-sort comparator re-ask for the same legs
// thousands of times per search.
final Expando<Map<String, double>> _legDistanceCache =
    Expando<Map<String, double>>('legDistanceKm');

double _legDistanceKm(PathStep step) {
  final cache = _legDistanceCache[step.route] ??= <String, double>{};
  final key = '${step.fromStop}>${step.toStop}';
  final hit = cache[key];
  if (hit != null) return hit;
  final result = _legDistanceKmUncached(step);
  cache[key] = result;
  return result;
}

double _legDistanceKmUncached(PathStep step) {
  final detailed = step.route.stopsDetailed;
  // Shortest forward span over the detailed stops, without allocating
  // a parallel name list per call.
  int bestFrom = -1;
  int bestTo = -1;
  int bestLen = 1 << 30;
  int lastFrom = -1;
  for (int i = 0; i < detailed.length; i++) {
    final name = detailed[i].nameMm;
    if (name == step.fromStop) lastFrom = i;
    if (name == step.toStop && lastFrom >= 0 && lastFrom < i) {
      final len = i - lastFrom;
      if (len < bestLen) {
        bestLen = len;
        bestFrom = lastFrom;
        bestTo = i;
      }
    }
  }
  if (bestFrom < 0) {
    // Fall back to the endpoint distance using the first detailed
    // occurrence of each endpoint.
    BusStop? from;
    BusStop? to;
    for (final s in detailed) {
      if (from == null && s.nameMm == step.fromStop) from = s;
      if (s.nameMm == step.toStop) to = s;
    }
    if (from != null && to != null) {
      return getDistance(from.lat, from.lng, to.lat, to.lng);
    }
    return 0;
  }
  var total = 0.0;
  for (int i = bestFrom; i < bestTo; i++) {
    total += getDistance(
      detailed[i].lat,
      detailed[i].lng,
      detailed[i + 1].lat,
      detailed[i + 1].lng,
    );
  }
  return total;
}

/// Geographic distance actually travelled along a plan, in km: the sum
/// over each leg of [_legDistanceKm].
double estimatePlanDistanceKm(List<PathStep> steps) {
  var total = 0.0;
  for (final step in steps) {
    total += _legDistanceKm(step) + step.walkDistanceKm;
  }
  return total;
}

/// Travelled distance of one leg (consecutive-stop sum), for leg rows.
double legDistanceKm(PathStep step) => _legDistanceKm(step);

/// Number of stops ridden along a plan (sum of per-leg stop spans).
/// Memoised by steps-list identity: sort comparators ask repeatedly.
final Expando<int> _planStopCountCache = Expando<int>('planStopCount');

int planStopCount(List<PathStep> steps) {
  final hit = _planStopCountCache[steps];
  if (hit != null) return hit;
  var total = 0;
  for (final step in steps) {
    final span = _legSpan(step.route.stops, step.fromStop, step.toStop);
    total += span == null ? 1 : (span.$2 - span.$1);
  }
  _planStopCountCache[steps] = total;
  return total;
}

/// Estimated door-to-door travel time for a plan, in minutes.
///
/// Bus legs are estimated from travelled distance at [kAvgBusSpeedKmh].
/// Train legs use the REAL scheduled ride minutes from the bundled
/// timetable ([trainLegMinutes]) instead of a speed estimate; when the
/// schedule lookup fails (route not in the registry, e.g. a plan
/// restored from storage, or an unparseable time) that leg falls back
/// to the distance estimate — never an invented time. Transfer penalties
/// ([kTransferPenaltyMinutes] each) and walking time are added as before.
/// Falls back to [SearchResult.totalDistance] when no leg distance is
/// available at all (e.g. routes without coordinates in tests).
final Expando<int> _travelMinutesCache = Expando<int>('travelMinutes');

int estimateTravelMinutes(SearchResult result) {
  final hit = _travelMinutesCache[result];
  if (hit != null) return hit;
  final minutes = _estimateTravelMinutesUncached(result);
  _travelMinutesCache[result] = minutes;
  return minutes;
}

int _estimateTravelMinutesUncached(SearchResult result) {
  var busDistance = 0.0;
  var trainMinutes = 0;
  for (final step in result.steps) {
    final scheduled = _trainLegMinutesForStep(step);
    if (scheduled != null) {
      trainMinutes += scheduled;
    } else {
      busDistance += _legDistanceKm(step);
    }
  }
  if (busDistance <= 0 && trainMinutes == 0) {
    busDistance = result.totalDistance;
  }
  final ride = busDistance / kAvgBusSpeedKmh * 60 + trainMinutes;
  return (ride + result.transferCount * kTransferPenaltyMinutes).round() +
      planWalkMinutes(result.steps);
}

/// Scheduled minutes for a train leg, or null when this step is not a
/// train ride or its schedule cannot be resolved (caller falls back to
/// the distance estimate for that leg).
int? _trainLegMinutesForStep(PathStep step) {
  if (!step.isTrain) return null;
  final route = trainRouteById(step.route.id);
  if (route == null) return null;
  return trainLegMinutes(route, step.fromStop, step.toStop);
}

/// Recommended-plan ordering: lowest estimated door-to-door minutes
/// (which already include transfer + walking penalties), then fewest
/// transfers, fewest stops, least walking, shortest distance.
/// Previously the first BFS/SQL result was labelled recommended, so a
/// slower direct line could outrank a faster one.
int comparePlansByScore(SearchResult a, SearchResult b) {
  var c = estimateTravelMinutes(a).compareTo(estimateTravelMinutes(b));
  if (c != 0) return c;
  c = a.transferCount.compareTo(b.transferCount);
  if (c != 0) return c;
  c = planStopCount(a.steps).compareTo(planStopCount(b.steps));
  if (c != 0) return c;
  c = planWalkDistanceKm(a.steps).compareTo(planWalkDistanceKm(b.steps));
  if (c != 0) return c;
  c = a.totalDistance.compareTo(b.totalDistance);
  if (c != 0) return c;
  // Final deterministic tie-break: Dart's List.sort is NOT stable, so
  // fully-tied plans (same minutes/transfers/stops/walk/distance, e.g.
  // two lines over the same corridor) could swap order between runs
  // and flip the "recommended" card. Route-id signature is stable.
  return _planSignature(a).compareTo(_planSignature(b));
}

/// Removes duplicate plans (same routes + endpoints), keeping the
/// best-scored copy. Direction is NOT part of the signature: the same
/// line serving start->end on both its forward and return legs is one
/// plan, not two cards.
List<SearchResult> dedupePlans(List<SearchResult> results) {
  final best = <String, SearchResult>{};
  for (final r in results) {
    final key = _planSignature(r);
    final prev = best[key];
    if (prev == null || comparePlansByScore(r, prev) < 0) best[key] = r;
  }
  return best.values.toList();
}

String _planSignature(SearchResult r) => r.steps
    .map(
      (s) =>
          '${s.route.id}:${s.fromStop}>${s.toStop}'
          // Walk distance rounded to 10 m: the same plan found via a
          // marginally different representative stop still dedupes.
          '${s.hasWalkLeg ? ':W${s.walkFromStop}@${(s.walkDistanceKm * 100).round()}' : ''}',
    )
    .join('|');

/// Builds up to [maxPlans] DISTINCT alternative plans from raw BFS
/// output: duplicates (same routes + endpoints) are removed, then the
/// best plan by each ranking that adds something new is selected —
/// fewest transfers (then shortest time), fewest stops ridden, and
/// shortest estimated time — so the user sees genuinely different
/// trade-offs instead of near-identical variants. The first element is
/// the recommended plan (fewest transfers, then shortest time).
List<SearchResult> buildAlternativePlans(
  List<SearchResult> results, {
  int maxPlans = 3,
}) {
  final unique = dedupePlans(results);
  if (unique.length <= 1) return unique;
  final byScore = [...unique]..sort(comparePlansByScore);
  final picks = <SearchResult>[];
  void pick(SearchResult? candidate) {
    if (candidate == null || picks.length >= maxPlans) return;
    if (picks.any((p) => _planSignature(p) == _planSignature(candidate))) {
      return;
    }
    picks.add(candidate);
  }

  // Recommended = best score (fastest effective time).
  pick(byScore.first);
  // Then genuinely different trade-offs: fewest transfers, fewest stops.
  final byTransfers = [...unique]
    ..sort((a, b) {
      final t = a.transferCount.compareTo(b.transferCount);
      return t != 0 ? t : comparePlansByScore(a, b);
    });
  pick(byTransfers.first);
  final byStops = [...unique]
    ..sort((a, b) {
      final t = planStopCount(a.steps).compareTo(planStopCount(b.steps));
      return t != 0 ? t : comparePlansByScore(a, b);
    });
  pick(byStops.first);
  for (final r in byScore) {
    if (picks.length >= maxPlans) break;
    pick(r);
  }
  return picks;
}

String timeAgo(int? ms) {
  if (ms == null) return '';
  final diff = DateTime.now().millisecondsSinceEpoch - ms;
  final m = (diff / 60000).floor();
  if (m < 1) return 'ယခု';
  if (m < 60) return '$m မိနစ် အကြာ';
  final h = (m / 60).floor();
  if (h < 24) return '$h နာရီ အကြာ';
  final d = (h / 24).floor();
  return '$d ရက် အကြာ';
}
