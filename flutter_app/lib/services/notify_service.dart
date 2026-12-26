import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:vibration/vibration.dart';
import '../data/daily_tips.dart';
import '../util/app_log.dart' show logError, logInfo, notificationIdFor;
import 'local_store.dart';
import 'voice_service.dart';

/// Local arrival alert: vibration + system notification + Burmese TTS.
/// Mirrors triggerArrivalNotify() in the web app.
class NotifyService {
  NotifyService._();
  static final NotifyService instance = NotifyService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  // No FlutterTts here on purpose: constructing one steals the shared
  // 'flutter_tts' method handler from VoiceService (the sole owner of
  // the device voice) and its setup used to reset the language/rate
  // VoiceService had chosen.
  bool _inited = false;
  bool _dailyTipsChecked = false;
  Future<void>? _initFuture;

  /// Best-effort and time-boxed: a platform call that never returns
  /// (seen with TTS engines that have no Myanmar voice) must not hang
  /// startup or an announcement. The underlying setup keeps running in
  /// the background; a later call reuses it instead of starting over.
  Future<void> init() async {
    if (_inited) return;
    _initFuture ??= _doInit();
    try {
      await _initFuture!.timeout(const Duration(seconds: 8));
    } catch (e, st) {
      logError('NotifyService.init', e, st);
      // A real failure may succeed on a later attempt; a timeout means
      // setup is still running, so keep sharing that future.
      if (e is! TimeoutException) _initFuture = null;
    }
    // Re-arm daily tips once per app run so the 30-day window keeps
    // rolling for users who opted in.
    if (_inited && !_dailyTipsChecked) {
      _dailyTipsChecked = true;
      try {
        if (await LocalStore.instance.dailyTipEnabled()) {
          await scheduleDailyTips();
        }
      } catch (e, st) {
        logError('NotifyService.dailyTipRearm', e, st);
      }
    }
  }

  Future<void> _doInit() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: ios),
    );
    // On Android 8+ a notification only shows if its channel exists. Create
    // the channels up-front (with the logo icon) so arrival + admin alerts
    // are never silently dropped.
    try {
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      // Two arrival channels: on Android 8+ vibration is a channel property
      // frozen at creation, so the vibration setting is honored by posting
      // to the vibrating or the silent channel (see LocalStore).
      final arrivalVib = AndroidNotificationChannel(
        LocalStore.arrivalChannelVib,
        'Arrival Alerts',
        description: 'Notifies when approaching a bus stop',
        importance: Importance.max,
        enableVibration: true,
        vibrationPattern: LocalStore.arrivalVibrationPattern,
      );
      const arrivalNoVib = AndroidNotificationChannel(
        LocalStore.arrivalChannelNoVib,
        'Arrival Alerts (No Vibration)',
        description: 'Notifies when approaching a bus stop',
        importance: Importance.max,
        enableVibration: false,
      );
      await androidPlugin?.createNotificationChannel(arrivalVib);
      await androidPlugin?.createNotificationChannel(arrivalNoVib);
      const dailyTip = AndroidNotificationChannel(
        dailyTipChannel,
        'Daily YBS Tips',
        description: 'One useful YBS tip every morning (opt-in)',
        importance: Importance.defaultImportance,
      );
      await androidPlugin?.createNotificationChannel(dailyTip);
    } catch (e, st) {
      logError('NotifyService.initChannels', e, st);
    }
    // Remove the legacy 'ybs_arrival' channel: nothing posts to it anymore,
    // and its frozen settings (vibration always on) would otherwise linger
    // in the phone's system notification settings.
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.deleteNotificationChannel(LocalStore.legacyArrivalChannel);
    } catch (e, st) {
      logError('NotifyService.deleteLegacyChannel', e, st);
    }
    _inited = true;
  }

  /// Requests POST_NOTIFICATIONS (Android 13+) and returns whether
  /// notifications are actually enabled afterwards. Android only shows
  /// the system dialog once; after a denial this returns false without
  /// a dialog, so callers must offer [openNotificationSettings].
  Future<bool> requestPermission() async {
    await init();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final granted = await android?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      if (granted != null) return granted;
      return await notificationsEnabled();
    } catch (e, st) {
      logError('NotifyService.requestPermission', e, st);
      return false;
    }
  }

  Future<bool> notificationsEnabled() async {
    await init();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return await android?.areNotificationsEnabled() ?? true;
    } catch (e, st) {
      logError('NotifyService.notificationsEnabled', e, st);
      return false;
    }
  }

  /// Opens this app's system notification settings (the only way back
  /// after the user denied POST_NOTIFICATIONS once).
  Future<bool> openNotificationSettings() async {
    try {
      await const MethodChannel(
        'net.arkaryan.ybs_ai/app_settings',
      ).invokeMethod<void>('openNotificationSettings');
      return true;
    } catch (e, st) {
      logError('NotifyService.openNotificationSettings', e, st);
      return false;
    }
  }

  Future<void> speak(String text) async {
    // Voice does not depend on notification init; awaiting it here
    // used to delay (or, when init hung, swallow) announcements.
    await VoiceService.instance.speak(text);
  }

  /// Speaks the test sentence and returns the verified outcome so
  /// Settings can tell the user honestly whether audio played.
  Future<VoiceTestResult> speakTest() {
    return VoiceService.instance.testVoice();
  }

  static const String dailyTipChannel = 'ybs_daily_tip';
  static const int _dailyTipBaseId = 9100;
  static const int _dailyTipDays = 30;

  /// Schedules the next 30 daily tips (08:00 local, rotating text).
  /// Inexact scheduling: no exact-alarm permission needed, delivery
  /// may drift a few minutes — fine for a morning tip. Returns false
  /// when notification permission is not granted.
  Future<bool> scheduleDailyTips() async {
    await init();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final granted = await android?.areNotificationsEnabled() ?? true;
      if (!granted) return false;
      await cancelDailyTips();
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          dailyTipChannel,
          'Daily YBS Tips',
          channelDescription: 'One useful YBS tip every morning (opt-in)',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
      );
      final times = nextDailyTipTimes(DateTime.now(), count: _dailyTipDays);
      for (var i = 0; i < times.length; i++) {
        // TZDateTime.from preserves the instant; tz.UTC avoids needing
        // the device time-zone name (no extra plugin).
        final when = tz.TZDateTime.from(times[i], tz.UTC);
        await _plugin.zonedSchedule(
          _dailyTipBaseId + i,
          'YBS AI — နေ့စဉ် အကြံလေး',
          dailyTipForDate(times[i]),
          when,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      }
      return true;
    } catch (e, st) {
      logError('NotifyService.scheduleDailyTips', e, st);
      return false;
    }
  }

  Future<void> cancelDailyTips() async {
    try {
      for (var i = 0; i < _dailyTipDays; i++) {
        await _plugin.cancel(_dailyTipBaseId + i);
      }
    } catch (e, st) {
      logError('NotifyService.cancelDailyTips', e, st);
    }
  }

  Future<void> triggerArrival(String message) async {
    await init();
    final mode = await LocalStore.instance.arrivalAlertMode();
    final useSound = mode != LocalStore.alertModeVibration;
    final useVibration = mode != LocalStore.alertModeSound;
    // Effective vibration = alert mode AND the master vibration switch.
    // This drives both the Vibration.vibrate call and the choice of
    // notification channel (the channel is what makes Android itself
    // vibrate for the notification on Android 8+).
    final vibrationEnabled = await LocalStore.instance.vibrationEnabled();
    final effectiveVibration = useVibration && vibrationEnabled;
    try {
      final hasVib = await Vibration.hasVibrator();
      if (effectiveVibration && hasVib) {
        Vibration.vibrate(pattern: [0, 200, 120, 200]);
      }
    } catch (e, st) {
      logError('NotifyService.vibrate', e, st);
    }
    try {
      await _plugin.show(
        notificationIdFor('arrival:$message'),
        'YBS AI',
        message,
        NotificationDetails(
          android: AndroidNotificationDetails(
            LocalStore.arrivalChannelId(effectiveVibration),
            LocalStore.arrivalChannelName(effectiveVibration),
            channelDescription: 'Notifies when approaching a bus stop',
            importance: Importance.high,
            priority: Priority.high,
            playSound: useSound,
            enableVibration: effectiveVibration,
          ),
          iOS: DarwinNotificationDetails(presentSound: useSound),
        ),
      );
    } catch (e, st) {
      logError('NotifyService.showNotification', e, st);
    }
    if (useSound && await LocalStore.instance.voiceAnnouncementsEnabled()) {
      // Fire-and-forget is intended (notification/vibration already
      // fired), but log the verified outcome instead of dropping it:
      // VoiceService serializes announcements, so back-to-back alerts
      // queue instead of cutting each other off.
      unawaited(
        VoiceService.instance.speakWithResult(message).then((result) {
          if (!result.ok) {
            logInfo(
              'NotifyService.triggerArrival.voice',
              'not played: ${result.outcome} via ${result.route}',
            );
          }
        }),
      );
    }
  }
}
