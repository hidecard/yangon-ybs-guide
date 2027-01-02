import 'package:flutter/material.dart';

/// Tolerant numeric parsing for persisted JSON: a value stored as a String
/// (or missing/mistyped) must not throw a cast error during deserialization.
int _asInt(Object? v) =>
    v is num ? v.toInt() : (v is String ? int.tryParse(v) ?? 0 : 0);

double _asDouble(Object? v) =>
    v is num ? v.toDouble() : (v is String ? double.tryParse(v) ?? 0.0 : 0.0);

class BusStop {
  final int id;
  final double lat;
  final double lng;
  final String nameEn;
  final String nameMm;
  final String roadEn;
  final String roadMm;
  final String townshipEn;
  final String townshipMm;

  const BusStop({
    required this.id,
    required this.lat,
    required this.lng,
    required this.nameEn,
    required this.nameMm,
    required this.roadEn,
    required this.roadMm,
    required this.townshipEn,
    required this.townshipMm,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'lat': lat,
    'lng': lng,
    'name_en': nameEn,
    'name_mm': nameMm,
    'road_en': roadEn,
    'road_mm': roadMm,
    'township_en': townshipEn,
    'township_mm': townshipMm,
  };

  factory BusStop.fromJson(Map<String, dynamic> j) => BusStop(
    // Null-safe parsing (previously hard casts): an old/partial cache entry
    // with a missing or mistyped field falls back to a default instead of
    // throwing and crashing deserialization.
    id: _asInt(j['id']),
    lat: _asDouble(j['lat']),
    lng: _asDouble(j['lng']),
    nameEn: j['name_en']?.toString() ?? '',
    nameMm: j['name_mm']?.toString() ?? '',
    roadEn: j['road_en']?.toString() ?? '',
    roadMm: j['road_mm']?.toString() ?? '',
    townshipEn: j['township_en']?.toString() ?? '',
    townshipMm: j['township_mm']?.toString() ?? '',
  );
}

/// Ordered stop on a specific route (with coordinates).
typedef BusStopDetailed = BusStop;

class BusRoute {
  final String id;
  final Color color;
  final String? operator;
  final String? lineName;
  final String? qrPayment;
  final List<String> stops; // name_mm list
  final List<BusStop> stopsDetailed;

  const BusRoute({
    required this.id,
    required this.color,
    this.operator,
    this.lineName,
    this.qrPayment,
    required this.stops,
    required this.stopsDetailed,
  });

  String get displayName {
    final name = lineName?.trim();
    return name == null || name.isEmpty ? 'YBS $id' : name;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'color': color.toARGB32(),
    'operator': operator,
    'line_name': lineName,
    'qr_payment': qrPayment,
    'stops': stops,
    'stops_detailed': stopsDetailed.map((s) => s.toJson()).toList(),
  };

  factory BusRoute.fromJson(Map<String, dynamic> j) => BusRoute(
    // Null-safe parsing (previously hard casts): missing/mistyped fields
    // in an old/partial cache fall back to defaults, and malformed entries
    // inside stops_detailed are skipped instead of crashing the whole load.
    id: j['id']?.toString() ?? '',
    color: Color(_asInt(j['color'])),
    operator: j['operator']?.toString(),
    lineName: j['line_name']?.toString(),
    qrPayment: j['qr_payment']?.toString(),
    stops:
        (j['stops'] as List?)
            ?.map((e) => e?.toString() ?? '')
            .where((e) => e.isNotEmpty)
            .toList() ??
        <String>[],
    stopsDetailed:
        (j['stops_detailed'] as List?)
            ?.whereType<Map>()
            .map((e) => BusStop.fromJson(Map<String, dynamic>.from(e)))
            .toList() ??
        <BusStop>[],
  );
}

/// Prefix marking a synthetic train route id (`train:<slug>`), built by
/// [trainRouteAsBusRoute] in data/combined_routes.dart. Check with
/// [isTrainRouteId], never with an inline string comparison, so the rule
/// lives in exactly one place.
const String kTrainRouteIdPrefix = 'train:';

/// Whether [id] is a synthetic train route id (`train:<slug>`).
bool isTrainRouteId(String id) => id.startsWith(kTrainRouteIdPrefix);

/// A route with its stop order reversed (used for return-trip searches).
/// Train routes are never reversed — see `reversedRoutesForSearch` in
/// data/combined_routes.dart — so this stays a plain model transform.
BusRoute reversedBusRoute(BusRoute route) => BusRoute(
  id: route.id,
  color: route.color,
  operator: route.operator,
  lineName: route.lineName,
  qrPayment: route.qrPayment,
  stops: route.stops.reversed.toList(growable: false),
  stopsDetailed: route.stopsDetailed.reversed.toList(growable: false),
);

/// Assumed walking speed (km/h) for walking-transfer legs — a normal
/// adult walking pace. Kept in models.dart because [PathStep] exposes
/// walking minutes and route_finder.dart already depends on this file.
const double kWalkSpeedKmh = 5.0;

/// A single leg of a route plan.
///
/// A leg is always a RIDE on [route] from [fromStop] to [toStop]. A
/// WALKING transfer that precedes the ride is carried on the ride step
/// itself: when [walkDistanceKm] > 0 the traveller first alights at
/// [walkFromStop] and walks [walkDistanceKm] to [fromStop] before
/// boarding. Keeping the walk attached to the following ride (instead of
/// a separate step) preserves the invariant every plan consumer relies
/// on — `steps` are exactly the rides, so `steps.length - 1` is the
/// transfer count and every step has a real route for maps/tracking.
class PathStep {
  final BusRoute route;
  final String fromStop;
  final String toStop;
  final bool isReturn;

  /// Whether this ride is on a train (synthetic `train:<slug>` route).
  /// Defaults to false; [fromJson] also derives it from the route id so
  /// trips saved before this field existed still read correctly.
  final bool isTrain;

  /// Stop where the traveller got off before walking to [fromStop];
  /// null when this ride is boarded at the same stop the previous ride
  /// ended at (or at the trip origin).
  final String? walkFromStop;

  /// Length of the walking leg before this ride, in km (0 = no walk).
  final double walkDistanceKm;

  const PathStep({
    required this.route,
    required this.fromStop,
    required this.toStop,
    this.isReturn = false,
    this.isTrain = false,
    this.walkFromStop,
    this.walkDistanceKm = 0,
  });

  /// Whether this ride is preceded by a walking transfer.
  bool get hasWalkLeg => walkDistanceKm > 0;

  /// Walking time of the pre-ride walk, in minutes at [kWalkSpeedKmh].
  int get walkMinutes =>
      hasWalkLeg ? (walkDistanceKm / kWalkSpeedKmh * 60).ceil() : 0;

  Map<String, dynamic> toJson() => {
    'route': route.toJson(),
    'from_stop': fromStop,
    'to_stop': toStop,
    'is_return': isReturn,
    if (isTrain) 'is_train': true,
    if (walkFromStop != null) 'walk_from_stop': walkFromStop,
    if (walkDistanceKm > 0) 'walk_distance_km': walkDistanceKm,
  };

  factory PathStep.fromJson(Map<String, dynamic> j) {
    final route = j['route'] is Map
        ? BusRoute.fromJson(Map<String, dynamic>.from(j['route'] as Map))
        : const BusRoute(
            id: '',
            color: Color(0x00000000),
            stops: <String>[],
            stopsDetailed: <BusStop>[],
          );
    return PathStep(
      // Null-safe (previously hard casts): a corrupt/old favorite entry with
      // a missing route falls back to an empty route instead of throwing.
      route: route,
      fromStop: j['from_stop']?.toString() ?? '',
      toStop: j['to_stop']?.toString() ?? '',
      isReturn: j['is_return'] == true,
      // Old saved trips have no 'is_train' field: derive it from the
      // route id so a saved train leg still renders as a train.
      isTrain: j['is_train'] == true || isTrainRouteId(route.id),
      walkFromStop: j['walk_from_stop']?.toString(),
      walkDistanceKm: _asDouble(j['walk_distance_km']),
    );
  }
}

class SearchResult {
  final List<PathStep> steps;
  final int transferCount;
  final double totalDistance;

  const SearchResult({
    required this.steps,
    required this.transferCount,
    required this.totalDistance,
  });
}

class StopOption {
  final String raw;
  final String display;
  final int? id;

  /// Search context (v3.7.2): English name / road / township are
  /// searchable even though the field shows the Burmese name, and
  /// [lat]/[lng] let search rank the nearest same-named stop first
  /// when the user's location (or the other trip end) is known.
  final String nameEn;
  final String road;
  final String township;
  final double? lat;
  final double? lng;

  /// Base line numbers serving this stop (v3.7.3 picker: a result
  /// must show which buses stop there, like every YBS reference app,
  /// not just a name). Sorted numerically, duplicates removed.
  final List<String> lines;

  const StopOption({
    required this.raw,
    required this.display,
    this.id,
    this.nameEn = '',
    this.road = '',
    this.township = '',
    this.lat,
    this.lng,
    this.lines = const [],
  });

  /// "road · township" line shown under the name in search results
  /// so same-named stops in different areas stay distinguishable.
  String get subtitle {
    final parts = <String>[
      if (road.isNotEmpty) road,
      if (township.isNotEmpty && township != road) township,
    ];
    return parts.join(' · ');
  }
}

class FavoriteTrip {
  final String id;
  final List<PathStep> steps;
  final int createdAt;

  /// Optional user-given label (rename in Favorites). Null/empty means the
  /// UI falls back to the "from → to" summary derived from [steps].
  final String? name;

  const FavoriteTrip({
    required this.id,
    required this.steps,
    required this.createdAt,
    this.name,
  });

  FavoriteTrip copyWith({String? name}) => FavoriteTrip(
    id: id,
    steps: steps,
    createdAt: createdAt,
    name: name ?? this.name,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'steps': steps.map((s) => s.toJson()).toList(),
    'created_at': createdAt,
    if (name != null && name!.isNotEmpty) 'name': name,
  };

  factory FavoriteTrip.fromJson(Map<String, dynamic> j) => FavoriteTrip(
    // Null-safe (previously hard casts): malformed steps are skipped
    // instead of failing the whole favorites list load.
    id: j['id']?.toString() ?? '',
    steps:
        (j['steps'] as List?)
            ?.whereType<Map>()
            .map((e) => PathStep.fromJson(Map<String, dynamic>.from(e)))
            .toList() ??
        <PathStep>[],
    createdAt: _asInt(j['created_at']),
    name: j['name']?.toString(),
  );
}

class ChatMessage {
  final String role; // 'user' | 'assistant'
  final String content;
  final List<SearchResult>? results;

  /// When non-null, this message asks the user to pick one of several
  /// same-named stops (disambiguation). [choiceRole] is 'start' or 'end' —
  /// the trip endpoint the choice resolves.
  final List<BusStop>? choices;
  final String? choiceRole;

  /// Endpoint names of the route answer carried by [results]; used by the
  /// quick actions under the answer (reverse / detail / favorite).
  final String? startName;
  final String? endName;

  /// The single plan chosen for this route answer (after any user intent
  /// such as fastest / direct / cheapest is applied). Rendered as a rich
  /// card with a mini timeline in the chat. Null for plain-text messages
  /// and for messages written before this field existed, which render
  /// exactly as before.
  final SearchResult? plan;

  const ChatMessage({
    required this.role,
    required this.content,
    this.results,
    this.choices,
    this.choiceRole,
    this.startName,
    this.endName,
    this.plan,
  });
}
