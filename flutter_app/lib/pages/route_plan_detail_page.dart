import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';
import '../data/combined_routes.dart';
import '../data/route_finder.dart';
import '../data/trip_progress.dart';
import '../models.dart';
import '../services/location_service.dart';
import '../services/notify_service.dart';
import '../services/background_alert_service.dart';
import '../services/local_store.dart';
import '../services/voice_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../util/app_log.dart' show logError;
import '../widgets/osm_map.dart';
import '../widgets/route_badge.dart';
import '../widgets/mascot.dart';
import '../widgets/trip_overlay.dart' show showTripOverlay;

class RoutePlanDetailPage extends StatefulWidget {
  final List<PathStep> steps;
  final bool canSave;
  const RoutePlanDetailPage({
    super.key,
    required this.steps,
    this.canSave = true,
  });
  @override
  State<RoutePlanDetailPage> createState() => _RoutePlanDetailPageState();
}

class _RoutePlanDetailPageState extends State<RoutePlanDetailPage>
    with SingleTickerProviderStateMixin {
  final _mapController = MapController();
  StreamSubscription<Position>? _posSub;
  ({double lat, double lng})? _livePos;

  /// Display position of the live marker, animated smoothly between GPS
  /// fixes so the bus/user marker glides instead of jumping.
  ({double lat, double lng})? _displayPos;
  ({double lat, double lng})? _animFrom;
  ({double lat, double lng})? _animTo;
  late final AnimationController _markerAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..addListener(_onMarkerAnimTick);

  void _onMarkerAnimTick() {
    final from = _animFrom;
    final to = _animTo;
    if (from == null || to == null || !mounted) return;
    final t = Curves.easeInOut.transform(_markerAnim.value);
    setState(() {
      _displayPos = (
        lat: from.lat + (to.lat - from.lat) * t,
        lng: from.lng + (to.lng - from.lng) * t,
      );
    });
  }

  void _animateMarkerTo(({double lat, double lng}) target) {
    final current = _displayPos;
    if (current == null) {
      _displayPos = target;
      return;
    }
    // Ignore GPS jitter / huge teleports: snap instead of gliding.
    final jumpKm = getDistance(
      current.lat,
      current.lng,
      target.lat,
      target.lng,
    );
    if (jumpKm < 0.005 || jumpKm > 2) {
      _markerAnim.stop();
      _displayPos = target;
      return;
    }
    _animFrom = current;
    _animTo = target;
    _markerAnim.forward(from: 0);
  }

  int _activeStep = 0;
  double _mapZoom = 13;
  LatLngBounds? _mapBounds;
  bool _arrivalEnabled = false;
  String _lastMapFitKey = '';

  bool _tripSaved = false;

  /// Persisted trip-mode state (any active trip, not just this plan's),
  /// refreshed on a timer so the start/end controls and progress banner
  /// follow the background service's tracking.
  Map<String, dynamic>? _tripState;
  Timer? _tripTimer;

  List<PathStep> get steps => widget.steps;

  final Map<String, BusStop> _stopsByName = {};

  @override
  void initState() {
    super.initState();
    for (final st in steps) {
      for (final s in st.route.stopsDetailed) {
        _stopsByName.putIfAbsent(s.nameMm, () => s);
      }
    }
    _loadTripState();
    _tripTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _loadTripState(),
    );
  }

  Future<void> _loadTripState() async {
    final trip = await LocalStore.instance.getTripState();
    if (mounted) setState(() => _tripState = trip);
  }

  /// Builds the plan's full ordered stop sequence for trip mode: every
  /// stop the rider passes, in order, across all legs — with the boarding
  /// stop, transfer stops, walking-transfer alighting stops and the final
  /// stop marked via 'kind'.
  List<Map<String, dynamic>> _buildTripStops() {
    final out = <Map<String, dynamic>>[];
    void push(BusStop stop, String kind) {
      if (out.isNotEmpty && out.last['name'] == stop.nameMm) {
        // Same stop as the previous entry (a transfer point): upgrade its
        // kind so the transfer/final stop is marked, without duplicating.
        if (kind == 'transfer' || kind == 'final' || kind == 'walk') {
          out.last['kind'] = kind;
        }
        return;
      }
      out.add(<String, dynamic>{
        'name': stop.nameMm,
        'lat': stop.lat,
        'lng': stop.lng,
        'kind': kind,
      });
    }

    for (int i = 0; i < steps.length; i++) {
      final step = steps[i];
      // Walking transfer: the rider alights at walkFromStop before this
      // step and walks to step.fromStop. Ensure the alighting stop is in
      // the sequence (it is normally the previous step's toStop).
      if (step.hasWalkLeg && step.walkFromStop != null) {
        final walkStop = _stopsByName[step.walkFromStop];
        if (walkStop != null) push(walkStop, 'walk');
      }
      final detailed = step.route.stopsDetailed;
      final leg = _findLeg(detailed, step.fromStop, step.toStop);
      final sub = leg != null
          ? detailed.sublist(leg.$1, leg.$2 + 1)
          : <BusStop>[
              if (_stopsByName[step.fromStop] != null)
                _stopsByName[step.fromStop]!,
              if (_stopsByName[step.toStop] != null &&
                  step.toStop != step.fromStop)
                _stopsByName[step.toStop]!,
            ];
      for (int j = 0; j < sub.length; j++) {
        final isVeryLast = i == steps.length - 1 && j == sub.length - 1;
        final kind = isVeryLast
            ? 'final'
            : (j == 0 && i > 0)
            ? 'transfer'
            : (j == 0 ? 'board' : 'stop');
        push(sub[j], kind);
      }
    }
    return out;
  }

  Future<void> _startTrip() async {
    final strings = context.read<AppState>().strings;
    // GPS off: take the user straight to the system location settings to
    // turn it on (Android does not allow toggling GPS from inside an app).
    if (!await LocationService.instance.isServiceEnabled()) {
      if (!mounted) return;
      final open = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('GPS ပိတ်ထားပါတယ်'),
          content: const Text(
            'ခရီးစဖို့ GPS လိုပါတယ်။ Settings မှာ Location ကို ဖွင့်ပြီး ပြန်လာပါ။',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('မဖွင့်တော့ပါ'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('GPS ဖွင့်ရန်'),
            ),
          ],
        ),
      );
      if (open == true) {
        await LocationService.instance.openLocationSettings();
      }
      return;
    }
    if (!await LocationService.instance.ensurePermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.locationPermissionNeeded)),
        );
      }
      return;
    }
    await NotifyService.instance.requestPermission();
    final tripStops = _buildTripStops();
    if (tripStops.length < 2) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ခရီးစဉ်မှတ်တိုင်များ မလုံလောက်ပါ')),
        );
      }
      return;
    }
    await startTripTracking(
      tripStops,
      destinationName: steps.last.toStop,
      routeLabel: steps
          .map((s) => s.isTrain ? 'ရထား' : 'YBS ${s.route.id}')
          .join(' → '),
    );
    // One tap starts everything together: trip tracking, live map
    // position, and the arrival alert (no separate alert toggle step).
    if (mounted) setState(() => _arrivalEnabled = true);
    // Pre-download this trip's announcements so the voice works offline
    // even on phones without a Myanmar TTS voice.
    final announcements = <String>[
      for (final stop in tripStops)
        ...VoiceService.announcementPhrasesForStop('${stop['name']}'),
      ...VoiceService.packExtraPhrases,
    ];
    unawaited(VoiceService.instance.prefetch(announcements));
    await _startWatch();
    await _loadTripState();
    if (!mounted) return;
    context.read<AppState>().bumpTripCounter();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(strings.tripStarted)));
    await _maybeOfferOverlay();
  }

  Future<void> _endTrip() async {
    // Stopping the trip stops everything together: tracking, the arrival
    // alert, and the live GPS watch on this page.
    if (mounted) setState(() => _arrivalEnabled = false);
    await _stopWatch();
    await stopTripTracking();
    await _loadTripState();
    if (!mounted) return;
    context.read<AppState>().bumpTripCounter();
    final strings = context.read<AppState>().strings;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(strings.tripEnded)));
  }

  /// Floating-overlay offer, shown once per trip start and only when the
  /// user enabled the overlay in Settings. The trip works fully without
  /// the overlay — declining (or the permission being unavailable) is a
  /// no-op here.
  Future<void> _maybeOfferOverlay() async {
    try {
      if (!await LocalStore.instance.overlayEnabled()) return;
      var granted = await FlutterOverlayWindow.isPermissionGranted();
      if (!granted && mounted) {
        final strings = context.read<AppState>().strings;
        final want = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(strings.overlayPermissionTitle),
            content: Text(strings.overlayPermissionBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(strings.overlayPermissionSkip),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(strings.overlayPermissionGrant),
              ),
            ],
          ),
        );
        if (want == true) {
          granted = await FlutterOverlayWindow.requestPermission() ?? false;
        }
      }
      if (!granted) return;
      // The permission dialog / system settings can take a while: if the
      // trip ended meanwhile, showing the overlay now would leave it
      // stuck on its "waiting" text (the inactive push already happened
      // before this window existed).
      final trip = await LocalStore.instance.getTripState();
      if (trip == null) return;
      await showTripOverlay();
      await FlutterOverlayWindow.shareData(LocalStore.tripOverlayPayload(trip));
    } catch (e, st) {
      logError('RoutePlanDetail.overlayOffer', e, st);
    }
  }

  /// Start/end trip controls + live progress while a trip is active.
  Widget _tripControlCard() {
    final strings = context.read<AppState>().strings;
    final trip = _tripState;
    if (trip == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.emeraldDark),
          onPressed: _startTrip,
          icon: const Icon(Icons.play_circle_fill),
          label: Text(strings.startTrip),
        ),
      );
    }
    final payload = LocalStore.tripOverlayPayload(trip);
    final nextStop = payload['nextStop'] as String? ?? '';
    final remaining = payload['remaining'] as int? ?? 0;
    final distance = (payload['distanceMeters'] as num?)?.toDouble();
    final distanceLabel = distance == null
        ? ''
        : distance < 1000
        ? '~${distance.round()} m'
        : '~${(distance / 1000).toStringAsFixed(1)} km';
    final routeLabel = payload['routeLabel'] as String? ?? '';
    final progressFraction = tripProgressView([
      for (final stop in LocalStore.tripStopsOf(trip))
        stop['name']?.toString() ?? '',
    ], (trip['index'] as num?)?.toInt() ?? 0).fraction;
    // v3.7.0 trip hero (preview 4): emerald card under the map, giant
    // next-stop name, amber progress accent, arrived mascot. The plan
    // page itself stays mascot-free; only the active-trip hero has one.
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
      decoration: BoxDecoration(
        color: AppColors.brand,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.brand.withValues(alpha: 0.30),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        if (routeLabel.isNotEmpty) routeLabel,
                        strings.tripInProgress,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFBFE8DC),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      strings.nextStop,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      nextStop,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        strings.stopsRemaining(remaining),
                        if (distanceLabel.isNotEmpty) distanceLabel,
                      ].join(' • '),
                      style: const TextStyle(
                        color: Color(0xFFD9F2EA),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Mascot(pose: MascotPose.arrived, size: 84),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(999)),
            child: LinearProgressIndicator(
              // Real tracker progress, not an indeterminate bar.
              value: progressFraction,
              minHeight: 6,
              backgroundColor: const Color(0xFF0B5C4D),
              valueColor: const AlwaysStoppedAnimation(Color(0xFFF5A623)),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 20),
              ),
              onPressed: _endTrip,
              child: Text(strings.endTrip),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _tripTimer?.cancel();
    _markerAnim.dispose();
    super.dispose();
  }

  Future<void> _startWatch() async {
    if (_posSub != null) return;
    if (!await LocationService.instance.ensurePermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('တည်နေရာ permission မရရှိသေးပါ။')),
        );
      }
      return;
    }
    if (!mounted) return;
    _posSub = LocationService.instance.watchPosition().listen((p) {
      if (!mounted) return;
      final pos = (lat: p.latitude, lng: p.longitude);
      setState(() => _livePos = pos);
      _animateMarkerTo(pos);
      _recomputeActive();
      // Announcements come only from the background trip tracker
      // (arrived+next, destination near) — the UI used to announce
      // near/arrived too, so voices overlapped and repeated.
    });
  }

  Future<void> _stopWatch() async {
    await _posSub?.cancel();
    _posSub = null;
    await stopBackgroundAlert();
    if (mounted) {
      _markerAnim.stop();
      setState(() {
        _livePos = null;
        _displayPos = null;
      });
    }
  }

  /// Selects the route leg whose ordered stop sequence is closest to the user.
  /// Looking only at from/to endpoints caused the active leg to remain wrong
  /// while the user was between stops.
  void _recomputeActive() {
    if (_livePos == null || steps.isEmpty) return;
    int best = _activeStep;
    double bestDist = double.infinity;
    for (int idx = 0; idx < steps.length; idx++) {
      final detailed = steps[idx].route.stopsDetailed;
      final leg = _findLeg(detailed, steps[idx].fromStop, steps[idx].toStop);
      if (leg == null) continue;
      for (final stop in detailed.sublist(leg.$1, leg.$2 + 1)) {
        final d = getDistance(_livePos!.lat, _livePos!.lng, stop.lat, stop.lng);
        if (d < bestDist) {
          bestDist = d;
          best = idx;
        }
      }
    }
    if (best != _activeStep && mounted) setState(() => _activeStep = best);
  }

  ({BusStop current, BusStop? next, double currentDistance})?
  _progressForActive() {
    if (_livePos == null || steps.isEmpty) return null;
    final active = steps[_activeStep];
    final detailed = active.route.stopsDetailed;
    final leg = _findLeg(detailed, active.fromStop, active.toStop);
    if (leg == null) return null;
    final sub = detailed.sublist(leg.$1, leg.$2 + 1);
    if (sub.isEmpty) return null;
    var current = sub.first;
    var currentDistance = double.infinity;
    var currentIndex = 0;
    for (int i = 0; i < sub.length; i++) {
      final d = getDistance(
        _livePos!.lat,
        _livePos!.lng,
        sub[i].lat,
        sub[i].lng,
      );
      if (d < currentDistance) {
        current = sub[i];
        currentDistance = d;
        currentIndex = i;
      }
    }
    return (
      current: current,
      next: currentIndex + 1 < sub.length ? sub[currentIndex + 1] : null,
      currentDistance: currentDistance,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (steps.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Route Plan Detail')),
        body: const Center(child: Text('လမ်းကြောင်းအချက်အလက် မရှိပါ')),
      );
    }
    final active = steps[_activeStep];
    final state = context.read<AppState>();
    final strings = state.strings;
    final markers = <Marker>[];
    final polylines = <Polyline>[];

    final detailed = active.route.stopsDetailed;

    // A route may list the same stop name more than once (a forward +
    // backward / out-and-back leg). Pick the SHORTEST forward span that goes
    // from the boarding stop to the alighting stop, so return-leg selections
    // resolve to the correct leg instead of falling back to the whole route.
    final leg = _findLeg(detailed, active.fromStop, active.toStop);
    final List<BusStop> visible = leg != null
        ? detailed.sublist(leg.$1, leg.$2 + 1)
        : detailed;

    // Some routes list the same stop name twice (a forward + backward leg),
    // which would draw the path out-and-back and duplicate markers. Keep each
    // stop only once, in first-seen order (from -> to direction), so
    // overlapping legs are shown a single time even when names repeat.
    final seenNames = <String>{};
    final uniqueVisible = <BusStop>[];
    for (final s in visible) {
      if (seenNames.contains(s.nameMm)) continue;
      seenNames.add(s.nameMm);
      uniqueVisible.add(s);
    }

    // Label density by zoom (mapLabelIndices): ends + trip current/next
    // always, intermediates appear as the user zooms in; placement
    // flips labels inward at map edges and hides collisions
    // (mapLabelPlacements).
    final tripPayload = _tripState == null
        ? null
        : LocalStore.tripOverlayPayload(_tripState!);
    final priorityNames = <String>{
      active.fromStop,
      active.toStop,
      if (tripPayload?['currentStop'] is String)
        tripPayload!['currentStop'] as String,
      if ((tripPayload?['nextStop'] as String? ?? '').isNotEmpty)
        tripPayload!['nextStop'] as String,
    };
    final priorityIdx = <int>{
      0,
      uniqueVisible.length - 1,
      for (var i = 0; i < uniqueVisible.length; i++)
        if (priorityNames.contains(uniqueVisible[i].nameMm)) i,
    };
    final labelled = mapLabelIndices(
      count: uniqueVisible.length,
      zoom: _mapZoom,
      priority: priorityIdx,
    );
    final uniquePoints = [for (final s in uniqueVisible) LatLng(s.lat, s.lng)];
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
            priority: priorityIdx,
          );
    // Boarding/destination markers sit on the ACTUAL leg endpoints
    // (visible.first / visible.last). The old loop marked the first
    // same-named stop in the deduplicated list, so the red
    // destination dot could sit detached from the route end when
    // the destination name also occurred earlier on the leg.
    final markerNames = <String>{};
    for (var i = 0; i < uniqueVisible.length; i++) {
      final s = uniqueVisible[i];
      if (s.nameMm == active.fromStop || s.nameMm == active.toStop) {
        continue; // drawn below at the exact leg endpoints
      }
      if (!markerNames.add(s.nameMm)) continue;
      final (displayName, _) = getDisambiguatedStopDisplay(s, state.stops);
      final side = placements[i];
      markers.add(
        dotMarker(
          LatLng(s.lat, s.lng),
          color: Colors.white,
          border: AppColors.primary,
          size: 10,
          label: side != null ? displayName : null,
          labelSide: side ?? LabelSide.above,
        ),
      );
    }
    if (visible.isNotEmpty) {
      final from = visible.first;
      final to = visible.last;
      markerNames.addAll([active.fromStop, active.toStop]);
      markers.add(
        dotMarker(
          LatLng(from.lat, from.lng),
          color: AppColors.emerald,
          border: Colors.white,
          size: 16,
          label: from.nameMm,
          labelBold: true,
        ),
      );
      if (to.nameMm != from.nameMm ||
          to.lat != from.lat ||
          to.lng != from.lng) {
        markers.add(
          dotMarker(
            LatLng(to.lat, to.lng),
            color: AppColors.rose,
            border: Colors.white,
            size: 16,
            label: to.nameMm,
            labelBold: true,
          ),
        );
      }
    }

    // Draw every leg of the plan from its RAW stop sequence, split
    // on large gaps (no straight diagonal across a data jump). The
    // active leg is emphasized while transfer legs remain visible.
    // Role points (boarding/transfer/alighting of OTHER steps) come
    // from those steps' leg endpoints -- not the first same-named
    // stop in the whole database -- and are included in the fit so
    // the destination marker is never outside the framed area.
    final allMapPoints = <LatLng>[];
    for (int idx = 0; idx < steps.length; idx++) {
      final step = steps[idx];
      final stepLeg = _findLeg(
        step.route.stopsDetailed,
        step.fromStop,
        step.toStop,
      );
      final raw = stepLeg == null
          ? step.route.stopsDetailed
          : step.route.stopsDetailed.sublist(stepLeg.$1, stepLeg.$2 + 1);
      final points = [for (final stop in raw) LatLng(stop.lat, stop.lng)];
      allMapPoints.addAll(points);
      polylines.addAll(
        routePolylines(
          points,
          color: step.route.color.withValues(
            alpha: idx == _activeStep ? 1 : 0.55,
          ),
          strokeWidth: idx == _activeStep ? 6 : 4,
        ),
      );
      if (idx != _activeStep && raw.isNotEmpty) {
        for (final (stop, role) in [
          (
            raw.first,
            idx == 0 ? 'စီးရမည့်မှတ်တိုင်' : 'ကားပြောင်းစီးရမည့်မှတ်တိုင်',
          ),
          if (idx == steps.length - 1) (raw.last, 'ဆင်းရမည့်မှတ်တိုင်'),
        ]) {
          if (!markerNames.add(stop.nameMm)) continue;
          markers.add(
            dotMarker(
              LatLng(stop.lat, stop.lng),
              color: role == 'ဆင်းရမည့်မှတ်တိုင်'
                  ? AppColors.rose
                  : role == 'စီးရမည့်မှတ်တိုင်'
                  ? AppColors.emerald
                  : AppColors.amber,
              border: Colors.white,
              size: 18,
              label: stop.nameMm,
              labelBold: true,
            ),
          );
        }
      }
    }
    _scheduleMapFit(allMapPoints);

    final markerPos = _displayPos ?? _livePos;
    if (markerPos != null) {
      markers.add(livePositionMarker(LatLng(markerPos.lat, markerPos.lng)));
    }

    final center = uniqueVisible.isNotEmpty
        ? LatLng(uniqueVisible.first.lat, uniqueVisible.first.lng)
        : const LatLng(16.8, 96.15);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Route Plan Detail',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            Text(
              strings.transfersLabel(steps.length - 1),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.slate600),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'လမ်းကြောင်းအစီအစဉ် မျှဝေရန်',
            onPressed: _sharePlan,
            icon: const Icon(Icons.share_outlined),
          ),
          if (widget.canSave)
            IconButton(
              tooltip: _tripSaved ? 'သိမ်းပြီးပါပြီ' : 'ခရီးစဉ် သိမ်းရန်',
              onPressed: () async {
                await context.read<AppState>().saveTrip(steps);
                if (!mounted) return;
                setState(() => _tripSaved = true);
              },
              icon: Icon(
                _tripSaved ? Icons.bookmark : Icons.bookmark_border,
                color: _tripSaved ? AppColors.amber : null,
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 340,
            child: Stack(
              children: [
                OsmMap(
                  controller: _mapController,
                  center: center,
                  zoom: 13,
                  fitPoints: allMapPoints,
                  markers: markers,
                  polylines: polylines,
                  onPositionChanged: (camera, _) {
                    if (camera.zoom.floor() != _mapZoom.floor() && mounted) {
                      setState(() {
                        _mapZoom = camera.zoom;
                        _mapBounds = camera.visibleBounds;
                      });
                    } else {
                      _mapBounds = camera.visibleBounds;
                    }
                  },
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  child: Semantics(
                    button: true,
                    toggled: _arrivalEnabled,
                    onTap: _toggleArrival,
                    label: _arrivalEnabled
                        ? 'သတိပေးချက် ဖွင့်ထား၊ ပိတ်ရန် နှိပ်ပါ'
                        : 'ရောက်ခါနီး သတိပေးချက် ဖွင့်ရန်',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleArrival,
                      child: SizedBox(
                        height: 48,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Pill(
                            _arrivalEnabled
                                ? 'သတိပေးချက် ဖွင့်ထား'
                                : _livePos != null
                                ? '● Live GPS · သတိပေးချက် ဖွင့်ရန်'
                                : 'GPS + ရောက်ခါနီး သတိပေးချက် ဖွင့်ရန်',
                            icon: _arrivalEnabled
                                ? Icons.notifications_active
                                : Icons.notifications_none,
                            // brandHover: white text on amber is 3.2:1.
                            bg: _arrivalEnabled
                                ? AppColors.brandHover
                                : Colors.white,
                            fg: _arrivalEnabled
                                ? Colors.white
                                : _livePos != null
                                ? AppColors.emeraldDark
                                : AppColors.slate600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Column(
                    children: [
                      _mapActionButton(
                        icon: Icons.fit_screen,
                        tooltip: 'လမ်းကြောင်းတစ်ခုလုံး ကြည့်ရန်',
                        onPressed: () => _fitRouteOnMap(allMapPoints),
                      ),
                      const SizedBox(height: 8),
                      _mapActionButton(
                        icon: Icons.my_location,
                        tooltip: 'လက်ရှိနေရာသို့ သွားရန်',
                        onPressed: _centerOnLiveLocation,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _planSummaryCard(),
                _tripControlCard(),
                if (_arrivalEnabled && _livePos != null) _progressCard(),
                ...steps.asMap().entries.map((e) => _stepCard(e.key, e.value)),

                _intermediateStops(active),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mapActionButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    return Material(
      color: Colors.white,
      elevation: 3,
      borderRadius: BorderRadius.circular(12),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: AppColors.primary),
      ),
    );
  }

  void _scheduleMapFit(List<LatLng> points) {
    if (points.length < 2) return;
    final key = points
        .map(
          (p) =>
              '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}',
        )
        .join('|');
    if (key == _lastMapFitKey) return;
    _lastMapFitKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitRouteOnMap(points);
    });
  }

  void _fitRouteOnMap(List<LatLng> points) {
    if (points.length < 2) return;
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: kMapFitPadding,
        maxZoom: 15,
      ),
    );
  }

  void _centerOnLiveLocation() {
    if (_livePos == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('GPS ဖွင့်ပြီးမှ လက်ရှိနေရာကို ပြနိုင်ပါမည်'),
        ),
      );
      return;
    }
    _mapController.move(LatLng(_livePos!.lat, _livePos!.lng), 16);
  }

  Future<void> _toggleArrival() async {
    final enabled = !_arrivalEnabled;
    if (!enabled) {
      setState(() => _arrivalEnabled = false);
      await _stopWatch();
      return;
    }
    final permissionGranted = await LocationService.instance.ensurePermission();
    if (!permissionGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'တည်နေရာဝန်ဆောင်မှုနှင့် permission ကို ဖွင့်ပြီး ထပ်ကြိုးစားပါ။',
            ),
          ),
        );
      }
      return;
    }
    await NotifyService.instance.requestPermission();
    if (!mounted) return;
    setState(() => _arrivalEnabled = true);
    await _startWatch();
  }

  /// Readable Burmese text summary of the whole plan (used by the share
  /// button; share_plus is not a dependency, so the text is copied to
  /// the clipboard instead).
  String _planSummaryText() {
    final result = SearchResult(
      steps: steps,
      transferCount: steps.length - 1,
      totalDistance: calculatePathDistance(steps, const []),
    );
    final distance = estimatePlanDistanceKm(steps);
    final hasTrain = steps.any((s) => s.isTrain);
    final lines = <String>[
      hasTrain ? 'YBS + ရထား လမ်းကြောင်းအစီအစဉ်' : 'YBS လမ်းကြောင်းအစီအစဉ်',
      '${steps.first.fromStop} မှ ${steps.last.toStop} သို့',
      'ခန့်မှန်းကြာချိန် ${estimateTravelMinutes(result)} မိနစ်ခန့်'
          '${distance > 0 ? ' • အကွာအဝေး ${distance.toStringAsFixed(1)} km' : ''}'
          ' • ကားပြောင်းစီးရန် ${steps.length - 1} ကြိမ်',
    ];
    for (int i = 0; i < steps.length; i++) {
      final st = steps[i];
      if (st.hasWalkLeg) {
        lines.add(
          '🚶 ${st.walkFromStop ?? ''} မှ ${st.fromStop} သို့ '
          '${(st.walkDistanceKm * 1000).round()} m လမ်းလျှောက် (${st.walkMinutes} မိနစ်)',
        );
      }
      lines.add(
        st.isTrain
            ? '${i + 1}) ရထား ${trainRouteTitle(st.route)}: ${_stopLabel(_stopsByName[st.fromStop], st.fromStop)} မှ '
                  '${_stopLabel(_stopsByName[st.toStop], st.toStop)} အထိ စီးပါ'
            : '${i + 1}) YBS ${st.route.id}: ${_stopLabel(_stopsByName[st.fromStop], st.fromStop)} မှ '
                  '${_stopLabel(_stopsByName[st.toStop], st.toStop)} အထိ စီးပါ',
      );
    }
    return lines.join('\n');
  }

  Future<void> _sharePlan() async {
    await Clipboard.setData(ClipboardData(text: _planSummaryText()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'လမ်းကြောင်းအစီအစဉ်ကို ကူးယူပြီးပါပြီ — ကြိုက်တဲ့နေရာမှာ paste လုပ်ပြီး မျှဝေနိုင်ပါတယ်',
        ),
      ),
    );
  }

  /// Plan overview card: transfers, estimated time, travelled distance
  /// and stops ridden — the comparison numbers also shown in search.
  Widget _planSummaryCard() {
    final strings = context.read<AppState>().strings;
    final result = SearchResult(
      steps: steps,
      transferCount: steps.length - 1,
      totalDistance: calculatePathDistance(steps, const []),
    );
    final distance = estimatePlanDistanceKm(steps);
    final items = <(IconData, String)>[
      (Icons.schedule, strings.summaryMinutes(estimateTravelMinutes(result))),
      (
        Icons.swap_horiz,
        steps.length <= 1
            ? strings.summaryDirect
            : strings.summaryTransfers(steps.length - 1),
      ),
      (Icons.signpost_outlined, strings.summaryStops(planStopCount(steps))),
      if (distance > 0)
        (Icons.route_outlined, '${distance.toStringAsFixed(1)} km'),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: UI.card(),
      child: Wrap(
        spacing: 14,
        runSpacing: 8,
        children: [
          for (final item in items)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(item.$1, size: 15, color: AppColors.brand),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      item.$2,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.slate600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _progressCard() {
    // Single source of truth: when a trip is active the banner derives
    // current/next from the SAME tracker index as the hero/overlay/
    // notification (tripProgressView). It used to re-derive "arrived"
    // from the nearest stop by GPS, contradicting the hero on the same
    // screen (arrived boarding + next stop vs next=boarding, 10 left).
    final trip = _tripState;
    if (trip != null) {
      final view = tripProgressView([
        for (final stop in LocalStore.tripStopsOf(trip))
          stop['name']?.toString() ?? '',
      ], (trip['index'] as num?)?.toInt() ?? 0);
      if (view.total == 0) return const SizedBox.shrink();
      final stopWord = steps[_activeStep].isTrain ? 'ဘူတာ' : 'မှတ်တိုင်';
      final isDestination = view.index == view.total - 1;
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        color: isDestination ? AppColors.amberLight : AppColors.brandLight,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                view.currentStop == null
                    ? 'စီးရမည့်$stopWord'
                    : 'လက်ရှိ$stopWord',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.brandHover,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                view.currentStop == null
                    ? '${view.nextStop} $stopWord သို့ သွားပါ'
                    : '${view.currentStop} $stopWord ရောက်ပါပြီ',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                view.currentStop == null
                    ? 'နောက်ရောက်မည့်$stopWord: ${view.nextStop} · ကျန် ${view.remaining} $stopWord'
                    : isDestination
                    ? 'သင်ဆင်းရမည့်$stopWord ${view.nextStop} ရောက်ခါနီးပါပြီ · ကျန် ${view.remaining} $stopWord'
                    : 'နောက်ရောက်မည့်$stopWord: ${view.nextStop} · ကျန် ${view.remaining} $stopWord',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      );
    }
    // No active trip: only claim "arrived" when actually at the stop.
    final progress = _progressForActive();
    if (progress == null || progress.currentDistance > 0.3) {
      return const SizedBox.shrink();
    }
    final destination = steps[_activeStep].toStop;
    final nearDestination = progress.next?.nameMm == destination;
    final stopWord = steps[_activeStep].isTrain ? 'ဘူတာ' : 'မှတ်တိုင်';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: nearDestination ? AppColors.amberLight : AppColors.brandLight,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'လက်ရှိမှတ်တိုင်',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.brandHover,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '${progress.current.nameMm} $stopWord ရောက်ပါပြီ',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              progress.next == null
                  ? 'ဒီလမ်းကြောင်း၏ နောက်ဆုံး$stopWord ဖြစ်ပါသည်'
                  : nearDestination
                  ? 'သင်ဆင်းရမည့်$stopWord ${progress.next!.nameMm} ရောက်ခါနီးပါပြီ'
                  : 'နောက်ရောက်မည့်$stopWord: ${progress.next!.nameMm}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _walkingGuideCard(int idx, BusStop? target) {
    if (target == null) return const SizedBox.shrink();

    final BusStop? transferOrigin = idx > 0
        ? _stopsByName[steps[idx - 1].toStop]
        : null;
    final origin = idx == 0
        ? (_livePos == null ? null : LatLng(_livePos!.lat, _livePos!.lng))
        : transferOrigin == null
        ? null
        : LatLng(transferOrigin.lat, transferOrigin.lng);
    final distanceKm = origin == null
        ? null
        : getDistance(
            origin.latitude,
            origin.longitude,
            target.lat,
            target.lng,
          );
    final distanceMeters = distanceKm == null
        ? null
        : (distanceKm * 1000).round();
    final walkingMinutes = distanceMeters == null
        ? null
        : (distanceMeters / 80).ceil() < 1
        ? 1
        : (distanceMeters / 80).ceil();
    final walkingDistanceLabel = distanceMeters == null
        ? null
        : distanceMeters < 1000
        ? '$distanceMeters မီတာ'
        : '${(distanceMeters / 1000).toStringAsFixed(1)} ကီလိုမီတာ';
    final title = idx == 0
        ? 'သင့်နေရာမှ စီးရမည့်မှတ်တိုင်သို့'
        : 'ကားပြောင်းစီးရန် လမ်းလျှောက်ရမည့်အကွာအဝေး';

    return Container(
      margin: const EdgeInsets.only(top: 12, bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F7FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.directions_walk,
                size: 18,
                color: AppColors.blue,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            target.nameMm,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          if (distanceMeters == null)
            const Text(
              'ခရီးစရင် လမ်းလျှောက်အကွာအဝေး ပြပါမည်',
              style: TextStyle(fontSize: 12, color: AppColors.slate500),
            )
          else
            Text(
              'ခန့်မှန်း $walkingDistanceLabel • လမ်းလျှောက်ချိန် $walkingMinutes မိနစ်',
              style: const TextStyle(fontSize: 12, color: AppColors.slate600),
            ),
          if (origin != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _openWalkingDirections(origin, target),
                    icon: const Icon(Icons.navigation, size: 16),
                    label: const Text('လမ်းညွှန်စမည်'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openWalkingDirections(LatLng origin, BusStop target) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&origin=${origin.latitude},${origin.longitude}'
      '&destination=${target.lat},${target.lng}'
      '&travelmode=walking',
    );
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('လမ်းညွှန် app ဖွင့်မရပါ')));
    }
  }

  Widget _stepCard(int idx, PathStep st) {
    final isActive = idx == _activeStep;
    final isTransfer = idx > 0;
    final fromStop = _stopsByName[st.fromStop];
    final toStop = _stopsByName[st.toStop];
    final isLastStep = idx == steps.length - 1;
    // Plain stop names here; road · township shows once as the subtitle
    // below instead of being repeated inside the label.
    final fromLabel = st.fromStop;
    final toLabel = st.toStop;
    // Transfer instruction: station names already end in ဘူတာ (e.g.
    // ရန်ကုန်ဘူတာကြီး), so a train boarding never gets the မှတ်တိုင်
    // wording a bus stop gets, and the line is named ရထား <title>
    // instead of YBS <id>.
    final transferText = st.isTrain
        ? '${st.hasWalkLeg ? (st.walkFromStop ?? st.fromStop) : st.fromStop} ဘူတာမှာ ဆင်းပြီး ရထား ${trainRouteTitle(st.route)} ကို ပြောင်းစီးပါ'
        : '${st.hasWalkLeg ? (st.walkFromStop ?? st.fromStop) : st.fromStop}${!st.hasWalkLeg && fromStop != null && _stopSubtitle(fromStop).isNotEmpty ? ' (${_stopSubtitle(fromStop)})' : ''} မှတ်တိုင်မှာ ဆင်းပြီး YBS ${st.route.id} ကို ပြောင်းစီးပါ';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isActive ? Colors.white : Colors.white.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isActive ? AppColors.brand : AppColors.borderLight,
          width: isActive ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Walking-transfer leg before this ride: the traveller alights
          // at walkFromStop and walks to this step's boarding stop.
          if (st.hasWalkLeg) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.brandLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.directions_walk,
                    size: 16,
                    color: AppColors.brandHover,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '🚶 ${st.walkFromStop ?? ''} မှ ${st.fromStop} သို့ '
                      '${(st.walkDistanceKm * 1000).round()} m လမ်းလျှောက် '
                      '(${st.walkMinutes} မိနစ်)',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.brandHover,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          // Wrap, not Row+Spacer: badge + line name + status pills
          // overflowed/clipped at phone width.
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              RouteBadge(
                // Train legs show the short title (ဇ-၂), never the raw
                // synthetic id (train:za-2).
                routeId: st.isTrain ? trainRouteTitle(st.route) : st.route.id,
                color: st.route.color,
                small: true,
              ),
              if (st.isTrain)
                Pill(
                  'ရထား',
                  bg: st.route.color.withValues(alpha: 0.15),
                  fg: st.route.color,
                  icon: Icons.train_rounded,
                )
              else if (st.route.lineName != null)
                Text(
                  st.route.lineName!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              if (isTransfer)
                const Pill(
                  'ကားပြောင်းစီးရမည့်မှတ်တိုင်',
                  bg: AppColors.amberLight,
                  fg: AppColors.brandHover,
                ),
              if (st.isReturn)
                const Pill(
                  'အပြန်လမ်း',
                  bg: AppColors.amberLight,
                  fg: AppColors.brandHover,
                  icon: Icons.swap_horiz,
                ),
              if (isActive)
                const Pill(
                  'လက်ရှိစီးရမည့်ကား',
                  bg: AppColors.brandLight,
                  fg: AppColors.brandHover,
                ),
            ],
          ),
          if (isTransfer) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.amberLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.swap_horiz,
                    size: 16,
                    color: AppColors.brandHover,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      transferText,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 2),
                width: 14,
                height: 14,
                decoration: const BoxDecoration(
                  color: AppColors.emerald,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isLastStep
                          ? 'မိမိစီးရမည့်နေရာ (သင့်တည်နေရာ)'
                          : st.isTrain
                          ? 'စီးရမည့်ဘူတာ'
                          : 'စီးရမည့်မှတ်တိုင်',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppColors.emeraldDark,
                      ),
                    ),
                    Text(
                      fromLabel,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (fromStop != null)
                      Text(
                        _stopSubtitle(fromStop),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.slate500,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          _walkingGuideCard(idx, fromStop),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 2),
                width: 14,
                height: 14,
                decoration: const BoxDecoration(
                  color: AppColors.rose,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'မိမိဆင်းရမည့်နေရာ',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppColors.rose,
                      ),
                    ),
                    Text(
                      toLabel,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (toStop != null)
                      Text(
                        _stopSubtitle(toStop),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.slate500,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// "road · township" subtitle so a same-named stop is clearly identified.
  String _stopSubtitle(BusStop s) {
    final road = s.roadMm.isNotEmpty ? s.roadMm : null;
    final township = s.townshipMm.isNotEmpty ? s.townshipMm : null;
    if (road != null && township != null && road != township) {
      return '$road · $township';
    }
    return road ?? township ?? '';
  }

  String _stopLabel(BusStop? stop, String fallback) {
    if (stop == null) return fallback;
    final parts = <String>[];
    if (stop.roadMm.isNotEmpty) parts.add(stop.roadMm);
    if (stop.townshipMm.isNotEmpty && stop.townshipMm != stop.roadMm) {
      parts.add(stop.townshipMm);
    }
    if (parts.isEmpty) return stop.nameMm;
    return '${stop.nameMm} (${parts.join(' · ')})';
  }

  /// Finds the best (shortest forward) contiguous leg from [fromStop] to
  /// [toStop] in [detailed]. Handles out-and-back routes where the same stop
  /// name appears multiple times by picking the smallest forward span, so a
  /// selection on the return leg still resolves to the correct segment.
  (int, int)? _findLeg(List<BusStop> detailed, String fromStop, String toStop) {
    final fromIdxs = <int>[];
    final toIdxs = <int>[];
    for (int i = 0; i < detailed.length; i++) {
      if (detailed[i].nameMm == fromStop) fromIdxs.add(i);
      if (detailed[i].nameMm == toStop) toIdxs.add(i);
    }
    if (fromIdxs.isEmpty || toIdxs.isEmpty) return null;
    int bestFrom = -1;
    int bestTo = -1;
    int bestLen = 1 << 30;
    for (final f in fromIdxs) {
      for (final t in toIdxs) {
        if (t > f && (t - f) < bestLen) {
          bestLen = t - f;
          bestFrom = f;
          bestTo = t;
        }
      }
    }
    if (bestFrom < 0) return null;
    return (bestFrom, bestTo);
  }

  /// Shows only the stops between the active step's board/alight stops
  /// (excludes the start and end markers).
  Widget _intermediateStops(PathStep active) {
    final detailed = active.route.stopsDetailed;
    final leg = _findLeg(detailed, active.fromStop, active.toStop);
    if (leg == null) return const SizedBox.shrink();
    final fromIdx = leg.$1;
    final toIdx = leg.$2;
    if (toIdx - fromIdx <= 1) {
      return const SizedBox.shrink();
    }
    final between = <BusStop>[];
    final seen = <String>{};
    for (int i = fromIdx + 1; i < toIdx; i++) {
      final s = detailed[i];
      if (seen.contains(s.nameMm)) continue;
      seen.add(s.nameMm);
      between.add(s);
    }
    if (between.isEmpty) return const SizedBox.shrink();

    // Same tracker source as hero/banner when a trip is active;
    // otherwise nearest-stop only counts as arrived within 300 m.
    final trip = _tripState;
    String? nextName;
    String? currentName;
    if (trip != null) {
      final view = tripProgressView([
        for (final stop in LocalStore.tripStopsOf(trip))
          stop['name']?.toString() ?? '',
      ], (trip['index'] as num?)?.toInt() ?? 0);
      nextName = view.nextStop;
      currentName = view.currentStop;
    } else {
      final progress = _progressForActive();
      if (progress != null && progress.currentDistance <= 0.3) {
        nextName = progress.next?.nameMm;
        currentName = progress.current.nameMm;
      }
    }

    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: UI.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.alt_route, size: 18, color: AppColors.brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ရောက်မည့်မှတ်တိုင်များ (${between.length})',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UI.label,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (int i = 0; i < between.length; i++) ...[
            _stopTimelineTile(
              stop: between[i],
              index: i + 1,
              last: i == between.length - 1,
              active: between[i].nameMm == nextName,
              arrived: between[i].nameMm == currentName,
            ),
          ],
        ],
      ),
    );
  }

  Widget _stopTimelineTile({
    required BusStop stop,
    required int index,
    required bool last,
    required bool active,
    required bool arrived,
  }) {
    final highlight = active || arrived;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 30,
            child: Column(
              children: [
                Container(
                  width: highlight ? 15 : 12,
                  height: highlight ? 15 : 12,
                  decoration: BoxDecoration(
                    color: active
                        ? AppColors.rose
                        : arrived
                        ? AppColors.emerald
                        : AppColors.slate300,
                    shape: BoxShape.circle,
                    boxShadow: active
                        ? [
                            BoxShadow(
                              color: AppColors.rose.withValues(alpha: 0.33),
                              blurRadius: 0,
                              spreadRadius: 5,
                            ),
                          ]
                        : null,
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(width: 2, color: AppColors.slate200),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.roseLight
                      : arrived
                      ? AppColors.emeraldLight
                      : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: highlight
                      ? Border.all(
                          color: active ? AppColors.rose : AppColors.emerald,
                          width: 1.1,
                        )
                      : null,
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0D000000),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 25,
                      height: 25,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: highlight ? Colors.white : AppColors.slate100,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$index',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: active
                              ? const Color(0xFFBE123C)
                              : AppColors.slate600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        stop.nameMm,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: highlight
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: active
                              ? const Color(0xFFBE123C)
                              : AppColors.text,
                        ),
                      ),
                    ),
                    if (active)
                      const Pill(
                        'နီးပြီ',
                        bg: Color(0xFFBE123C),
                        fg: Colors.white,
                        icon: Icons.near_me,
                      )
                    else if (arrived)
                      const Pill(
                        'ရောက်ပြီ',
                        bg: AppColors.emeraldDark,
                        fg: Colors.white,
                        icon: Icons.check,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
