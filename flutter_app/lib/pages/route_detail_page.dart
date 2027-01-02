import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../config.dart';
import '../data/route_finder.dart';
import '../models.dart';
import '../services/local_store.dart';
import '../services/location_service.dart';
import '../services/notify_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../util/nav.dart';
import '../widgets/osm_map.dart';
import '../widgets/route_badge.dart';
import '../widgets/mascot.dart';

class RouteDetailPage extends StatefulWidget {
  final BusRoute route;
  const RouteDetailPage({super.key, required this.route});
  @override
  State<RouteDetailPage> createState() => _RouteDetailPageState();
}

class _RouteDetailPageState extends State<RouteDetailPage> {
  final _mapController = MapController();
  StreamSubscription<Position>? _posSub;
  ({double lat, double lng})? _livePos;
  bool _tracking = false;
  bool _arrivalEnabled = false;
  String? _arrivalMessage;
  final Set<String> _alerted = {};
  int _prevArriveIdx = -1;
  double _mapZoom = 12;
  LatLngBounds? _mapBounds;
  int? _selectedStopIdx;

  /// Arrival threshold (km) for the in-app watcher. Loaded from the
  /// user's arrival-distance setting when tracking starts; defaults to
  /// 200 m (the previous hardcoded value) until then.
  double _arrivalThresholdKm = 0.2;

  List<BusStop> get _stops => widget.route.stopsDetailed;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    super.dispose();
  }

  int get _activeIndex {
    if (_livePos == null || _stops.isEmpty) return -1;
    int minIdx = 0;
    double minDist = getDistance(
      _livePos!.lat,
      _livePos!.lng,
      _stops[0].lat,
      _stops[0].lng,
    );
    for (int i = 0; i < _stops.length; i++) {
      final d = getDistance(
        _livePos!.lat,
        _livePos!.lng,
        _stops[i].lat,
        _stops[i].lng,
      );
      if (d < minDist) {
        minDist = d;
        minIdx = i;
      }
    }
    return minDist < 0.5 ? minIdx : -1;
  }

  void _centerOnLivePosition() {
    final position = _livePos;
    if (position == null) return;
    _mapController.move(LatLng(position.lat, position.lng), 15);
  }

  void _startTracking() async {
    if (!await LocationService.instance.ensurePermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'တည်နေရာ permission မရှိပါ။ Settings မှာ Location ကို Allow လုပ်ပါ။',
            ),
          ),
        );
      }
      return;
    }
    // Honor the user's arrival-distance setting (100–500 m), like the
    // plan-detail watcher and the background service do.
    final meters = await LocalStore.instance.arrivalAlertDistanceMeters();
    _arrivalThresholdKm = meters / 1000.0;
    _posSub?.cancel();
    _posSub = LocationService.instance.watchPosition().listen((p) {
      setState(() {
        _livePos = (lat: p.latitude, lng: p.longitude);
        _tracking = true;
      });
      _checkArrival();
    });
  }

  void _checkArrival() {
    if (!_arrivalEnabled || _livePos == null) return;
    final active = _activeIndex;
    if (active >= 0 && active + 1 < _stops.length) {
      final next = _stops[active + 1];
      final d = getDistance(_livePos!.lat, _livePos!.lng, next.lat, next.lng);
      final key = 'next-${next.nameMm}';
      if (d < _arrivalThresholdKm && !_alerted.contains(key)) {
        _alerted.add(key);
        final msg = 'နောက်မှတ်တိုင် ကတော့ ${next.nameMm} ပါ';
        // Banner only: voice announcements come from the background
        // tracker/alert exactly once — speaking here too overlapped.
        setState(() => _arrivalMessage = msg);
      }
    }
    if (active >= 0 && active != _prevArriveIdx) {
      _prevArriveIdx = active;
      final stop = _stops[active];
      final msg = '${stop.nameMm} မှတ်တိုင် ရောက်ပါပီ';
      setState(() => _arrivalMessage = msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (context, state, _) {
        final route = widget.route;
        final active = _activeIndex;

        final markers = <Marker>[];

        // Some routes list the same stop more than once (forward + backward /
        // out-and-back leg). Show each stop NAME only once, in first-seen
        // order, so the map markers, the path and the stop list below don't
        // duplicate the return-leg stops.
        final seenStops = <String>{};
        final uniqueStops = <BusStop>[];
        for (final stop in _stops) {
          if (seenStops.contains(stop.nameMm)) continue;
          seenStops.add(stop.nameMm);
          uniqueStops.add(stop);
        }

        // Active index is into _stops; map it onto the de-duplicated
        // list the map/list actually show.
        final activeUnique = active >= 0 && active < _stops.length
            ? uniqueStops.indexWhere((s) => s.nameMm == _stops[active].nameMm)
            : -1;

        // Turnaround terminus (farthest stop from the start in the
        // RAW sequence), mapped onto the unique list. uniqueStops.last
        // is a return-leg stop back near the start (YBS 30: ၃၅ next
        // to ရုံးရှေ့) -- using it as "the end" overlapped the start
        // label and garbled the stats row.
        final rawPoints = [for (final s in _stops) LatLng(s.lat, s.lng)];
        final terminusRaw = turnaroundIndex(rawPoints);
        final terminusUnique = terminusRaw >= 0
            ? uniqueStops.indexWhere(
                (s) => s.nameMm == _stops[terminusRaw].nameMm,
              )
            : uniqueStops.length - 1;
        final endIdx = terminusUnique >= 0
            ? terminusUnique
            : uniqueStops.length - 1;

        // Label only ends + current/next/selected at low zoom, denser
        // as the user zooms in (mapLabelIndices), then place labels
        // with edge-flip + collision hiding (mapLabelPlacements).
        final priority = <int>{
          0,
          endIdx,
          if (activeUnique >= 0) activeUnique,
          if (activeUnique >= 0) activeUnique + 1,
          if (_selectedStopIdx != null) _selectedStopIdx!,
        };
        final labelled = mapLabelIndices(
          count: uniqueStops.length,
          zoom: _mapZoom,
          priority: priority,
          ends: {0, endIdx},
        );
        final uniquePoints = [
          for (final s in uniqueStops) LatLng(s.lat, s.lng),
        ];
        final placements = uniquePoints.isEmpty
            ? const <int, LabelSide>{}
            : mapLabelPlacements(
                points: uniquePoints,
                labelled: labelled,
                bounds:
                    _mapBounds ??
                    (uniquePoints.length >= 2
                        ? LatLngBounds.fromPoints(uniquePoints)
                        : LatLngBounds.fromPoints([
                            uniquePoints.first,
                            uniquePoints.first,
                          ])),
                priority: priority,
              );
        for (int i = 0; i < uniqueStops.length; i++) {
          final stop = uniqueStops[i];
          final isFirst = i == 0;
          final isEnd = i == endIdx;
          final side = placements[i];
          markers.add(
            dotMarker(
              LatLng(stop.lat, stop.lng),
              color: isFirst
                  ? AppColors.emerald
                  : isEnd
                  ? AppColors.rose
                  : i == activeUnique
                  ? AppColors.brand
                  : Colors.white,
              border: isFirst || isEnd || i == activeUnique
                  ? Colors.white
                  : route.color,
              size: isFirst || isEnd || i == activeUnique ? 14 : 8,
              label: side != null ? stop.nameMm : null,
              labelSide: side ?? LabelSide.above,
              labelBold: isFirst || isEnd || i == activeUnique,
            ),
          );
        }

        if (_livePos != null) {
          markers.add(livePositionMarker(LatLng(_livePos!.lat, _livePos!.lng)));
        }

        // Polyline from the RAW stop sequence (out + return legs),
        // split on large gaps. The old line joined the
        // name-deduplicated list, drawing a 17-39 km straight
        // diagonal from the terminus to a return-leg stop.
        final polylines = routePolylines(
          rawPoints,
          color: route.color,
          strokeWidth: 4,
        );

        return Scaffold(
          appBar: AppBar(
            actions: const [
              Padding(
                padding: EdgeInsets.only(right: 10),
                child: Mascot(pose: MascotPose.wait, size: 46),
              ),
            ],
            title: Row(
              children: [
                RouteBadge(routeId: route.id, color: route.color, small: true),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        route.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if ((route.operator ?? '').isNotEmpty)
                        Text(
                          route.operator!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.slate600,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              // Keep the map fixed. Only the stop information below scrolls.
              SizedBox(
                height: 260,
                child: Stack(
                  children: [
                    OsmMap(
                      controller: _mapController,
                      center: _stops.isNotEmpty
                          ? LatLng(_stops.first.lat, _stops.first.lng)
                          : const LatLng(16.8, 96.15),
                      zoom: 12,
                      // First frame fits the whole route with label
                      // padding (was: centred on stop 1 at zoom 12,
                      // most of the route + labels off-screen).
                      fitPoints: rawPoints,
                      markers: markers,
                      polylines: polylines,
                      onPositionChanged: (camera, _) {
                        // Rebuild only when the label-density bucket
                        // changes, not on every pan frame.
                        if (camera.zoom.floor() != _mapZoom.floor() &&
                            mounted) {
                          setState(() {
                            _mapZoom = camera.zoom;
                            _mapBounds = camera.visibleBounds;
                          });
                        } else {
                          _mapBounds = camera.visibleBounds;
                        }
                      },
                      onTap: (_, point) {
                        // Tap near a stop selects it: its label shows
                        // even at low zoom.
                        var bestIdx = -1;
                        var bestKm = 0.35;
                        for (var i = 0; i < uniqueStops.length; i++) {
                          final d = getDistance(
                            point.latitude,
                            point.longitude,
                            uniqueStops[i].lat,
                            uniqueStops[i].lng,
                          );
                          if (d < bestKm) {
                            bestKm = d;
                            bestIdx = i;
                          }
                        }
                        if (bestIdx >= 0 && mounted) {
                          setState(() => _selectedStopIdx = bestIdx);
                        }
                      },
                    ),
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: Column(
                        children: [
                          _fab(
                            label: _tracking
                                ? 'လက်ရှိနေရာသို့ သွားရန်'
                                : 'တည်နေရာ ပြရန်',
                            icon: _tracking
                                ? Icons.navigation
                                : Icons.my_location,
                            color: _tracking
                                ? AppColors.brand
                                : AppColors.slate600,
                            onTap: _tracking
                                ? _centerOnLivePosition
                                : _startTracking,
                          ),
                          if (_tracking) ...[
                            const SizedBox(height: 8),
                            _fab(
                              label: _arrivalEnabled
                                  ? 'ရောက်ခါနီး သတိပေးချက် ပိတ်ရန်'
                                  : 'ရောက်ခါနီး သတိပေးချက် ဖွင့်ရန်',
                              icon: _arrivalEnabled
                                  ? Icons.notifications_active
                                  : Icons.notifications_none,
                              color: _arrivalEnabled
                                  ? AppColors.brandHover
                                  : AppColors.slate600,
                              onTap: () {
                                setState(
                                  () => _arrivalEnabled = !_arrivalEnabled,
                                );
                                if (_arrivalEnabled) {
                                  NotifyService.instance.requestPermission();
                                }
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_tracking && _livePos != null)
                            _guidanceCard(uniqueStops, activeUnique),
                          _statsCard(uniqueStops, endIdx),
                          const Divider(height: 24),
                          if (_arrivalMessage != null) _arrivalBanner(),
                          const SizedBox(height: 8),
                          Text(
                            'မှတ်တိုင်များ (${uniqueStops.length})',
                            style: UI.label,
                          ),
                          const SizedBox(height: 8),
                          ...uniqueStops.asMap().entries.map(
                            (e) =>
                                _stopTile(e.key, e.value, activeUnique, endIdx),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Total stops + direction ends. The old row put the count on the
  /// left and start/end names stacked at the right edge, where the
  /// (wrong) end name wrapped into a garbled column at phone width.
  /// Three equal cells, labels above values, ellipsis throughout.
  Widget _statsCard(List<BusStop> stops, int endIdx) {
    Widget cell(String label, String value, {bool big = false}) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UI.label,
            ),
            const SizedBox(height: 3),
            Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: big ? 24 : 15,
                height: 1.25,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.brandLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          cell('စုစုပေါင်းမှတ်တိုင်', '${stops.length}', big: true),
          const SizedBox(width: 12),
          cell('အစမှတ်တိုင်', stops.isNotEmpty ? stops.first.nameMm : '—'),
          const Padding(
            padding: EdgeInsets.only(top: 22, right: 12),
            child: Icon(Icons.arrow_forward, size: 16, color: AppColors.brand),
          ),
          cell(
            'ဂိတ်ဆုံးမှတ်တိုင်',
            stops.isNotEmpty && endIdx >= 0 && endIdx < stops.length
                ? stops[endIdx].nameMm
                : '—',
          ),
        ],
      ),
    );
  }

  Widget _guidanceCard(List<BusStop> stops, int active) {
    if (stops.isEmpty) return const SizedBox.shrink();
    if (active < 0) {
      // Tracking but >500 m from every stop on this line: say so
      // instead of falsely claiming arrival at the first stop.
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.amberLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFFCD34D)),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.location_off_outlined,
              size: 20,
              color: Color(0xFF92400E),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'ဒီလိုင်းရဲ့ မှတ်တိုင်များနဲ့ ဝေးနေသေးပါတယ်။ '
                'မှတ်တိုင်အနီး ရောက်ရင် နောက်မှတ်တိုင် ပြပေးပါမယ်။',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF92400E),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final safeActive = active.clamp(0, stops.length - 1);
    final current = stops[safeActive];
    final next = safeActive + 1 < stops.length ? stops[safeActive + 1] : null;
    final isNearDestination =
        next != null && safeActive + 1 == stops.length - 1;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isNearDestination
            ? AppColors.amberLight
            : const Color(0xFFE8F8EE),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isNearDestination
              ? const Color(0xFFFCD34D)
              : const Color(0xFF86EFAC),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'လက်ရှိတည်နေရာ',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isNearDestination
                  ? const Color(0xFF92400E)
                  : AppColors.emeraldDark,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${current.nameMm} မှတ်တိုင် ရောက်ပါပြီ',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isNearDestination
                    ? Icons.notifications_active
                    : Icons.arrow_forward,
                size: 18,
                color: isNearDestination
                    ? AppColors.amber
                    : AppColors.emeraldDark,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  next == null
                      ? 'ဒီလမ်းကြောင်း၏ နောက်ဆုံးမှတ်တိုင် ဖြစ်ပါသည်'
                      : isNearDestination
                      ? 'သင်ဆင်းရမည့်မှတ်တိုင်: ${next.nameMm} (ရောက်ခါနီးပါပြီ)'
                      : 'နောက်ရောက်မည့်မှတ်တိုင်: ${next.nameMm}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fab({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    int badge = 0,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: Colors.white.withValues(alpha: 0.95),
          shape: const CircleBorder(),
          elevation: 2,
          child: Tooltip(
            message: label,
            child: Semantics(
              button: true,
              label: label,
              onTap: onTap,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: Padding(
                  // 14+20+14 = 48dp target (was 40dp).
                  padding: const EdgeInsets.all(14),
                  child: Icon(icon, color: color, size: 20),
                ),
              ),
            ),
          ),
        ),
        if (badge > 0)
          Positioned(
            top: -2,
            right: -2,
            child: Container(
              width: 16,
              height: 16,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.brand,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$badge',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _arrivalBanner() {
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.amberLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.notifications_active,
              size: 18,
              color: AppColors.amber,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _arrivalMessage!,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF92400E),
                ),
              ),
            ),
            IconButton(
              tooltip: 'ပိတ်မည်',
              onPressed: () => setState(() => _arrivalMessage = null),
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stopTile(int idx, BusStop s, int active, int endIdx) {
    final isFirst = idx == 0;
    final isLast = idx == endIdx;
    final isActive = idx == active;
    final isSelected = idx == _selectedStopIdx;

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: isActive
            ? const Color(0xFFE8F8EE)
            : isSelected
            ? AppColors.brandLight
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: isActive
            ? Border.all(color: const Color(0xFF86EFAC))
            : Border.all(color: Colors.transparent),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          // Tap syncs list <-> map (centre + label); the trailing
          // button opens the stop page. Previously tap only left
          // the page, so list and map never agreed.
          onTap: () {
            setState(() => _selectedStopIdx = idx);
            _mapController.move(LatLng(s.lat, s.lng), 15);
          },
          leading: CircleAvatar(
            // Darker shades: white numbers on emerald/green/red-500
            // were below 4.5:1.
            backgroundColor: isActive
                ? AppColors.emeraldDark
                : isFirst
                ? Colors.green.shade800
                : isLast
                ? Colors.red.shade700
                : Colors.blueGrey.shade700,
            child: Text(
              '${idx + 1}',
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          title: Text(
            s.nameMm,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (s.roadMm.isNotEmpty || s.townshipMm.isNotEmpty)
                Text(
                  [
                    if (s.roadMm.isNotEmpty) s.roadMm,
                    if (s.townshipMm.isNotEmpty && s.townshipMm != s.roadMm)
                      s.townshipMm,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              if (isFirst)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.green.shade100,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'အစမှတ်တိုင်',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.emeraldDark,
                    ),
                  ),
                ),
              if (isLast)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.shade100,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'ဂိတ်ဆုံးမှတ်တိုင်',
                    style: TextStyle(fontSize: 11, color: Color(0xFFBE123C)),
                  ),
                ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isActive)
                const Pill(
                  'လက်ရှိရောက်နေပါပြီ',
                  bg: Color(0xFFD1FAE5),
                  fg: AppColors.emeraldDark,
                ),
              IconButton(
                tooltip: '${s.nameMm} အသေးစိတ်',
                onPressed: () => Nav.openStop(context, s),
                icon: const Icon(
                  Icons.info_outline,
                  size: 20,
                  color: AppColors.brandHover,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
