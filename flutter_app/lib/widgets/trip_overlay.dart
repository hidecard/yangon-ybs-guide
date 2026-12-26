import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import '../config.dart';
import '../util/app_log.dart' show logError;

/// Overlay window height in dp. The card fills it (10dp margin all
/// round): the old 118dp window around a ~84dp card left a full-width
/// transparent strip that silently blocked touches to the app below.
const double tripOverlayHeightDp = 104;

/// Shows the floating trip overlay with the package's standard window
/// configuration (draggable, pinned towards the top of the screen).
/// Callers are responsible for the Settings toggle + permission check
/// before calling this.

Future<void> showTripOverlay() async {
  // Already showing (trip restarted / page re-entered): keep the window
  // and its dragged position; the caller re-shares fresh data. Calling
  // showOverlay again reset it to the top.
  if (await FlutterOverlayWindow.isActive()) return;
  await FlutterOverlayWindow.showOverlay(
    // The plugin's initial window treats `height` as raw PIXELS, so pass
    // enough pixels for the dp height on a high-density screen; a
    // dp-sized value here clips the progress line. resizeOverlay below
    // converts from dp and trims the window to the exact height.
    height: 340,
    width: WindowSize.matchParent,
    alignment: OverlayAlignment.topCenter,
    flag: OverlayFlag.defaultFlag,
    overlayTitle: 'YBS AI ခရီးသွားနေသည်',
    overlayContent: 'နောက် မှတ်တိုင် အချက်အလက် ပြသနေသည်',
    enableDrag: true,
    positionGravity: PositionGravity.auto,
  );
  // Resize to the intended dp height once the overlay service is up —
  // calling resizeOverlay immediately after showOverlay can race the
  // service start and be silently dropped.
  unawaited(
    Future<void>.delayed(const Duration(milliseconds: 600), () async {
      try {
        // The trip may have ended (or the user closed the overlay) during
        // the delay — resizing a closed overlay can resurrect/error it.
        if (!await FlutterOverlayWindow.isActive()) return;
        await FlutterOverlayWindow.resizeOverlay(
          WindowSize.matchParent,
          tripOverlayHeightDp.toInt(),
          true,
        );
      } catch (e, st) {
        logError('showTripOverlay.resize', e, st);
      }
    }),
  );
}

/// Floating trip-progress overlay (flutter_overlay_window entry point:
/// `overlayMain` in main.dart).
///
/// IMPORTANT: this widget runs in the overlay's own isolate/engine, where
/// NO other plugins are registered (the plugin creates the engine without
/// GeneratedPluginRegistrant). It must therefore only use dart: libraries,
/// Flutter itself, and FlutterOverlayWindow's own channels — no
/// SharedPreferences / LocalStore / AppState here. All trip data arrives
/// via [FlutterOverlayWindow.overlayListener] (shareData payloads built by
/// LocalStore.tripOverlayPayload).
class TripOverlayWidget extends StatefulWidget {
  const TripOverlayWidget({super.key});

  @override
  State<TripOverlayWidget> createState() => _TripOverlayWidgetState();
}

class _TripOverlayWidgetState extends State<TripOverlayWidget> {
  StreamSubscription<dynamic>? _sub;
  String _nextStop = '';
  int _remaining = 0;
  double? _distanceMeters;
  String _destination = '';
  bool _hasData = false;

  @override
  void initState() {
    super.initState();
    _sub = FlutterOverlayWindow.overlayListener.listen(
      (event) {
        if (!mounted) return;
        if (event is Map) {
          final data = Map<String, dynamic>.from(
            event.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (data['tripActive'] == true) {
            setState(() {
              _hasData = true;
              _nextStop = data['nextStop']?.toString() ?? '';
              _remaining = (data['remaining'] as num?)?.toInt() ?? 0;
              _distanceMeters = (data['distanceMeters'] as num?)?.toDouble();
              _destination = data['destination']?.toString() ?? '';
            });
          } else {
            // Trip ended (or never started): close the overlay.
            FlutterOverlayWindow.closeOverlay();
          }
        }
      },
      onError: (Object e, StackTrace st) =>
          logError('TripOverlay.listener', e, st),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  String get _distanceLabel {
    final d = _distanceMeters;
    if (d == null) return '';
    if (d < 1000) return '~${d.round()} m';
    return '~${(d / 1000).toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    // Fixed-height window: unclamped system font scaling clipped the
    // progress line instead of growing the window.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Material(
        color: Colors.transparent,
        child: Container(
          margin: const EdgeInsets.all(10),
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x55000000),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: Color(0xFF059669),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.directions_bus,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'နောက် မှတ်တိုင်',
                      style: TextStyle(color: AppColors.slate300, fontSize: 12),
                    ),
                    Text(
                      _hasData ? _nextStop : 'ခရီးစဉ် အချက်အလက် စောင့်နေသည်...',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (_hasData)
                      Text(
                        [
                          'ကျန် $_remaining မှတ်တိုင်',
                          if (_distanceLabel.isNotEmpty) _distanceLabel,
                          if (_destination.isNotEmpty) '→ $_destination',
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.slate300,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'ပိတ်မည်',
                onPressed: () => FlutterOverlayWindow.closeOverlay(),
                icon: const Icon(
                  Icons.close,
                  color: AppColors.slate300,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
