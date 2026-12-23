import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:provider/provider.dart';

import '../config.dart';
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

  @override
  void initState() {
    super.initState();
    _refresh();
    try {
      _progressSub = FlutterBackgroundService().on('tripProgress').listen((
        event,
      ) {
        if (!mounted || event == null) return;
        _applyPayload(event);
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
    final trip = await LocalStore.instance.getTripState();
    if (!mounted) return;
    _applyPayload(
      trip == null
          ? LocalStore.tripOverlayInactivePayload
          : LocalStore.tripOverlayPayload(trip),
    );
  }

  void _applyPayload(Map<String, dynamic> payload) {
    final active = payload['tripActive'] == true;
    if (!mounted) return;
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

  Future<void> _endTrip() async {
    await stopTripTracking();
    if (!mounted) return;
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
    return Material(
      color: AppColors.primary,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              // မောင်ဝါ rides along, pointing at the next stop.
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: ClipOval(
                  child: Image.asset(
                    MascotPose.wait.asset,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.navigation,
                      color: AppColors.brand,
                      size: 24,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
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
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${s.stopsRemaining(payload['remaining'] as int? ?? 0)}'
                      '${distance == null ? '' : ' • ~$distance m'}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: _endTrip,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.white24,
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
