import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:vibration/vibration.dart';
import '../util/app_log.dart' show logError, notificationIdFor;
import 'local_store.dart';

/// Picks a Burmese voice on the device TTS engine. Engines report the
/// language under different tags ('my-MM', 'my', 'mya'), so ask the engine
/// what it has instead of assuming one tag. Returns true when a Burmese
/// language was selected.
Future<bool> setupBurmeseTts(FlutterTts tts) async {
  try {
    final languages = await tts.getLanguages;
    final tags = <String>[
      for (final l in (languages as List? ?? const [])) l.toString(),
    ];
    final burmese = tags.where((t) {
      final lower = t.toLowerCase();
      return lower == 'my' ||
          lower.startsWith('my-') ||
          lower.startsWith('my_') ||
          lower == 'mya' ||
          lower.startsWith('mya-') ||
          lower.startsWith('mya_');
    }).toList();
    for (final tag in [...burmese, 'my-MM', 'my']) {
      final result = await tts.setLanguage(tag);
      // Android returns 1 (LANG_AVAILABLE) or 2 (LANG_COUNTRY_AVAILABLE)
      // on success, 0/-1/-2 when the language data is missing.
      if (result == 1 || result == 2 || result == true) {
        await tts.setSpeechRate(0.9);
        await tts.setVolume(1.0);
        return true;
      }
    }
  } catch (e, st) {
    logError('setupBurmeseTts', e, st);
  }
  return false;
}

/// Local arrival alert: vibration + system notification + Burmese TTS.
/// Mirrors triggerArrivalNotify() in the web app.
class NotifyService {
  NotifyService._();
  static final NotifyService instance = NotifyService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterTts _tts = FlutterTts();
  bool _inited = false;

  Future<void> init() async {
    if (_inited) return;
    _inited = true;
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
    await setupBurmeseTts(_tts);
  }

  Future<void> requestPermission() async {
    await init();
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (e, st) {
      logError('NotifyService.requestPermission', e, st);
    }
  }

  Future<void> speak(String text) async {
    await init();
    try {
      await setupBurmeseTts(_tts);
      await _tts.speak(text);
    } catch (e, st) {
      logError('NotifyService.speak', e, st);
    }
  }

  /// Speaks the test sentence; returns whether a Burmese voice was found
  /// on this device so Settings can tell the user what to fix.
  Future<bool> speakTest() async {
    await init();
    final available = await setupBurmeseTts(_tts);
    try {
      await _tts.speak(
        'မြန်မာဘာသာ အသံစမ်းသပ်မှု ဖြစ်ပါတယ်။ နောက်မှတ်တိုင် ရောက်ခါနီးပါပြီ။',
      );
    } catch (e, st) {
      logError('NotifyService.speakTest', e, st);
    }
    return available;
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
      speak(message);
    }
  }

}
