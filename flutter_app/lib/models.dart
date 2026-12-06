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

  Map<String, dynamic> toJson() => {
        'id': id,
        'color': color.value,
        'operator': operator,
        'line_name': lineName,
        'qr_payment': qrPayment,
        'stops': stops,
        'stops_detailed': stopsDetailed.map((s) => s.toJson()).toList(),
      };

  factory BusRoute.fromJson(Map<String, dynamic> j) => BusRoute(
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

class PathStep {
  final String text;
  final BusRoute route;
  final int? fromStopId;
  final int? toStopId;

  const PathStep({
    required this.text,
    required this.route,
    this.fromStopId,
    this.toStopId,
  });

  Map<String, dynamic> toJson() => {
        'text': text,
        'route': route.toJson(),
        'from_stop_id': fromStopId,
        'to_stop_id': toStopId,
      };

  factory PathStep.fromJson(Map<String, dynamic> j) => PathStep(
        text: j['text']?.toString() ?? '',
        route: j['route'] is Map
            ? BusRoute.fromJson(Map<String, dynamic>.from(j['route'] as Map))
            : const BusRoute(
                id: '',
                color: Color(0x00000000),
                stops: <String>[],
                stopsDetailed: <BusStop>[],
              ),
        fromStopId: (j['from_stop_id'] as num?)?.toInt(),
        toStopId: (j['to_stop_id'] as num?)?.toInt(),
      );
}

class FavoriteTrip {
  final String name;
  final int createdAt;
  final String fromNameEn;
  final String fromNameMm;
  final double fromLat;
  final double fromLng;
  final String toNameEn;
  final String toNameMm;
  final double toLat;
  final double toLng;
  final List<PathStep> steps;
  final List<String> routeIds;

  const FavoriteTrip({
    required this.name,
    required this.createdAt,
    required this.fromNameEn,
    required this.fromNameMm,
    required this.fromLat,
    required this.fromLng,
    required this.toNameEn,
    required this.toNameMm,
    required this.toLat,
    required this.toLng,
    required this.steps,
    required this.routeIds,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'created_at': createdAt,
        'from_name_en': fromNameEn,
        'from_name_mm': fromNameMm,
        'from_lat': fromLat,
        'from_lng': fromLng,
        'to_name_en': toNameEn,
        'to_name_mm': toNameMm,
        'to_lat': toLat,
        'to_lng': toLng,
        'steps': steps.map((s) => s.toJson()).toList(),
        'route_ids': routeIds,
      };

  factory FavoriteTrip.fromJson(Map<String, dynamic> j) => FavoriteTrip(
        name: j['name']?.toString() ?? '',
        createdAt: _asInt(j['created_at']),
        fromNameEn: j['from_name_en']?.toString() ?? '',
        fromNameMm: j['from_name_mm']?.toString() ?? '',
        fromLat: (j['from_lat'] as num?)?.toDouble() ?? 0.0,
        fromLng: (j['from_lng'] as num?)?.toDouble() ?? 0.0,
        toNameEn: j['to_name_en']?.toString() ?? '',
        toNameMm: j['to_name_mm']?.toString() ?? '',
        toLat: (j['to_lat'] as num?)?.toDouble() ?? 0.0,
        toLng: (j['to_lng'] as num?)?.toDouble() ?? 0.0,
        steps: (j['steps'] as List?)
                ?.whereType<Map>()
                .map((e) => PathStep.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            <PathStep>[],
        routeIds: (j['route_ids'] as List?)
                ?.map((e) => e?.toString() ?? '')
                .where((e) => e.isNotEmpty)
                .toList() ??
            <String>[],
      );
}
