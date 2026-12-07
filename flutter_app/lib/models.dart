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
    stops: (j['stops'] as List?)
            ?.map((e) => e?.toString() ?? '')
            .where((e) => e.isNotEmpty)
            .toList() ??
        <String>[],
    stopsDetailed: (j['stops_detailed'] as List?)
            ?.whereType<Map>()
            .map((e) => BusStop.fromJson(Map<String, dynamic>.from(e)))
            .toList() ??
        <BusStop>[],
  );
}

/// A single leg of a route plan.
class PathStep {
  final BusRoute route;
  final String fromStop;
  final String toStop;
  final bool isReturn;

  const PathStep({
    required this.route,
    required this.fromStop,
    required this.toStop,
    this.isReturn = false,
  });

  Map<String, dynamic> toJson() => {
    'route': route.toJson(),
    'from_stop': fromStop,
    'to_stop': toStop,
    'is_return': isReturn,
  };

  factory PathStep.fromJson(Map<String, dynamic> j) => PathStep(
    // Null-safe (previously hard casts): a corrupt/old favorite entry with
    // a missing route falls back to an empty route instead of throwing.
    route: j['route'] is Map
        ? BusRoute.fromJson(Map<String, dynamic>.from(j['route'] as Map))
        : const BusRoute(
            id: '',
            color: Color(0x00000000),
            stops: <String>[],
            stopsDetailed: <BusStop>[],
          ),
    fromStop: j['from_stop']?.toString() ?? '',
    toStop: j['to_stop']?.toString() ?? '',
    isReturn: j['is_return'] == true,
  );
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

  const StopOption({required this.raw, required this.display, this.id});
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
    steps: (j['steps'] as List?)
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

  const ChatMessage({
    required this.role,
    required this.content,
    this.results,
    this.choices,
    this.choiceRole,
    this.startName,
    this.endName,
  });
}
