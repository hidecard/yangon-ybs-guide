import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../data/trip_share.dart';
import '../util/app_log.dart' show logError;
import '../services/background_alert_service.dart' show stopTripTracking;
import '../services/local_store.dart';
import '../state/app_state.dart';
import 'mascot.dart';

/// App-wide trip bar, shown above the bottom navigation whenever a trip
/// is active. Displays the next stop, stops remaining and the distance
/// to it, plus an End Trip button.
///
/// Updates without polling: an initial read of the persisted trip state,
/// live `tripProgress` events pushed by the background service on every
/// tracking tick, and refreshes whenever [AppState.tripChangeCounter]
/// changes (a page started/ended a trip). No timer is used, which also
/// keeps widget tests free of pending-timer failures.
class TripBar extends StatefulWidget {
  const TripBar({super.key});

  @override
  State<TripBar> createState() => _TripBarState();
}

class _TripBarState extends State<TripBar> {
  Map<String, dynamic>? _payload;
  StreamSubscription<Map<String, dynamic>?>? _progressSub;
  int _seenCounter = -1;
  String _lastPushedKey = '';

  /// Monotonic id so a slow [_refresh] cannot overwrite a newer one
  /// (start-then-end quickly used to resurrect the bar).
  int _refreshGeneration = 0;

  /// Latched when a trip ends/completes: a background tick already in
  /// flight can still emit one active progress event afterwards, which
  /// must not resurrect the bar. Cleared only when a refresh (trip
  /// counter bump on start) confirms a persisted active trip.
  bool _endedLatch = false;
  bool _ending = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    try {
      _progressSub = FlutterBackgroundService().on('tripProgress').listen((
        event,
      ) {
        if (!mounted || event == null) return;
        _applyPayload(event, fromProgress: true);
      });
    } catch (e, st) {
      logError('TripBar.listen', e, st);
    }
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final generation = ++_refreshGeneration;
    final trip = await LocalStore.instance.getTripState();
    if (!mounted || generation != _refreshGeneration) return;
    _applyPayload(
      trip == null
          ? LocalStore.tripOverlayInactivePayload
          : LocalStore.tripOverlayPayload(trip),
    );
  }

  void _applyPayload(
    Map<String, dynamic> payload, {
    bool fromProgress = false,
  }) {
    final active = payload['tripActive'] == true;
    if (!mounted) return;
    if (active && fromProgress && _endedLatch) return;
    if (!active) {
      _endedLatch = true;
      // Forget what was last pushed to the overlay: re-starting the same
      // trip (same next stop/remaining/distance) must re-share, or the
      // overlay stays on its "waiting" text.
      _lastPushedKey = '';
    } else if (!fromProgress) {
      _endedLatch = false;
    }
    setState(() => _payload = active ? payload : null);
    if (active) {
      // Re-share to the floating overlay when progress actually changes,
      // so the overlay follows even if a service-side push was missed.
      final key =
          '${payload['nextStop']}|${payload['remaining']}|${payload['distanceMeters']}';
      if (key != _lastPushedKey) {
        _lastPushedKey = key;
        unawaited(_shareToOverlay(payload));
      }
    }
  }

  Future<void> _shareToOverlay(Map<String, dynamic> payload) async {
    try {
      if (await FlutterOverlayWindow.isActive()) {
        await FlutterOverlayWindow.shareData(payload);
      }
    } catch (e, st) {
      logError('TripBar.shareOverlay', e, st);
    }
  }

  Future<void> _shareTrip(Map<String, dynamic> payload) async {
    final text = buildTripShareText(
      nextStop: payload['nextStop']?.toString() ?? '',
      destination: payload['destination']?.toString() ?? '',
      remaining: (payload['remaining'] as num?)?.toInt() ?? 0,
      routeLabel: payload['routeLabel']?.toString() ?? '',
      distanceMeters: (payload['distanceMeters'] as num?)?.round(),
    );
    try {
      await const MethodChannel(
        'net.arkaryan.ybs_ai/share',
      ).invokeMethod('shareText', {'text': text});
    } catch (e, st) {
      logError('TripBar.shareTrip', e, st);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ပို့လို့ မရပါ။ ထပ်ကြိုးစားပါ။')),
      );
    }
  }

  Future<void> _endTrip() async {
    if (_ending) return; // double-tap guard
    setState(() => _ending = true);
    try {
      await stopTripTracking();
    } finally {
      if (mounted) setState(() => _ending = false);
    }
    if (!mounted) return;
    _endedLatch = true;
    _lastPushedKey = '';
    setState(() => _payload = null);
    context.read<AppState>().bumpTripCounter();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (state.tripChangeCounter != _seenCounter) {
      _seenCounter = state.tripChangeCounter;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
    final payload = _payload;
    if (payload == null) return const SizedBox.shrink();
    final s = state.strings;
    final distance = (payload['distanceMeters'] as num?)?.round();
    final distanceLabel = distance == null
        ? ''
        : distance < 1000
        ? '~$distance m'
        : '~${(distance / 1000).toStringAsFixed(1)} km';
    final remaining = (payload['remaining'] as num?)?.toInt() ?? 0;
    // Floating card matching the bottom-nav pill (12dp side margins,
    // rounded, shadow) instead of a full-width slab flush against it.
    // Two rows, actions inline: ~72dp tall instead of ~110dp, so it
    // obscures far less page content.
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      decoration: BoxDecoration(
        color: AppColors.brand,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.brand.withValues(alpha: 0.30),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
          child: Row(
            children: [
              const Mascot(pose: MascotPose.arrived, size: 44),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${s.nextStop}: ${payload['nextStop'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${s.stopsRemaining(remaining)}'
                      '${distanceLabel.isEmpty ? '' : ' • $distanceLabel'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'မိသားစုဆီ ပို့ရန်',
                onPressed: () => _shareTrip(payload),
                icon: const Icon(Icons.share, color: Colors.white, size: 18),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white24,
                  minimumSize: const Size(48, 48),
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: _ending ? null : _endTrip,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.white24,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(s.endTrip),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
