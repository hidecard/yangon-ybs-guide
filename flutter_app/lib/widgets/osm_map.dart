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
          if (markers.isNotEmpty) MarkerLayer(markers: markers),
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
    constraints: const BoxConstraints(maxWidth: 120),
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
            fontSize: labelBold ? 12 : 11,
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
