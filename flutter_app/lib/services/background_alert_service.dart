import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:vibration/vibration.dart';

import '../util/app_log.dart' show logError, notificationIdFor;
import 'local_store.dart';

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

/// How often the background service checks the current GPS position
/// (used for arrival alerts). Kept modest so it works without draining
/// the battery noticeably.
const _pollInterval = Duration(seconds: 30);

/// Poll interval used when the user enabled the arrival battery-saver
/// setting (LocalStore.arrivalBatterySaver): fewer GPS wake-ups at the
/// cost of a slightly later alert.
const _batterySaverPollInterval = Duration(seconds: 90);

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
      content:
          'မှတ်တိုင်အနီးရောက်လျှင် အလိုအလျောက် သတိပေးပါမည်',
    );
  }

  final plugin = FlutterLocalNotificationsPlugin();
  final tts = FlutterTts();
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
  try {
    await tts.setLanguage('my-MM');
    await tts.setSpeechRate(0.9);
  } catch (e, st) {
    logError('BackgroundAlert.initTts', e, st);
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

  Future<void> fireAlert(
    String stopName,
    String detail, {
    bool preAlert = false,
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
    // Vibrate first (works even with screen off / app closed). The
    // pre-alert uses a single short buzz — it is a "get ready" nudge,
    // not the arrival itself.
    if (useVibration) {
      if (preAlert) {
        try {
          if (await Vibration.hasVibrator()) {
            Vibration.vibrate(duration: 250);
          }
        } catch (e, st) {
          logError('BackgroundAlert.preAlertVibrate', e, st);
        }
      } else {
        vibrateStrong();
      }
    }
    final body = preAlert
        ? '$stopName မှတ်တိုင် ၂ မှတ်တိုင်အလိုမှာ ရောက်နေပါပြီ — ပြင်ဆင်ထားပါ'
        : '$stopName မှတ်တိုင်အနီးရောက်ပါပြီ${detail.isNotEmpty ? '\n$detail' : ''}';
    try {
      await plugin.show(
        notificationIdFor('${preAlert ? 'prearrival' : 'arrival'}:$stopName'),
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
    if (useSound) {
      try {
        await tts.speak(
          preAlert
              ? '$stopName မှတ်တိုင် ၂ မှတ်တိုင်အလိုမှာ ရောက်နေပါပြီ၊ ပြင်ဆင်ထားပါ'
              : '$stopName မှတ်တိုင်အနီးရောက်ပါပြီ',
        );
      } catch (e, st) {
        logError('BackgroundAlert.speak', e, st);
      }
    }
  }

  // Arrival alerts are purely local: GPS position vs. the persisted
  // alert queue in LocalStore. No network/API polling is involved.
  //
  // The poll timer re-schedules itself after every tick instead of using
  // Timer.periodic, so the interval can honor the user's battery-saver
  // setting (re-read every cycle): _pollInterval normally,
  // _batterySaverPollInterval with the saver on.
  var stopped = false;
  Timer? pollTimer;

  Future<void> pollTick() async {
    // ---- Active arrival alert ----
    final alert = await LocalStore.instance.getBackgroundAlert();
    if (alert == null) {
      // Nothing left to monitor (queue drained and no legacy alert):
      // stop the foreground service instead of ticking every 30 s
      // forever with a stale notification (battery drain).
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
    try {
      await _wakeLockChannel.invokeMethod('acquire');
    } catch (e, st) {
      logError('BackgroundAlert.acquireWakeLock', e, st);
    }

    // Already fired once -> keep monitoring but don't re-alert.
    if (alert['alerted'] == true) return;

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

    // One-time "prepare" pre-alert: fires when the user first enters a
    // wider radius — 3× the arrival threshold, at least 600 m — so they
    // can get ready before the final arrival alert. The persisted
    // preAlerted flag (per queue item) makes it fire exactly once per
    // stop; it is skipped when the user is already inside the arrival
    // threshold (the final alert below handles that case).
    final preAlertKm = math.max(thresholdKm * 3, 0.6);
    if (alert['preAlerted'] != true && d <= preAlertKm && d > thresholdKm) {
      await fireAlert(
        alert['stopName']?.toString() ?? '',
        alert['detail']?.toString() ?? '',
        preAlert: true,
      );
      await LocalStore.instance.markBackgroundAlertPreAlerted();
    }

    if (d <= thresholdKm) {
      await fireAlert(
        alert['stopName']?.toString() ?? '',
        alert['detail']?.toString() ?? '',
      );
      // Move to the next queued stop so every stop can be announced while
      // the app is backgrounded, instead of stopping after the first alert.
      await LocalStore.instance.advanceBackgroundAlertQueue();
    }
  }

  Future<void> schedulePoll() async {
    if (stopped) return;
    final saver = await LocalStore.instance.arrivalBatterySaver();
    pollTimer = Timer(
      saver ? _batterySaverPollInterval : _pollInterval,
      () async {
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
      },
    );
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

/// Stops the background service and clears the persisted alert.
Future<void> stopBackgroundAlert() async {
  await LocalStore.instance.clearBackgroundAlert();
  // Stop the foreground service when there is no active arrival alert. This
  // keeps GPS, wake-lock, and foreground-notification work opt-in and avoids
  // draining the battery while the user is not tracking a trip.
  final service = FlutterBackgroundService();
  if (await service.isRunning()) {
    service.invoke('stopService');
  }
}
