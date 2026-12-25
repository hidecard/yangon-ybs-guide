import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'local_store.dart';

/// Launcher icon choices (feature 48). Android activity-alias based:
/// exactly one alias is enabled at a time; the default amber icon is
/// the manifest default so a fresh install / failed switch always
/// still has a launcher entry.
enum AppIconChoice {
  amber('amber', 'အဝါ (မူလ)'),
  green('green', 'အစိမ်း'),
  blue('blue', 'အပြာ');

  final String id;
  final String labelMm;
  const AppIconChoice(this.id, this.labelMm);

  static AppIconChoice fromId(String? id) => values.firstWhere(
    (c) => c.id == id,
    orElse: () => AppIconChoice.amber,
  );
}

class AppIconService {
  AppIconService._();
  static final AppIconService instance = AppIconService._();

  static const _channel = MethodChannel('net.arkaryan.ybs_ai/app_icon');

  Future<AppIconChoice> current() async =>
      AppIconChoice.fromId(await LocalStore.instance.appIconChoice());

  /// Switches the launcher icon. Returns true only when Android
  /// confirmed the component switch; the choice is persisted only
  /// then, so Settings never claims an icon that is not active.
  Future<bool> setIcon(AppIconChoice choice) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      final ok = await _channel.invokeMethod<bool>('setIcon', {
        'icon': choice.id,
      });
      if (ok == true) {
        await LocalStore.instance.setAppIconChoice(choice.id);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
