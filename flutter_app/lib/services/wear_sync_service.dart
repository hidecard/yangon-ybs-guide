import 'package:flutter/services.dart';

import '../util/app_log.dart' show logError;

/// Phone-side sender for the Wear OS companion (feature 39).
///
/// Pushes the current trip payload (same shape as the floating
/// overlay) to the watch through the Android Wearable Data Layer,
/// implemented in MainActivity (`net.arkaryan.ybs_ai/wear` channel).
/// Best-effort: no watch / no Play services / web all fail silently —
/// the phone trip must never depend on the watch.
class WearSyncService {
  WearSyncService._();
  static final WearSyncService instance = WearSyncService._();

  static const _channel = MethodChannel('net.arkaryan.ybs_ai/wear');

  String _lastKey = '';

  Future<void> syncTrip(Map<String, dynamic> payload) async {
    final key =
        '${payload['tripActive']}|${payload['nextStop']}|'
        '${payload['remaining']}|${payload['destination']}';
    if (key == _lastKey) return;
    _lastKey = key;
    try {
      await _channel.invokeMethod<void>('syncTrip', <String, dynamic>{
        'active': payload['tripActive'] == true,
        'nextStop': payload['nextStop']?.toString() ?? '',
        'remaining': (payload['remaining'] as num?)?.toInt() ?? 0,
        'destination': payload['destination']?.toString() ?? '',
        'distanceMeters': (payload['distanceMeters'] as num?)?.toDouble(),
      });
    } catch (e, st) {
      // MissingPluginException on web/iOS, PlatformException when Play
      // services / a paired watch is unavailable. Never surface.
      logError('WearSyncService.syncTrip', e, st);
    }
  }
}
