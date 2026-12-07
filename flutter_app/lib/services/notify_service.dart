import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:vibration/vibration.dart';
import '../util/app_log.dart' show logError, notificationIdFor;
import 'local_store.dart';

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
      const arrival = AndroidNotificationChannel(
        'ybs_arrival',
        'Arrival Alerts',
        description: 'Notifies when approaching a bus stop',
        importance: Importance.high,
      );
      await androidPlugin?.createNotificationChannel(arrival);
    } catch (e, st) {
      logError('NotifyService.initChannels', e, st);
    }
    try {
      await _tts.setLanguage('my-MM');
      await _tts.setSpeechRate(0.9);
    } catch (e, st) {
      logError('NotifyService.initTts', e, st);
    }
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
      await _tts.stop();
      await _tts.setLanguage('my-MM');
      await _tts.setSpeechRate(0.9);
      await _tts.setVolume(1.0);
      await _tts.speak(text);
    } catch (e, st) {
      logError('NotifyService.speak', e, st);
    }
  }

  Future<void> speakTest() async {
    await speak(
      'မြန်မာဘာသာ အသံစမ်းသပ်မှု ဖြစ်ပါတယ်။ နောက်မှတ်တိုင် ရောက်ခါနီးပါပြီ။',
    );
  }

  Future<void> triggerArrival(String message) async {
    await init();
    final mode = await LocalStore.instance.arrivalAlertMode();
    final useSound = mode != LocalStore.alertModeVibration;
    final useVibration = mode != LocalStore.alertModeSound;
    try {
      final hasVib = await Vibration.hasVibrator();
      final vibrationEnabled = await LocalStore.instance.vibrationEnabled();
      if (useVibration && hasVib && vibrationEnabled) {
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
            'ybs_arrival',
            'Arrival Alerts',
            channelDescription: 'Notifies when approaching a bus stop',
            importance: Importance.high,
            priority: Priority.high,
            playSound: useSound,
          ),
          iOS: DarwinNotificationDetails(presentSound: useSound),
        ),
      );
    } catch (e, st) {
      logError('NotifyService.showNotification', e, st);
    }
    if (useSound) speak(message);
  }

}
