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
import '../services/wear_sync_service.dart';
import '../state/app_state.dart';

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
    // Mirror trip state to the Wear OS companion (best-effort).
    unawaited(WearSyncService.instance.syncTrip(payload));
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
      remaining: payload['remaining'] as int? ?? 0,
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.navigation, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${s.nextStop}: ${payload['nextStop'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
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
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () => _shareTrip(payload),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white24,
                    ),
                    icon: const Icon(Icons.share, size: 16),
                    label: const Text('မိသားစုဆီ ပို့ရန်'),
                  ),
                  const SizedBox(width: 8),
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
            ],
          ),
        ),
      ),
    );
  }
}
