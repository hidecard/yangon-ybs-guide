import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../util/app_log.dart' show logError;

/// Picks a Burmese voice on the device TTS engine. Engines report the
/// language under different tags ('my-MM', 'my', 'mya'), so ask the engine
/// what it has instead of assuming one tag. Returns true when a Burmese
/// language was selected.
///
/// Time-boxed: on phones whose TTS engine is missing, disabled, or has no
/// Myanmar voice, the platform calls below can simply never return. That
/// must degrade to "no device voice" (the online cached voice takes
/// over), never hang startup or an announcement.
Future<bool> setupBurmeseTts(FlutterTts tts) {
  return _setupBurmeseTts(tts).timeout(
    const Duration(seconds: 5),
    onTimeout: () {
      logError(
        'setupBurmeseTts.timeout',
        TimeoutException('TTS engine did not answer within 5s'),
        StackTrace.current,
      );
      return false;
    },
  );
}

Future<bool> _setupBurmeseTts(FlutterTts tts) async {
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

/// Spoken Burmese announcements that work even on phones without a
/// Myanmar TTS voice: device TTS when available, otherwise an online
/// voice downloaded once and cached on the phone for offline reuse.
class VoiceService {
  VoiceService._();
  static final VoiceService instance = VoiceService._();

  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _player = AudioPlayer();
  bool? _deviceVoiceAvailable;

  Future<bool> deviceVoiceAvailable() async {
    _deviceVoiceAvailable ??= await setupBurmeseTts(_tts);
    return _deviceVoiceAvailable!;
  }

  Future<File> _cacheFile(String text) async {
    final dir = await getApplicationDocumentsDirectory();
    final cacheDir = Directory('${dir.path}/voice_cache');
    if (!await cacheDir.exists()) await cacheDir.create(recursive: true);
    final name = sha1.convert(text.codeUnits).toString();
    return File('${cacheDir.path}/$name.mp3');
  }

  /// Downloads [text] as speech into the cache if not already there.
  /// Returns the cached file, or null when offline / download failed.
  Future<File?> ensureCached(String text) async {
    try {
      final file = await _cacheFile(text);
      if (await file.exists() && await file.length() > 0) return file;
      final uri = Uri.https('translate.google.com', '/translate_tts', {
        'ie': 'UTF-8',
        'client': 'tw-ob',
        'tl': 'my',
        'q': text,
      });
      final response = await http
          .get(uri, headers: {'User-Agent': 'Mozilla/5.0'})
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }
      await file.writeAsBytes(response.bodyBytes, flush: true);
      return file;
    } catch (e, st) {
      logError('VoiceService.ensureCached', e, st);
      return null;
    }
  }

  /// Pre-downloads announcements (e.g. every stop of a trip) so they can
  /// play offline later. No-op when the device has its own Burmese voice.
  Future<void> prefetch(Iterable<String> texts) async {
    if (await deviceVoiceAvailable()) return;
    for (final text in texts) {
      await ensureCached(text);
    }
  }

  Future<void> speak(String text) async {
    try {
      if (await deviceVoiceAvailable()) {
        // Time-boxed like setup: a wedged engine must not hang the
        // caller (Settings test, arrival announcement) forever.
        await _tts.speak(text).timeout(const Duration(seconds: 20));
        return;
      }
      final file = await ensureCached(text);
      if (file == null) return;
      await _player.stop();
      await _player.play(DeviceFileSource(file.path));
    } catch (e, st) {
      logError('VoiceService.speak', e, st);
    }
  }
}
