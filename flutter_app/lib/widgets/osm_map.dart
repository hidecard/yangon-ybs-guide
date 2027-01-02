import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../config.dart';

/// A reusable OpenStreetMap map (matches web Leaflet tiles).
class OsmMap extends StatelessWidget {
  final MapController? controller;
  final LatLng center;
  final double zoom;
  final List<Marker> markers;
  final List<Polyline> polylines;
  final void Function(TapPosition, LatLng)? onTap;
  final void Function(MapCamera, bool)? onPositionChanged;
  final bool interactive;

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
  });

  // One shared tile provider for every map instance/build: creating a
  // NetworkTileProvider per build churned tile-layer state whenever a
  // parent rebuilt (e.g. live-position updates on detail pages).
  static final NetworkTileProvider _tileProvider = NetworkTileProvider(
    cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: 300 * 1024 * 1024,
      overrideFreshAge: const Duration(days: 30),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'မြေပုံ',
      child: FlutterMap(
        mapController: controller,
        options: MapOptions(
          initialCenter: center,
          initialZoom: zoom,
          onTap: onTap,
          onPositionChanged: onPositionChanged,
          interactionOptions: InteractionOptions(
            flags: interactive ? InteractiveFlag.all : InteractiveFlag.none,
          ),
        ),
        children: [
          TileLayer(
            urlTemplate: AppConfig.osmTileUrl,
            userAgentPackageName: AppConfig.osmUserAgent,
            // Keep recently viewed tiles on disk so previously visited areas can
            // still render when the device temporarily loses connectivity.
            // This is a cache, not a guaranteed full offline map download.
            tileProvider: _tileProvider,
          ),
          if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
          if (markers.isNotEmpty)
            // Counter-rotate markers: when the user pinch-rotates the
            // map, stop labels must stay horizontal, not diagonal.
            MarkerLayer(markers: markers, rotate: true),
        ],
      ),
    );
  }
}

/// Which side of the dot the name label sits on. Alternating sides along a
/// route keeps neighbouring labels from overlapping while every stop name
/// stays visible.
enum LabelSide { above, left, right }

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

  final labelBox = Container(
    constraints: const BoxConstraints(maxWidth: 104),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(7),
      boxShadow: [
        BoxShadow(
          color: AppColors.primary.withValues(alpha: 0.15),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: labelBold ? 11.5 : 10.5,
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
              fontSize: 11,
              fontWeight: FontWeight.w400,
              color: AppColors.slate600,
            ),
          ),
      ],
    ),
  );
  final dot = SizedBox(width: size, height: size, child: markerChild);

  if (labelSide == LabelSide.above) {
    return Marker(
      point: point,
      width: size + 120,
      height: size + 80,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [labelBox, const SizedBox(height: 4), dot],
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
}) {
  if (count <= 0) return const {};
  final labelled = <int>{
    0,
    count - 1,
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
