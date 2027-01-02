import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../config.dart';

/// Padding that keeps end/priority stop labels (up to ~110dp wide,
/// above their dot) inside the map when fitting a whole route.
/// The old fit used 56dp everywhere -- and the route-detail map did
/// not fit at all -- so labels at the map edge were clipped.
const EdgeInsets kMapFitPadding = EdgeInsets.fromLTRB(64, 48, 64, 36);

/// A reusable OpenStreetMap map.
///
/// Tiles: primary OSM-DE (tile.openstreetmap.de), fallback Esri World
/// Street Map. v3.7.1 used tile.openstreetmap.org only and the user's
/// phone rendered plain grey (no fallback, no error eviction, a
/// 30-day cache that could keep serving failed tiles). CARTO
/// basemaps were tested and rejected: basemaps.cartocdn.com returns
/// an identical placeholder tile for every Yangon coordinate from a
/// non-browser client. Both URLs below were verified to return real
/// Yangon tiles. Attribution is shown on every map.
class OsmMap extends StatelessWidget {
  final MapController? controller;
  final LatLng center;
  final double zoom;
  final List<Marker> markers;
  final List<Polyline> polylines;
  final void Function(TapPosition, LatLng)? onTap;
  final void Function(MapCamera, bool)? onPositionChanged;
  final bool interactive;

  /// When set (2+ points), the FIRST frame already fits these points
  /// with [kMapFitPadding], so the whole route -- labels included --
  /// is visible instead of opening centred on the first stop.
  final List<LatLng>? fitPoints;
  final double fitMaxZoom;

  const OsmMap({
    super.key,
    this.controller,
    required this.center,
    this.zoom = 13,
    this.markers = const [],
    this.polylines = const [],
    this.onTap,
    this.onPositionChanged,
    this.interactive = true,
    this.fitPoints,
    this.fitMaxZoom = 15,
  });

  // One shared tile provider for every map instance/build: creating a
  // NetworkTileProvider per build churned tile-layer state whenever a
  // parent rebuilt (e.g. live-position updates on detail pages).
  static final NetworkTileProvider _tileProvider = NetworkTileProvider(
    cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: 300 * 1024 * 1024,
      // Was 30 days: a tile that failed once (offline first run, ISP
      // hiccup) could be served stale/grey for a month. A week still
      // gives offline reuse of recently viewed areas.
      overrideFreshAge: const Duration(days: 7),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final fit = fitPoints;
    return Semantics(
      label: 'မြေပုံ',
      child: Stack(
        children: [
          FlutterMap(
            mapController: controller,
            options: MapOptions(
              initialCenter: center,
              initialZoom: zoom,
              initialCameraFit: fit != null && fit.length >= 2
                  ? CameraFit.bounds(
                      bounds: LatLngBounds.fromPoints(fit),
                      padding: kMapFitPadding,
                      maxZoom: fitMaxZoom,
                    )
                  : null,
              // Map-like pale green-grey while tiles load / if they
              // fail -- never the default flat grey.
              backgroundColor: const Color(0xFFE9EFEA),
              onTap: onTap,
              onPositionChanged: onPositionChanged,
              interactionOptions: InteractionOptions(
                flags: interactive ? InteractiveFlag.all : InteractiveFlag.none,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: AppConfig.osmTileUrl,
                fallbackUrl: AppConfig.osmFallbackTileUrl,
                userAgentPackageName: AppConfig.osmUserAgent,
                maxNativeZoom: 19,
                tileProvider: _tileProvider,
                // Failed tiles are evicted instead of sticking as
                // grey squares for the rest of the session.
                evictErrorTileStrategy:
                    EvictErrorTileStrategy.notVisibleRespectMargin,
                tileBuilder: (context, tileWidget, tile) => DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Color(0xFFE9EFEA),
                    border: Border.fromBorderSide(
                      BorderSide(color: Color(0xFFDCE5DC), width: 0.5),
                    ),
                  ),
                  child: tileWidget,
                ),
              ),
              if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
              if (markers.isNotEmpty)
                // Counter-rotate markers: when the user pinch-rotates the
                // map, stop labels must stay horizontal, not diagonal.
                MarkerLayer(markers: markers, rotate: true),
            ],
          ),
          const Positioned(
            left: 6,
            bottom: 4,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xB3FFFFFF),
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  child: Text(
                    '© OpenStreetMap contributors · Esri',
                    style: TextStyle(fontSize: 9, color: Color(0xFF43566B)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Split a route's raw stop sequence into drawable polyline segments.
///
/// The sequence must be the RAW order (out leg + return leg), never a
/// name-deduplicated list: dedupe appends return-only stops after the
/// terminus, which drew a 17 km (YBS 30) / 39 km (YBS 1) straight
/// diagonal across the map. Segments break where consecutive stops
/// are more than [maxGapKm] apart (data jumps / branch changes), and
/// the line is never closed last->first. 4 km (not 2.5) because the
/// bundled data has ~70 genuine rural segments of 2.5-3.6 km that
/// must stay drawn; the diagonals this guards against are 9 km+.
List<List<LatLng>> routePolylineSegments(
  List<LatLng> points, {
  double maxGapKm = 4.0,
}) {
  const distance = Distance();
  final segments = <List<LatLng>>[];
  var current = <LatLng>[];
  for (final point in points) {
    if (current.isNotEmpty) {
      final gapKm = distance.as(LengthUnit.Kilometer, current.last, point);
      if (gapKm < 0.005) continue; // consecutive duplicate coordinate
      if (gapKm > maxGapKm) {
        if (current.length >= 2) segments.add(current);
        current = <LatLng>[];
      }
    }
    current.add(point);
  }
  if (current.length >= 2) segments.add(current);
  return segments;
}

/// [routePolylineSegments] as flutter_map [Polyline]s.
List<Polyline> routePolylines(
  List<LatLng> points, {
  required Color color,
  double strokeWidth = 4,
  double maxGapKm = 4.0,
}) => [
  for (final segment in routePolylineSegments(points, maxGapKm: maxGapKm))
    Polyline(points: segment, color: color, strokeWidth: strokeWidth),
];

/// Index of the turnaround terminus in a raw out-and-back stop
/// sequence: the stop farthest from the first stop. For YBS 1 that
/// is ဇဝန, for YBS 30 သစ်တော (next to သခင်မြပန်းခြံ terminus) --
/// NOT the last name-unique stop, which is a return-leg stop back
/// near the start (၃၅ for YBS 30) and made the stats row and end
/// label overlap the start. Pure function -- unit-tested.
int turnaroundIndex(List<LatLng> points) {
  if (points.isEmpty) return -1;
  const distance = Distance();
  var best = 0;
  var bestKm = -1.0;
  for (var i = 0; i < points.length; i++) {
    final km = distance.as(LengthUnit.Kilometer, points.first, points[i]);
    if (km > bestKm) {
      bestKm = km;
      best = i;
    }
  }
  return best;
}

/// Which side of the dot the name label sits on.
enum LabelSide { above, below, left, right }

/// Decide label sides (and hide colliding labels) for [labelled]
/// indices of [points] as seen inside [bounds] (the visible camera
/// bounds, or the route bounds before the first camera callback).
///
/// - Labels near the west/east edge flip to the inward side, labels
///   near the north edge go below the dot: no edge clipping.
/// - Priority indices (ends / current / selected) are placed first
///   and never hidden; a lower-priority label whose dot sits within
///   roughly one label box of an already-placed label is hidden
///   (its dot stays). This stops start/end labels overlapping when
///   a loop route's ends are close together.
/// Pure function -- unit-tested.
Map<int, LabelSide> mapLabelPlacements({
  required List<LatLng> points,
  required Set<int> labelled,
  required LatLngBounds bounds,
  Set<int> priority = const {},
}) {
  final width = math.max(bounds.east - bounds.west, 1e-9);
  final height = math.max(bounds.north - bounds.south, 1e-9);
  // A label box is ~110dp wide / ~30dp tall on a ~390x300dp map.
  const minDx = 0.24;
  const minDy = 0.11;

  final ordered = labelled.where((i) => i >= 0 && i < points.length).toList()
    ..sort((a, b) {
      final pa = priority.contains(a) ? 0 : 1;
      final pb = priority.contains(b) ? 0 : 1;
      return pa != pb ? pa - pb : a - b;
    });

  final placed = <int, LabelSide>{};
  final placedAt = <(double, double)>[];
  var alternate = false;
  for (final i in ordered) {
    final p = points[i];
    final fx = (p.longitude - bounds.west) / width;
    final fy = (p.latitude - bounds.south) / height; // 1 = north edge
    final isPriority = priority.contains(i);
    if (!isPriority &&
        placedAt.any(
          (q) => (q.$1 - fx).abs() < minDx && (q.$2 - fy).abs() < minDy,
        )) {
      continue; // would overlap an already-placed label: dot only
    }
    final LabelSide side;
    if (fx < 0.16) {
      side = LabelSide.right;
    } else if (fx > 0.84) {
      side = LabelSide.left;
    } else if (fy > 0.86) {
      side = LabelSide.below;
    } else if (isPriority) {
      side = LabelSide.above;
    } else {
      alternate = !alternate;
      side = alternate ? LabelSide.right : LabelSide.left;
    }
    placed[i] = side;
    placedAt.add((fx, fy));
  }
  return placed;
}

Marker dotMarker(
  LatLng point, {
  required Color color,
  double size = 16,
  Color border = Colors.white,
  Widget? child,
  String? label,
  String? subtitle,
  LabelSide labelSide = LabelSide.above,
  bool labelBold = false,
}) {
  final markerChild =
      child ??
      Container(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: border, width: 2),
        ),
      );

  if (label == null || label.isEmpty) {
    return Marker(point: point, width: size, height: size, child: markerChild);
  }

  // Approved label style: white pill, hairline border, soft shadow,
  // emerald accent bar for end/priority labels, one line + ellipsis
  // so a long Burmese name can never widen into its neighbour.
  final labelBox = Container(
    constraints: const BoxConstraints(maxWidth: 112),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.95),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: AppColors.border),
      boxShadow: [
        BoxShadow(
          color: AppColors.primary.withValues(alpha: 0.15),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (labelBold) ...[
          Container(
            width: 3,
            height: 14,
            decoration: BoxDecoration(
              color: AppColors.brand,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: labelBold ? 11.5 : 10.5,
                  height: 1.25,
                  fontWeight: labelBold ? FontWeight.w800 : FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w400,
                    color: AppColors.slate600,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
  final dot = SizedBox(width: size, height: size, child: markerChild);

  if (labelSide == LabelSide.above || labelSide == LabelSide.below) {
    final above = labelSide == LabelSide.above;
    return Marker(
      point: point,
      width: size + 120,
      height: size + 56,
      child: Stack(
        alignment: above ? Alignment.bottomCenter : Alignment.topCenter,
        children: [
          Positioned(
            bottom: above ? 0 : null,
            top: above ? null : 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: above
                  ? [labelBox, const SizedBox(height: 4), dot]
                  : [dot, const SizedBox(height: 4), labelBox],
            ),
          ),
        ],
      ),
    );
  }

  // Side labels: the marker box is wide, with the dot pinned to the centre
  // so the label extends to one side of the route line only.
  final onLeft = labelSide == LabelSide.left;
  return Marker(
    point: point,
    width: 260,
    height: 44,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          left: onLeft ? null : 136,
          right: onLeft ? 136 : null,
          child: labelBox,
        ),
        dot,
      ],
    ),
  );
}

/// Which stop indices get a name label at [zoom], for a route/plan with
/// [count] stops. Labelling every stop of a 116-stop route produced an
/// unreadable diagonal pile of overlapping labels; instead only the
/// ends and [priority] indices (current/next/selected) are labelled at
/// low zoom, with denser labels as the user zooms in. The result is
/// capped so labels keep a minimum index spacing (collision avoidance
/// by construction). Pure function -- unit-tested.
Set<int> mapLabelIndices({
  required int count,
  required double zoom,
  Set<int> priority = const {},

  /// Indices treated as the route ends. Defaults to first/last, but
  /// the route-detail list is name-deduplicated, so its last entry is
  /// a return-leg stop near the start -- callers pass the real
  /// turnaround terminus index here instead.
  Set<int>? ends,
}) {
  if (count <= 0) return const {};
  final endSet = ends ?? {0, count - 1};
  final labelled = <int>{
    for (final i in endSet)
      if (i >= 0 && i < count) i,
    for (final i in priority)
      if (i >= 0 && i < count) i,
  };
  // Minimum index gap between non-priority labels at this zoom.
  final gap = zoom >= 17
      ? 1
      : zoom >= 16
      ? 2
      : zoom >= 15
      ? 3
      : zoom >= 14
      ? 6
      : zoom >= 13
      ? 12
      : 1 << 30; // below 13: ends + priority only
  if (gap < count) {
    var last = -gap;
    for (var i = 0; i < count; i++) {
      if (labelled.contains(i)) {
        last = i;
        continue;
      }
      if (i - last >= gap && count - 1 - i >= gap ~/ 2) {
        labelled.add(i);
        last = i;
      }
    }
  }
  return labelled;
}

/// Compact live-position marker: small blue disc with the label BELOW
/// it. The old 48dp disc + centred label covered the boarding-stop
/// label it sat on top of.
Marker livePositionMarker(LatLng point) {
  return Marker(
    point: point,
    width: 84,
    height: 62,
    alignment: Alignment.topCenter,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.blue,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: const Icon(
            Icons.directions_car,
            size: 20,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: AppColors.blue,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'မိမိ နေရာ',
            maxLines: 1,
            style: TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}
