import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart'
    hide NotificationVisibility;
import 'package:geolocator/geolocator.dart';
import 'package:vibration/vibration.dart';

import '../data/announcement_gate.dart';
import '../data/trip_progress.dart';
import '../util/app_log.dart' show logError, notificationIdFor;
import 'local_store.dart';
import 'voice_service.dart';

/// Vibration pattern used for the arrival alert (ms): vibrate, pause, repeat.
const _vibratePattern = [0, 400, 150, 400, 150, 400, 150, 400];

/// Native channel used to acquire/release a wake lock + turn the screen on
/// so the arrival alert (vibration + notification) is delivered even when the
/// device is asleep (screen off or app closed).
const _wakeLockChannel = MethodChannel('net.arkaryan.ybs_ai/wakelock');

Future<void> _releaseWakeLock() async {
  try {
    await _wakeLockChannel.invokeMethod('release');
  } catch (e, st) {
    logError('BackgroundAlert.releaseWakeLock', e, st);
  }
}

/// Pushes a trip-progress payload to the floating overlay (if it is open).
/// Best-effort: the overlay is a cosmetic extra — the trip works fully
/// without it — so failures are logged, never thrown. The plugin relays
/// the message between isolates, so this works from both the UI isolate
/// (trip start/end, trip bar) and this service isolate (per-tick updates).
Future<void> _pushOverlayData(Map<String, dynamic> payload) async {
  try {
    await FlutterOverlayWindow.shareData(payload);
  } catch (e, st) {
    logError('BackgroundAlert.overlayShareData', e, st);
  }
}

double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const R = 6371.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return R * c;
}

@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  // Android foreground service notification (keeps the service alive even
  // when the app is closed / screen is off).
  if (service is AndroidServiceInstance) {
    service.on('setAsForeground').listen((e) async {
      await service.setAsForegroundService();
    });
    service.on('setAsBackground').listen((e) async {
      await service.setAsBackgroundService();
    });
    service.on('stopService').listen((e) async {
      await _releaseWakeLock();
      await service.stopSelf();
    });

    await service.setAsForegroundService();
    service.setForegroundNotificationInfo(
      title: 'YBS AI သတိပေး အလုပ်လုပ်နေသည်',
      content: 'မှတ်တိုင်အနီးရောက်လျှင် အလိုအလျောက် သတိပေးပါမည်',
    );
  }

  final plugin = FlutterLocalNotificationsPlugin();
  // No FlutterTts here: VoiceService is the sole owner of the device
  // voice in this isolate. A second instance steals the shared
  // 'flutter_tts' method handler and its setup reset the language
  // VoiceService had chosen.
  try {
    // Explicitly use the launcher icon (the logo) as the default small icon.
    await plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
  } catch (e, st) {
    logError('BackgroundAlert.initNotifications', e, st);
  }

  Future<void> vibrateStrong() async {
    try {
      if (await Vibration.hasVibrator()) {
        // Strong, repeating pattern so it's noticeable when not looking.
        Vibration.vibrate(pattern: _vibratePattern, repeat: -1);
        // Keep re-triggering for devices that ignore `repeat`, so the alert
        // doesn't stop after a single burst while the screen is off.
        for (int i = 0; i < 3; i++) {
          await Future.delayed(const Duration(milliseconds: 1400));
          if (await Vibration.hasVibrator()) {
            Vibration.vibrate(pattern: _vibratePattern);
          }
        }
        Vibration.cancel();
      }
    } catch (e, st) {
      logError('BackgroundAlert.vibrate', e, st);
    }
  }

  /// Standalone arrival alert: the user's destination stop is near.
  /// Spoken at most once per queued alert ([alertId] dedupe key).
  Future<void> fireAlert(
    String stopName,
    String detail, {
    String alertId = '',
  }) async {
    final mode = await LocalStore.instance.arrivalAlertMode();
    // Respect the vibration master switch, like the foreground
    // NotifyService does — previously background alerts vibrated even
    // when the user had turned vibration off in Settings.
    final vibrationOn = await LocalStore.instance.vibrationEnabled();
    final useSound = mode != LocalStore.alertModeVibration;
    final useVibration = mode != LocalStore.alertModeSound && vibrationOn;
    // Wake the screen through the native wake-lock channel when supported;
    // the notification itself remains a regular heads-up notification.
    try {
      await _wakeLockChannel.invokeMethod('wakeScreen');
    } catch (e, st) {
      logError('BackgroundAlert.wakeScreen', e, st);
    }
    if (useVibration) vibrateStrong();
    final body =
        destinationNearPhrase(stopName) +
        (detail.isNotEmpty ? '\n$detail' : '');
    try {
      await plugin.show(
        notificationIdFor('arrival:$stopName'),
        'YBS AI',
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            // On Android 8+ the channel decides whether the notification
            // vibrates, so post to the vibrating or silent channel based
            // on the same useVibration flag that gates Vibration.vibrate.
            LocalStore.arrivalChannelId(useVibration),
            LocalStore.arrivalChannelName(useVibration),
            channelDescription: 'Notifies when approaching a bus stop',
            importance: Importance.max,
            priority: Priority.max,
            enableVibration: useVibration,
            // Use a high-priority heads-up notification without hijacking the
            // user's screen with a full-screen intent.
            category: AndroidNotificationCategory.navigation,
            visibility: NotificationVisibility.public,
            playSound: useSound,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentSound: useSound,
          ),
        ),
      );
    } catch (e, st) {
      logError('BackgroundAlert.showNotification', e, st);
    }
    if (useSound && await LocalStore.instance.voiceAnnouncementsEnabled()) {
      try {
        await VoiceService.instance.speakOncePhrases(
          [destinationNearPhrase(stopName)],
          dedupeKey: standaloneAlertAnnouncementKey(
            alertId.isEmpty ? stopName : alertId,
          ),
        );
      } catch (e, st) {
        logError('BackgroundAlert.speak', e, st);
      }
    }
  }

  /// Restores the foreground notification to the generic alert text after
  /// a trip ends while an arrival alert is still being monitored.
  void restoreAlertNotification() {
    if (service is AndroidServiceInstance) {
      service.setForegroundNotificationInfo(
        title: 'YBS AI သတိပေး အလုပ်လုပ်နေသည်',
        content: 'မှတ်တိုင်အနီးရောက်လျှင် အလိုအလျောက် သတိပေးပါမည်',
      );
    }
  }

  /// Speaks one trip announcement (arrived+next, or destination near)
  /// respecting alert mode + voice setting, deduped by [dedupeKey]
  /// across isolates. Heads-up notification only for destination
  /// events — intermediate stops just update the persistent
  /// notification, so nothing pops or repeats every stop.
  Future<void> announceTrip(
    List<String> phrases, {
    required String dedupeKey,
    bool headsUp = false,
  }) async {
    final mode = await LocalStore.instance.arrivalAlertMode();
    final vibrationOn = await LocalStore.instance.vibrationEnabled();
    final useSound = mode != LocalStore.alertModeVibration;
    final useVibration = mode != LocalStore.alertModeSound && vibrationOn;
    if (headsUp) {
      try {
        await _wakeLockChannel.invokeMethod('wakeScreen');
      } catch (e, st) {
        logError('BackgroundAlert.tripWakeScreen', e, st);
      }
      if (useVibration) vibrateStrong();
      try {
        await plugin.show(
          notificationIdFor('trip:$dedupeKey'),
          'YBS AI',
          phrases.join(' '),
          NotificationDetails(
            android: AndroidNotificationDetails(
              LocalStore.arrivalChannelId(useVibration),
              LocalStore.arrivalChannelName(useVibration),
              channelDescription: 'Notifies when approaching a bus stop',
              importance: Importance.max,
              priority: Priority.max,
              enableVibration: useVibration,
              category: AndroidNotificationCategory.navigation,
              visibility: NotificationVisibility.public,
              playSound: useSound,
            ),
            iOS: DarwinNotificationDetails(
              presentAlert: true,
              presentSound: useSound,
            ),
          ),
        );
      } catch (e, st) {
        logError('BackgroundAlert.tripShowNotification', e, st);
      }
    }
    if (useSound && await LocalStore.instance.voiceAnnouncementsEnabled()) {
      try {
        await VoiceService.instance.speakOncePhrases(
          phrases,
          dedupeKey: dedupeKey,
        );
      } catch (e, st) {
        logError('BackgroundAlert.tripSpeak', e, st);
      }
    }
  }

  /// One trip-mode tracking step: compares the current position with the
  /// next unpassed stop of the persisted trip, advances/announces as
  /// needed, refreshes the persistent notification + floating overlay,
  /// and completes the trip at the final stop.
  Future<void> tripTick(Position pos, Map<String, dynamic> trip) async {
    final stops = LocalStore.tripStopsOf(trip);
    if (stops.isEmpty) {
      await LocalStore.instance.clearTripState();
      await _pushOverlayData(LocalStore.tripOverlayInactivePayload);
      service.invoke('tripProgress', LocalStore.tripOverlayInactivePayload);
      return;
    }
    var index = (trip['index'] as num?)?.toInt() ?? 0;
    if (index < 0) index = 0;
    if (index >= stops.length) index = stops.length - 1;
    final announced = (trip['announced'] as num?)?.toInt() ?? -1;
    final tripId = trip['tripId']?.toString() ?? 'legacy';
    final thresholdKm =
        (await LocalStore.instance.arrivalAlertDistanceMeters()) / 1000.0;
    final preKm = math.max(thresholdKm * 3, 0.6);

    var target = stops[index];
    var dKm = _haversineKm(
      pos.latitude,
      pos.longitude,
      (target['lat'] as num).toDouble(),
      (target['lng'] as num).toDouble(),
    );

    // Exactly three announcements, each once (announcement_gate.dart):
    // arrived X + next Y, destination near, arrived destination.
    final decision = decideTripAnnouncement(
      index: index,
      stopCount: stops.length,
      distanceKm: dKm,
      thresholdKm: thresholdKm,
      preKm: preKm,
    );
    switch (decision) {
      case TripAnnouncement.arrivedDestination:
        await announceTrip(
          [arrivedPhrase(target['name']?.toString() ?? '')],
          dedupeKey: arrivedAnnouncementKey(tripId, index),
          headsUp: true,
        );
        await LocalStore.instance.clearTripState();
        await _pushOverlayData(LocalStore.tripOverlayInactivePayload);
        service.invoke('tripProgress', LocalStore.tripOverlayInactivePayload);
        restoreAlertNotification();
        return;
      case TripAnnouncement.arrived:
        final next = stops[index + 1];
        await announceTrip([
          arrivedPhrase(target['name']?.toString() ?? ''),
          nextStopPhrase(next['name']?.toString() ?? ''),
        ], dedupeKey: arrivedAnnouncementKey(tripId, index));
        index += 1;
        target = stops[index];
        dKm = _haversineKm(
          pos.latitude,
          pos.longitude,
          (target['lat'] as num).toDouble(),
          (target['lng'] as num).toDouble(),
        );
      case TripAnnouncement.destinationNear:
        await announceTrip(
          [destinationNearPhrase(target['name']?.toString() ?? '')],
          dedupeKey: destinationNearAnnouncementKey(tripId),
          headsUp: true,
        );
      case TripAnnouncement.none:
        break;
    }

    await LocalStore.instance.updateTripProgress(
      index: index,
      announced: announced,
      distanceMeters: dKm * 1000,
    );

    // Persistent notification: live trip progress.
    if (service is AndroidServiceInstance) {
      final remaining = tripProgressView([
        for (final s in stops) s['name']?.toString() ?? '',
      ], index).remaining;
      final meters = (dKm * 1000).round();
      service.setForegroundNotificationInfo(
        title: 'YBS AI ခရီးသွားနေသည်',
        content:
            'နောက် မှတ်တိုင်: ${target['name']?.toString() ?? ''} • ကျန် $remaining မှတ်တိုင် • ~$meters m',
      );
    }
    final progressPayload = LocalStore.tripOverlayPayload(<String, dynamic>{
      ...trip,
      'index': index,
      'announced': announced,
      'distanceMeters': dKm * 1000,
    });
    await _pushOverlayData(progressPayload);
    service.invoke('tripProgress', progressPayload);
  }

  // Arrival alerts and trip tracking are purely local: GPS position vs.
  // the persisted alert queue / trip state in LocalStore. No network/API
  // polling is involved.
  //
  // The poll timer re-schedules itself after every tick instead of using
  // Timer.periodic, so the interval can honor the user's settings
  // (re-read every cycle): the GPS poll-interval choice from Settings,
  // stretched by battery-saver mode when that is on.
  var stopped = false;
  Timer? pollTimer;

  Future<void> pollTick() async {
    final trip = await LocalStore.instance.getTripState();
    final alert = await LocalStore.instance.getBackgroundAlert();
    if (trip == null && alert == null) {
      // Nothing left to monitor (queue drained, no legacy alert, no trip):
      // stop the foreground service instead of ticking forever with a
      // stale notification (battery drain).
      stopped = true;
      pollTimer?.cancel();
      await _releaseWakeLock();
      if (service is AndroidServiceInstance) {
        try {
          await service.stopSelf();
        } catch (e, st) {
          logError('BackgroundAlert.stopSelf', e, st);
        }
      }
      return;
    }
    // Legacy single alert that already fired, with no trip to track:
    // as before, no GPS work is done at all.
    if (trip == null && alert != null && alert['alerted'] == true) return;

    try {
      await _wakeLockChannel.invokeMethod('acquire');
    } catch (e, st) {
      logError('BackgroundAlert.acquireWakeLock', e, st);
    }

    Position? pos;
    try {
      pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
    } catch (e, st) {
      logError('BackgroundAlert.getCurrentPosition', e, st);
      try {
        pos = await Geolocator.getLastKnownPosition();
      } catch (e2, st2) {
        logError('BackgroundAlert.getLastKnownPosition', e2, st2);
      }
    }
    if (pos == null) return;

    // Trip tracking first: it may complete and clear the trip, which does
    // not affect the independent arrival-alert queue below.
    if (trip != null) {
      try {
        await tripTick(pos, trip);
      } catch (e, st) {
        logError('BackgroundAlert.tripTick', e, st);
      }
    }

    // ---- Active arrival alert (logic unchanged) ----
    if (alert == null) return;

    // Already fired once -> keep monitoring but don't re-alert.
    if (alert['alerted'] == true) return;

    // Guarded parsing (previously hard casts): a persisted alert missing
    // lat/lng (or holding a mistyped value) is skipped for this poll
    // instead of throwing inside the timer on every 30s tick.
    final alertLat = alert['lat'];
    final alertLng = alert['lng'];
    if (alertLat is! num || alertLng is! num) return;

    final d = _haversineKm(
      pos.latitude,
      pos.longitude,
      alertLat.toDouble(),
      alertLng.toDouble(),
    );

    // Honor the user's arrival-distance setting (100–500 m, stored by the
    // settings page) instead of a fixed threshold; read per tick so a
    // settings change takes effect without restarting the service.
    final thresholdKm =
        (await LocalStore.instance.arrivalAlertDistanceMeters()) / 1000.0;

    if (d <= thresholdKm) {
      await fireAlert(
        alert['stopName']?.toString() ?? '',
        alert['detail']?.toString() ?? '',
        alertId: alert['id']?.toString() ?? '',
      );
      // Move to the next queued stop so every stop can be announced while
      // the app is backgrounded, instead of stopping after the first alert.
      await LocalStore.instance.advanceBackgroundAlertQueue();
    }
  }

  Future<void> schedulePoll() async {
    if (stopped) return;
    // GPS poll interval: the user's Settings choice (15/30/60/90 s,
    // default 30 s — the historical fixed interval). Battery-saver mode
    // stretches the chosen value: 3×, at least 90 s (the historical saver
    // interval, so the default combination behaves exactly as before),
    // and at most 180 s.
    final chosen = await LocalStore.instance.arrivalPollSeconds();
    var seconds = chosen;
    if (await LocalStore.instance.arrivalBatterySaver()) {
      seconds = math.min(math.max(chosen * 3, 90), 180);
    }
    pollTimer = Timer(Duration(seconds: seconds), () async {
      // Guard the tick so one unexpected failure can neither kill the
      // polling loop nor leave an unhandled async error (the old
      // Timer.periodic kept firing after a throwing tick; preserve
      // that resilience here).
      try {
        await pollTick();
      } catch (e, st) {
        logError('BackgroundAlert.pollTick', e, st);
      }
      await schedulePoll();
    });
  }

  await schedulePoll();
}

/// Initializes the background service (configuration only; does not start it).
Future<void> initBackgroundAlertService() async {
  final service = FlutterBackgroundService();

  const androidChannel = AndroidNotificationChannel(
    'ybs_bg',
    'Background Service',
    description:
        'Keeps an explicitly enabled arrival alert running in the background',
    importance: Importance.low,
  );

  final flutterLocalNotifications = FlutterLocalNotificationsPlugin();
  await flutterLocalNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(androidChannel);

  // Arrival alert channels: use MAX importance for prominent heads-up
  // alerts. Two channels (vibrating / silent) because on Android 8+
  // vibration is a channel property frozen at creation — posting code
  // picks the channel matching the user's vibration setting. The legacy
  // 'ybs_arrival' channel is no longer created or posted to (NotifyService
  // deletes it on init).
  await flutterLocalNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(
        AndroidNotificationChannel(
          LocalStore.arrivalChannelVib,
          'Arrival Alerts',
          description: 'Notifies when approaching a bus stop',
          importance: Importance.max,
          enableVibration: true,
          vibrationPattern: LocalStore.arrivalVibrationPattern,
        ),
      );
  await flutterLocalNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(
        const AndroidNotificationChannel(
          LocalStore.arrivalChannelNoVib,
          'Arrival Alerts (No Vibration)',
          description: 'Notifies when approaching a bus stop',
          importance: Importance.max,
          enableVibration: false,
        ),
      );

  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: onStart,
      // Opt-in only (restores the behaviour documented in CHANGELOG 3.3.3 /
      // README): configuration must not start the service on app launch or
      // on boot. It is started explicitly by startBackgroundAlertQueue()
      // when the user enables an arrival alert.
      autoStart: false,
      autoStartOnBoot: false,
      isForegroundMode: true,
      notificationChannelId: 'ybs_bg',
      initialNotificationTitle: 'YBS AI',
      initialNotificationContent: 'သတိပေး ဝန်ဆောင်မှု အလုပ်လုပ်နေသည်',
      foregroundServiceNotificationId: 888,
    ),
    iosConfiguration: IosConfiguration(
      autoStart: false,
      onForeground: onStart,
      onBackground: onIosBackground,
    ),
  );
}

@pragma('vm:entry-point')
Future<bool> onIosBackground(ServiceInstance service) async {
  // iOS background execution; monitoring handled by the same onStart logic.
  onStart(service);
  return true;
}

/// Starts (or restarts) the background service with an active alert.
/// If the service is already running, we simply persist the alert and signal
/// the running instance to keep going — there is no need to restart it.
Future<void> startBackgroundAlert({
  required String stopName,
  required double lat,
  required double lng,
  String detail = '',
}) async {
  await startBackgroundAlertQueue([
    {'stopName': stopName, 'lat': lat, 'lng': lng, 'detail': detail},
  ]);
}

Future<void> startBackgroundAlertQueue(
  List<Map<String, dynamic>> alerts,
) async {
  await LocalStore.instance.saveBackgroundAlertQueue(alerts);
  final service = FlutterBackgroundService();
  if (!await service.isRunning()) {
    await service.startService();
  }
}

/// Clears the persisted alert, and stops the background service unless a
/// trip is still being tracked. Trip tracking and the arrival-alert queue
/// share this one service: stopping it for the alert alone (leaving the
/// plan page, final-stop arrival) froze the trip bar/overlay and the trip
/// never completed. Mirrors the guard in [stopTripTracking].
Future<void> stopBackgroundAlert() async {
  await LocalStore.instance.clearBackgroundAlert();
  if (await LocalStore.instance.getTripState() != null) return;
  final service = FlutterBackgroundService();
  if (await service.isRunning()) {
    service.invoke('stopService');
  }
}

/// Starts trip mode: persists the plan's full ordered stop sequence and
/// makes sure the background service is running so [onStart]'s poll loop
/// tracks it (announcing upcoming stops, updating the persistent
/// notification and the floating overlay) even with the app closed.
///
/// [stops] entries are {'name', 'lat', 'lng', 'kind'} maps — see
/// LocalStore.saveTripState. Trip tracking and the arrival-alert queue
/// are independent: starting one never disturbs the other.
Future<void> startTripTracking(
  List<Map<String, dynamic>> stops, {
  required String destinationName,
  String routeLabel = '',
}) async {
  await LocalStore.instance.saveTripState(
    stops,
    destinationName: destinationName,
    routeLabel: routeLabel,
  );
  final trip = await LocalStore.instance.getTripState();
  if (trip != null) {
    await _pushOverlayData(LocalStore.tripOverlayPayload(trip));
  }
  final service = FlutterBackgroundService();
  if (!await service.isRunning()) {
    await service.startService();
  }
}

/// Ends trip mode: clears the persisted trip, closes the floating overlay,
/// and stops the background service — unless an arrival alert is still
/// being monitored, in which case the service keeps running for it.
Future<void> stopTripTracking() async {
  await LocalStore.instance.clearTripState();
  await _pushOverlayData(LocalStore.tripOverlayInactivePayload);
  try {
    await FlutterOverlayWindow.closeOverlay();
  } catch (e, st) {
    logError('TripOverlay.closeOnStop', e, st);
  }
  if (await LocalStore.instance.getBackgroundAlert() == null) {
    final service = FlutterBackgroundService();
    if (await service.isRunning()) {
      service.invoke('stopService');
    }
  }
}
