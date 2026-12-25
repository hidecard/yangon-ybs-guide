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
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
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
  // Fallback for routes without detailed stop coordinates.
  final byName = <String, BusStop>{};
  for (final stop in allStops) {
    byName.putIfAbsent(stop.nameMm, () => stop);
  }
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
  final km = planWalkDistanceKm(steps);
  return km <= 0 ? 0 : (km / kWalkSpeedKmh * 60).ceil();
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
  final stopMap = <String, BusStop>{};
  for (final s in allStops) {
    stopMap[s.nameMm] = s;
  }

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
    for (final stopName in r.stops) {
      routesByStop.putIfAbsent(stopName, () => []).add(r);
    }
  }

  final queue = ListQueue<_QueueItem>()
    ..add(_QueueItem(currentStop: start, path: [], usedRouteIds: {}));
  // The trip may also START with a short walk: board the first bus at a
  // stop within walking distance of the origin stop instead of only at
  // the origin stop itself.
  for (final w in walkNeighbours[start] ?? const <({String name, double km})>[]) {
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
    final key =
        '$currentStop|${item.usedRouteIds.join(',')}|${item.pendingWalkFrom ?? ''}';
    final c = costOf(item.path) + (item.pendingWalkKm * 1000).round();
    final prev = bestCost[key];
    if (prev != null && prev <= c) continue;
    bestCost[key] = c;

    // Walking transfer: from the stop we just alighted at, walk to a
    // nearby DIFFERENT stop and board there. The walk is not a step yet —
    // it is attached to the next ride step when that ride is boarded
    // (see PathStep.walkFromStop). One walk per boarding, and only while
    // another boarding is still allowed, so the search stays bounded.
    if (item.pendingWalkFrom == null && item.path.length <= maxTransfers) {
      for (final w
          in walkNeighbours[currentStop] ??
              const <({String name, double km})>[]) {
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
          continue;
        }

        if (item.path.length <= maxTransfers) {
          // Visit EVERY downstream stop on the route (no step skipping),
          // so no valid transfer point is missed.
          for (int i = pos + 1; i < route.stops.length; i++) {
            final nextStop = route.stops[i];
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
    if (finalResults.length >= 10) break;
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
) => compute(
  _performBFSEntry,
  (start: start, end: end, routes: routes, stops: stops),
);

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
List<StopOption> buildDisambiguatedStops(List<BusStop> stops) {
  final seen = <String>{};
  final options = <StopOption>[];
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
    seen.add(key);
    options.add(
      StopOption(
        raw: stop.nameMm,
        display: suffix.isNotEmpty ? '${stop.nameMm} [$suffix]' : stop.nameMm,
        id: stop.id,
      ),
    );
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
  final hasDuplicates = allStops.any(
    (s) => s.nameMm == stop.nameMm && s.id != stop.id,
  );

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

/// Local NLP: extract start/end stop names from Burmese text.
/// Mirrors extractStopsFromText in App.tsx.
Map<String, String?>? extractStopsFromText(
  String text,
  List<String> allStopNames,
) {
  final normalized = text.trim();
  final sorted = [...allStopNames]
    ..sort((a, b) => b.length.compareTo(a.length));

  final found = <_FoundStop>[];
  for (final name in sorted) {
    if (normalized.contains(name)) {
      final index = normalized.indexOf(name);
      final overlapping = found.any(
        (s) =>
            (index >= s.index && index < s.index + s.name.length) ||
            (index + name.length > s.index &&
                index + name.length <= s.index + s.name.length),
      );
      if (!overlapping && !found.any((s) => s.name == name)) {
        found.add(_FoundStop(name, index));
      }
    }
  }

  found.sort((a, b) => a.index.compareTo(b.index));
  if (found.isEmpty) return null;

  String? start;
  String? end;
  const toKeywords = ['ကို', 'သို့', 'သွားချင်တာ'];

  if (found.length >= 2) {
    // Burmese particles decide roles, not word order: "Y ကို X ကနေ"
    // (destination first) must not swap the trip. A stop followed by
    // ကနေ/မှ is the origin; followed by ကို/သို့ is the destination.
    String afterOf(_FoundStop f) =>
        normalized.substring(f.index + f.name.length);
    bool isOrigin(_FoundStop f) =>
        afterOf(f).trimLeft().startsWith('ကနေ') ||
        afterOf(f).trimLeft().startsWith('မှ');
    bool isDest(_FoundStop f) =>
        afterOf(f).trimLeft().startsWith('ကို') ||
        afterOf(f).trimLeft().startsWith('သို့');
    final origins = found.where(isOrigin).toList();
    final dests = found.where(isDest).toList();
    if (origins.isNotEmpty && dests.isNotEmpty &&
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
    final after = normalized.substring(found[0].index + found[0].name.length);
    final isDest = toKeywords.any((k) => after.contains(k));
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
  _FoundStop(this.name, this.index);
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
String _normalizeStopText(String value) {
  var s = value.trim().toLowerCase();
  s = s
      .replaceAll('\u200B', '')
      .replaceAll('\u200C', '')
      .replaceAll('\u200D', '')
      .replaceAll(RegExp(r'\s+'), '');
  s = s.replaceAll('\u1009', '\u1025');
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

  // 1) Exact match (case/space insensitive).
  for (final name in allStopNames) {
    if (_normalizeStopText(name) == q) return name;
  }

  // 2) The query contains a full known stop name (handles fragments like
  //    "မြေနီကုန်း" embedded in a longer sentence).
  String? bestContained;
  int bestLen = 0;
  for (final name in allStopNames) {
    final normalizedName = _normalizeStopText(name);
    if (q.contains(normalizedName) && normalizedName.length > bestLen) {
      bestContained = name;
      bestLen = normalizedName.length;
    }
  }
  if (bestContained != null) return bestContained;

  // 3) Prefix / substring match.
  for (final name in allStopNames) {
    final normalizedName = _normalizeStopText(name);
    if (normalizedName.startsWith(q) || normalizedName.contains(q)) {
      return name;
    }
  }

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
    for (final name in allStopNames) {
      final normalizedName = stripSuffix(_normalizeStopText(name));
      if (normalizedName == qStripped ||
          normalizedName.startsWith(qStripped) ||
          normalizedName.contains(qStripped)) {
        return name;
      }
    }
  }

  // 4) Fuzzy match with a length-scaled threshold. For longer names a
  // high normalized similarity (>= 0.85) is also accepted, which covers
  // multi-syllable names with two small typing slips.
  final threshold = q.length <= 4 ? 1 : (q.length <= 8 ? 2 : 3);
  String? fuzzy;
  int fuzzyDist = threshold + 1;
  double fuzzySim = 0;
  for (final name in allStopNames) {
    final normalizedName = _normalizeStopText(name);
    final d = _levenshtein(q, normalizedName);
    if (d < fuzzyDist) {
      fuzzyDist = d;
      fuzzy = name;
    }
    if (q.length >= 6) {
      final maxLen = q.length > normalizedName.length
          ? q.length
          : normalizedName.length;
      final sim = maxLen == 0 ? 0.0 : 1 - d / maxLen;
      if (sim > fuzzySim) fuzzySim = sim;
    }
  }
  if (fuzzyDist <= threshold) return fuzzy;
  if (fuzzySim >= 0.85) {
    // Re-run for the most similar name (the loop above tracked only the
    // best distance, which is the same ordering for equal lengths but
    // not always for mixed lengths).
    String? best;
    var bestSim = 0.0;
    for (final name in allStopNames) {
      final sim = stopNameSimilarity(q, name);
      if (sim > bestSim) {
        bestSim = sim;
        best = name;
      }
    }
    return best;
  }
  return null;
}

/// Ranked stop-picker search over [StopOption]s: exact / prefix matches
/// first, then normalized substring matches, then fuzzy matches by
/// similarity — so a near-miss Burmese spelling still surfaces the
/// intended stop instead of an empty dropdown. Display strings already
/// carry the road · township context (see [buildDisambiguatedStops]), so
/// same-named stops stay distinguishable in the results.
List<StopOption> searchStopOptions(
  String query,
  List<StopOption> options, {
  int limit = 50,
}) {
  final q = _normalizeStopText(query);
  if (q.isEmpty) return const [];
  final exact = <StopOption>[];
  final contains = <StopOption>[];
  for (final o in options) {
    final raw = _normalizeStopText(o.raw);
    final display = _normalizeStopText(o.display);
    if (raw.startsWith(q) || display.startsWith(q)) {
      exact.add(o);
    } else if (raw.contains(q) || display.contains(q)) {
      contains.add(o);
    }
  }
  final out = <StopOption>[...exact, ...contains];
  if (out.isNotEmpty) return out.take(limit).toList();

  // Fuzzy fallback: rank unique stop names by similarity, then expand
  // back to every option carrying a well-scoring name.
  final scored = <String, double>{};
  for (final o in options) {
    scored[o.raw] = stopNameSimilarity(query, o.raw);
  }
  final names = scored.keys.where((n) => scored[n]! >= 0.55).toList()
    ..sort((a, b) => scored[b]!.compareTo(scored[a]!));
  final goodNames = names.take(5).toSet();
  return options
      .where((o) => goodNames.contains(o.raw))
      .take(limit)
      .toList();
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
List<BusRoute> routesForLineQuery(String query, List<BusRoute> routes) {
  var q = burmeseDigitsToLatin(query).trim().toLowerCase();
  q = q.replaceAll(RegExp(r'^(ybs|bus)\s*[- ]?'), '');
  if (q.isEmpty || !RegExp(r'^\d+$').hasMatch(q)) return const [];
  return routes.where((r) => publicLineNumber(r.id) == q).toList();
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
  int bestFrom = -1;
  int bestTo = -1;
  int bestLen = 1 << 30;
  for (int f = 0; f < stops.length; f++) {
    if (stops[f] != fromStop) continue;
    for (int t = f + 1; t < stops.length; t++) {
      if (stops[t] == toStop && (t - f) < bestLen) {
        bestLen = t - f;
        bestFrom = f;
        bestTo = t;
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
double _legDistanceKm(PathStep step) {
  final detailed = step.route.stopsDetailed;
  final span = _legSpan(
    detailed.map((s) => s.nameMm).toList(),
    step.fromStop,
    step.toStop,
  );
  if (span == null) {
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
  for (int i = span.$1; i < span.$2; i++) {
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
int planStopCount(List<PathStep> steps) {
  var total = 0;
  for (final step in steps) {
    final span = _legSpan(step.route.stops, step.fromStop, step.toStop);
    total += span == null ? 1 : (span.$2 - span.$1);
  }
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
int estimateTravelMinutes(SearchResult result) {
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
  return a.totalDistance.compareTo(b.totalDistance);
}

/// Removes duplicate plans (same routes + endpoints + direction).
List<SearchResult> dedupePlans(List<SearchResult> results) {
  final seen = <String>{};
  return [for (final r in results) if (seen.add(_planSignature(r))) r];
}

String _planSignature(SearchResult r) => r.steps
    .map(
      (s) =>
          '${s.route.id}:${s.fromStop}>${s.toStop}${s.isReturn ? ':R' : ''}'
          '${s.hasWalkLeg ? ':W${s.walkFromStop}@${s.walkDistanceKm}' : ''}',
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
