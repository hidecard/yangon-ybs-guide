import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../config.dart';

/// Padding that keeps end/priority stop labels (up to ~110dp wide,
/// above their dot) inside the map when fitting a whole route.
/// The old fit used 56dp everywhere -- and the route-detail map did
/// not fit at all -- so labels at the map edge were clipped.
// Bottom padding is generous: south-edge terminus labels sit
// centred on the fitted point and must clear the loading chip
// and attribution along the map's bottom edge.
const EdgeInsets kMapFitPadding = EdgeInsets.fromLTRB(72, 56, 72, 84);

/// Tile health shown over the map. The route polyline, stop dots and
/// labels are drawn in EVERY state -- tiles are decoration, never a
/// prerequisite for using the map (competitor pattern: offline /
/// tile-failure must state what still works, not blank the trip).
enum MapTileState { loading, ok, switching, offline }

/// Next primary-source index after repeated failures of the current
/// primary+fallback pair. Pairs advance by two so a blocked host is
/// never retried as the next fallback; the last source pairs back
/// with the first. Returns null when every source has been tried
/// (caller shows the offline state with a manual retry).
/// Pure function -- unit-tested.
int? nextTilePairIndex(int current, Set<int> tried, int sourceCount) {
  if (sourceCount <= 0) return null;
  for (var step = 2; step <= sourceCount + 1; step++) {
    final candidate = (current + step) % sourceCount;
    if (!tried.contains(candidate)) return candidate;
  }
  return null;
}

/// HTTP client with a hard per-request timeout for tiles.
/// flutter_map's default RetryClient has no timeout: on a network
/// that drops packets to a tile host (Myanmar ISP / VPN), each tile
/// hung for minutes and the map stayed grey ("မရပါ" after v3.7.2).
/// 8 s is generous for a 30-50 KB tile on slow mobile data and
/// still lets rotation reach a working host quickly.
class _TileTimeoutClient extends http.BaseClient {
  final http.Client _inner = http.Client();
  static const Duration timeout = Duration(seconds: 8);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request).timeout(timeout);
}

/// A reusable map that stays useful when tiles are blocked.
///
/// Tiles rotate through [AppConfig.tileSources] as primary+fallback
/// pairs (OSM-DE/Esri, then HOT/OSM, then OpenTopoMap/OSM-DE) with
/// an 8 s request timeout, error-tile eviction and a 7-day cache.
/// The pair that first loads a tile is remembered for the session,
/// so later maps open on a host known to work on this network.
/// Under the tiles sits a schematic grid background; if every
/// source fails, a banner says tiles are unavailable while the
/// route, stops and labels remain visible, with a retry button.
class OsmMap extends StatefulWidget {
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

  /// Preview/test hook: render the tile-failure state immediately
  /// (schematic background + offline banner, no tile requests).
  final bool simulateTileFailure;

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
    this.simulateTileFailure = false,
  });

  @override
  State<OsmMap> createState() => _OsmMapState();
}

class _OsmMapState extends State<OsmMap> {
  // One shared tile provider for every map instance/build: creating a
  // NetworkTileProvider per build churned tile-layer state whenever a
  // parent rebuilt (e.g. live-position updates on detail pages).
  static final NetworkTileProvider _tileProvider = NetworkTileProvider(
    httpClient: _TileTimeoutClient(),
    cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: 300 * 1024 * 1024,
      // Was 30 days: a tile that failed once (offline first run, ISP
      // hiccup) could be served stale/grey for a month. A week still
      // gives offline reuse of recently viewed areas.
      overrideFreshAge: const Duration(days: 7),
    ),
  );

  /// Primary index of the pair that last loaded a tile on this
  /// network; new maps start there instead of re-trying a blocked
  /// host on every page.
  static int _preferredPair = 0;

  late int _pair;
  final Set<int> _triedPairs = {};
  int _errorsInPair = 0;
  int _generation = 0;
  bool _anyTileLoaded = false;
  bool _offline = false;

  /// Loading banner appears only after a delay: flashing it on
  /// every map open (and covering end labels) for tiles that arrive
  /// in <1 s is noise. Switching/offline show immediately.
  bool _showLoading = false;
  Timer? _loadingTimer;
  MapController? _ownController;
  MapController get _controller =>
      widget.controller ?? (_ownController ??= MapController());

  /// Failures of BOTH hosts in a pair before rotating. A viewport
  /// requests ~12-20 tiles; 4 double-failures means the pair is
  /// blocked, not one flaky tile.
  static const int _rotateAfterErrors = 4;

  @override
  void initState() {
    super.initState();
    _pair = _preferredPair;
    _triedPairs.add(_pair);
    _offline = widget.simulateTileFailure;
    _loadingTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && !_anyTileLoaded && !_offline) {
        setState(() => _showLoading = true);
      }
    });
  }

  @override
  void dispose() {
    _loadingTimer?.cancel();
    super.dispose();
  }

  TileSource get _primary => AppConfig.tileSources[_pair];
  TileSource get _fallback =>
      AppConfig.tileSources[(_pair + 1) % AppConfig.tileSources.length];

  MapTileState get _tileState {
    if (_offline) return MapTileState.offline;
    if (_anyTileLoaded) return MapTileState.ok;
    if (_triedPairs.length > 1) return MapTileState.switching;
    return MapTileState.loading;
  }

  void _onTileError(Object error) {
    if (!mounted || _offline || widget.simulateTileFailure) return;
    _errorsInPair++;
    if (_anyTileLoaded && _errorsInPair < _rotateAfterErrors * 3) {
      // Some tiles load: this pair works, a few edge tiles failing
      // (zoom limits, transient) must not rotate away from it.
      return;
    }
    if (_errorsInPair < _rotateAfterErrors) return;
    final next = nextTilePairIndex(
      _pair,
      _triedPairs,
      AppConfig.tileSources.length,
    );
    setState(() {
      _errorsInPair = 0;
      if (next == null) {
        _offline = true;
      } else {
        _pair = next;
        _triedPairs.add(next);
        _generation++;
      }
    });
  }

  void _onTileLoaded() {
    if (!mounted || _anyTileLoaded) return;
    // tileBuilder runs during build; defer the state change.
    scheduleMicrotask(() {
      if (!mounted || _anyTileLoaded) return;
      _preferredPair = _pair;
      setState(() {
        _anyTileLoaded = true;
        _errorsInPair = 0;
      });
    });
  }

  void _retryTiles() {
    setState(() {
      _offline = false;
      _anyTileLoaded = false;
      _errorsInPair = 0;
      _pair = 0;
      _triedPairs
        ..clear()
        ..add(0);
      _generation++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fit = widget.fitPoints;
    final state = _tileState;
    return Semantics(
      label: 'မြေပုံ',
      child: Stack(
        children: [
          // Schematic background: always painted under the tiles so a
          // blocked/slow tile host shows a clean grid with the route
          // and labels on it, never a flat grey void.
          const Positioned.fill(
            child: CustomPaint(painter: _SchematicPainter()),
          ),
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: widget.center,
              initialZoom: widget.zoom,
              initialCameraFit: fit != null && fit.length >= 2
                  ? CameraFit.bounds(
                      bounds: LatLngBounds.fromPoints(fit),
                      padding: kMapFitPadding,
                      maxZoom: widget.fitMaxZoom,
                    )
                  : null,
              backgroundColor: Colors.transparent,
              onTap: widget.onTap,
              onPositionChanged: widget.onPositionChanged,
              interactionOptions: InteractionOptions(
                flags: widget.interactive
                    ? InteractiveFlag.all
                    : InteractiveFlag.none,
              ),
            ),
            children: [
              if (!widget.simulateTileFailure && !_offline)
                TileLayer(
                  // Key forces a fresh layer (new requests) on rotation
                  // or manual retry instead of keeping failed tiles.
                  key: ValueKey('tiles-$_pair-$_generation'),
                  urlTemplate: _primary.urlTemplate,
                  fallbackUrl: _fallback.urlTemplate,
                  userAgentPackageName: AppConfig.osmUserAgent,
                  maxNativeZoom: math.min(
                    _primary.maxNativeZoom,
                    _fallback.maxNativeZoom,
                  ),
                  tileProvider: _tileProvider,
                  // Failed tiles are evicted instead of sticking as
                  // grey squares for the rest of the session.
                  evictErrorTileStrategy:
                      EvictErrorTileStrategy.notVisibleRespectMargin,
                  errorTileCallback: (tile, error, stackTrace) =>
                      _onTileError(error),
                  tileBuilder: (context, tileWidget, tile) {
                    if (tile.loadFinishedAt != null) _onTileLoaded();
                    return tileWidget;
                  },
                ),
              if (widget.polylines.isNotEmpty)
                PolylineLayer(polylines: widget.polylines),
              if (widget.markers.isNotEmpty)
                // Counter-rotate markers: when the user pinch-rotates the
                // map, stop labels must stay horizontal, not diagonal.
                MarkerLayer(markers: widget.markers, rotate: true),
            ],
          ),
          if (widget.interactive) _zoomControls(),
          if (state == MapTileState.offline ||
              state == MapTileState.switching ||
              (state == MapTileState.loading && _showLoading))
            _statusBanner(state),
          Positioned(
            // Bottom-right (inset past location FABs on interactive
            // maps): bottom-left attribution covered south-west
            // terminus labels on route/trip maps.
            right: widget.interactive ? 72 : 6,
            bottom: 4,
            child: IgnorePointer(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 178),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xB3FFFFFF),
                    borderRadius: BorderRadius.all(Radius.circular(4)),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    child: Text(
                      _offline
                          ? '© OpenStreetMap contributors'
                          : '${_primary.attribution} · ${_fallback.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 9, color: Color(0xFF43566B)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// +/- zoom and (when a route is fitted) fit-route buttons.
  /// Pinch-only zoom excludes users who cannot pinch; every transit
  /// reference app offers button zoom. 48 dp targets, top-right so
  /// they never fight the bottom-right location FABs.
  Widget _zoomControls() {
    Widget button(IconData icon, String label, VoidCallback onTap) {
      return Material(
        color: Colors.white.withValues(alpha: 0.95),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.border),
        ),
        elevation: 1,
        child: Tooltip(
          message: label,
          child: Semantics(
            button: true,
            label: label,
            onTap: onTap,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Icon(icon, size: 22, color: AppColors.brandHover),
              ),
            ),
          ),
        ),
      );
    }

    void zoomBy(double delta) {
      final camera = _controller.camera;
      _controller.move(camera.center, (camera.zoom + delta).clamp(3.0, 19.0));
    }

    final fit = widget.fitPoints;
    return Positioned(
      right: 10,
      top: 10,
      child: Column(
        children: [
          button(Icons.add, 'မြေပုံ ချဲ့ရန်', () => zoomBy(1)),
          const SizedBox(height: 8),
          button(Icons.remove, 'မြေပုံ ချုံ့ရန်', () => zoomBy(-1)),
          if (fit != null && fit.length >= 2) ...[
            const SizedBox(height: 8),
            button(
              Icons.fit_screen_outlined,
              'လမ်းကြောင်း တစ်ခုလုံး ပြရန်',
              () {
                _controller.fitCamera(
                  CameraFit.bounds(
                    bounds: LatLngBounds.fromPoints(fit),
                    padding: kMapFitPadding,
                    maxZoom: widget.fitMaxZoom,
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  /// Loading / switching / offline banner. States what still works
  /// (route, stops, labels, trip) instead of implying the map is
  /// broken; offline offers an explicit retry.
  Widget _statusBanner(MapTileState state) {
    final offline = state == MapTileState.offline;
    final atTop = widget.interactive && state != MapTileState.loading;
    final loading = state == MapTileState.loading;
    return Positioned(
      left: 12,
      // Loading is a compact chip, not a full-width banner: the
      // full-width bar covered the centred stop label/dot on stop
      // detail and the terminus on route maps while tiles loaded.
      right: loading ? null : (widget.interactive ? 68 : 12),
      top: atTop ? 10 : null,
      bottom: atTop ? null : (loading ? (widget.interactive ? 8 : 42) : 42),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: loading
              ? const EdgeInsets.fromLTRB(10, 5, 10, 5)
              : const EdgeInsets.fromLTRB(12, 8, 8, 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: offline ? const Color(0xFFFCD34D) : AppColors.border,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.12),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: loading ? MainAxisSize.min : MainAxisSize.max,
            children: [
              if (offline)
                const Icon(
                  Icons.cloud_off_outlined,
                  size: 20,
                  color: Color(0xFF92400E),
                )
              else
                SizedBox(
                  width: loading ? 14 : 18,
                  height: loading ? 14 : 18,
                  child: const CircularProgressIndicator(strokeWidth: 2),
                ),
              SizedBox(width: loading ? 7 : 10),
              Flexible(
                child: Text(
                  offline
                      ? 'မြေပုံ tiles မရပါ — လမ်းကြောင်း၊ မှတ်တိုင်နှင့် '
                            'အမည်များ ဆက်ပြထားပါသည်'
                      : state == MapTileState.switching
                      ? 'မြေပုံ source ပြောင်းပြီး ထပ်ရယူနေပါသည်…'
                      : 'မြေပုံ ရယူနေပါသည်…',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: loading ? 11.5 : 12.5,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
              ),
              if (offline)
                TextButton.icon(
                  onPressed: _retryTiles,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('ထပ်စမ်းမည်'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.brandHover,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean schematic backdrop under the tiles: pale land, a road-like
/// grid and soft park/river washes. Deliberately abstract -- it must
/// never pretend to be real geography; the route line, stop dots
/// and labels on top carry the real information when tiles fail.
class _SchematicPainter extends CustomPainter {
  const _SchematicPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFEAF1EC),
    );
    final park = Paint()..color = const Color(0xFFDCEBDD);
    canvas.drawOval(
      Rect.fromLTWH(
        -size.width * 0.15,
        size.height * 0.55,
        size.width * 0.55,
        size.height * 0.6,
      ),
      park,
    );
    canvas.drawOval(
      Rect.fromLTWH(
        size.width * 0.62,
        -size.height * 0.25,
        size.width * 0.55,
        size.height * 0.55,
      ),
      park,
    );
    final river = Paint()
      ..color = const Color(0xFFCFE3F2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 26
      ..strokeCap = StrokeCap.round;
    final path = ui.Path()
      ..moveTo(-20, size.height * 0.92)
      ..quadraticBezierTo(
        size.width * 0.35,
        size.height * 0.72,
        size.width * 0.62,
        size.height * 0.86,
      )
      ..quadraticBezierTo(
        size.width * 0.85,
        size.height * 0.97,
        size.width + 20,
        size.height * 0.82,
      );
    canvas.drawPath(path, river);
    final minor = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..strokeWidth = 5;
    final major = Paint()
      ..color = const Color(0xFFF7F3DF)
      ..strokeWidth = 9;
    const step = 56.0;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), minor);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), minor);
    }
    canvas.drawLine(
      Offset(0, size.height * 0.38),
      Offset(size.width, size.height * 0.30),
      major,
    );
    canvas.drawLine(
      Offset(size.width * 0.42, 0),
      Offset(size.width * 0.52, size.height),
      major,
    );
  }

  @override
  bool shouldRepaint(covariant _SchematicPainter oldDelegate) => false;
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
/// Precise haversine distance in km. latlong2's
/// Distance.as(LengthUnit.Kilometer, ...) ROUNDS to whole km --
/// turnaroundIndex therefore picked the first stop reaching the
/// rounded maximum (YBS 30: ကွင်းကျောင်း at 16.57 km instead of
/// သစ်တော at 17.18 km, both "17 km"), so the stats row and end
/// label named the wrong terminus.
double kmBetween(LatLng a, LatLng b) {
  const earthKm = 6371.0;
  final dLat = (b.latitude - a.latitude) * math.pi / 180;
  final dLng = (b.longitude - a.longitude) * math.pi / 180;
  final lat1 = a.latitude * math.pi / 180;
  final lat2 = b.latitude * math.pi / 180;
  final h =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return earthKm * 2 * math.asin(math.sqrt(h));
}

List<List<LatLng>> routePolylineSegments(
  List<LatLng> points, {
  double maxGapKm = 4.0,
}) {
  final segments = <List<LatLng>>[];
  var current = <LatLng>[];
  for (final point in points) {
    if (current.isNotEmpty) {
      final gapKm = kmBetween(current.last, point);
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
  var best = 0;
  var bestKm = -1.0;
  for (var i = 0; i < points.length; i++) {
    final km = kmBetween(points.first, points[i]);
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
      // Alignment pins the geographic point to the DOT: with the
      // default centre alignment the dot rendered ~35 dp south of
      // the real stop (label above) and detached from the line.
      alignment: above ? Alignment.bottomCenter : Alignment.topCenter,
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
