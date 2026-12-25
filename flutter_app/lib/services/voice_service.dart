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

/// Outcome of a voice test / playback attempt, so Settings can report
/// honestly instead of claiming success whenever a button was tapped.
enum VoiceOutcome {
  /// Audio playback was verified (player completed, or device TTS
  /// reported the utterance finished).
  played,

  /// Playback started but could not be verified as audible.
  unverified,

  /// No Burmese device voice and the online voice could not be fetched
  /// (offline / blocked).
  noVoiceAvailable,

  /// A voice exists but playback errored.
  playbackFailed,
}

class VoiceTestResult {
  final VoiceOutcome outcome;

  /// Which route produced (or attempted) the audio: 'device' | 'online'.
  final String route;
  final bool deviceVoiceFound;
  const VoiceTestResult(this.outcome, this.route, this.deviceVoiceFound);

  bool get ok => outcome == VoiceOutcome.played;

  /// Burmese, user-facing explanation.
  String get messageMm => switch (outcome) {
    VoiceOutcome.played =>
      route == 'device'
          ? 'အသံ ထွက်ပါတယ် — ဖုန်းထဲက မြန်မာအသံကို သုံးထားပါတယ်။'
          : 'အသံ ထွက်ပါတယ် — online မြန်မာအသံကို သုံးထားပါတယ်။',
    VoiceOutcome.unverified =>
      'အသံ စတင်ဖွင့်ပြီးပါပြီ၊ ဒါပေမယ့် တကယ် ကြားရလား အတည်မပြုနိုင်ပါ။ '
          'Volume တင်ပြီး ထပ်စမ်းကြည့်ပါ။',
    VoiceOutcome.noVoiceAvailable =>
      'အသံ မထွက်ပါ — ဒီဖုန်းမှာ မြန်မာအသံ မရှိဘဲ online အသံလည်း '
          'ဒေါင်းလို့ မရပါ။ Internet ဖွင့်ပြီး ထပ်စမ်းပါ၊ '
          'သို့မဟုတ် Offline အသံ pack ကို ကြိုဒေါင်းထားပါ။',
    VoiceOutcome.playbackFailed =>
      'အသံ မထွက်ပါ — ဖွင့်ရာမှာ အမှားဖြစ်ပါတယ်။ Volume စစ်ပြီး ထပ်စမ်းပါ။',
  };
}

/// Progress snapshot for the offline voice pack download.
class VoicePackProgress {
  final int done;
  final int total;
  final int failed;
  final int bytes;
  const VoicePackProgress(this.done, this.total, this.failed, this.bytes);
  double get fraction => total == 0 ? 1 : done / total;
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
      if (await file.exists() && await file.length() > 0) {
        final head = await file.openRead(0, 3).first;
        if (_looksLikeMp3(head)) return file;
        await file.delete(); // cached error page, not audio
      }
      for (final host in ['translate.google.com', 'translate.googleapis.com']) {
        final uri = Uri.https(host, '/translate_tts', {
          'ie': 'UTF-8',
          'client': 'tw-ob',
          'tl': 'my',
          'q': text,
        });
        try {
          final response = await http
              .get(uri, headers: {'User-Agent': 'Mozilla/5.0'})
              .timeout(const Duration(seconds: 15));
          if (response.statusCode == 200 &&
              _looksLikeMp3(response.bodyBytes)) {
            await file.writeAsBytes(response.bodyBytes, flush: true);
            return file;
          }
        } catch (_) {
          // Try the next host.
        }
      }
      return null;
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

  static bool _looksLikeMp3(List<int> bytes) {
    if (bytes.length < 3) return false;
    if (bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) {
      return true;
    }
    return bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0;
  }

  /// Plays a cached/downloaded clip and verifies it really played:
  /// completion must arrive after a plausible minimum duration.
  Future<VoiceOutcome> _playFile(File file) async {
    try {
      final head = await file.openRead(0, 3).first;
      if (!_looksLikeMp3(head)) return VoiceOutcome.playbackFailed;
      await _player.stop();
      await _player.setVolume(1.0);
      final started = DateTime.now();
      final completed = _player.onPlayerComplete.first.timeout(
        const Duration(seconds: 30),
        onTimeout: () {},
      );
      await _player.play(DeviceFileSource(file.path));
      await completed;
      final elapsed = DateTime.now().difference(started);
      return elapsed.inMilliseconds < 300
          ? VoiceOutcome.unverified
          : VoiceOutcome.played;
    } catch (e, st) {
      logError('VoiceService._playFile', e, st);
      return VoiceOutcome.playbackFailed;
    }
  }

  Future<VoiceOutcome> _speakDevice(String text) async {
    try {
      await _tts.awaitSpeakCompletion(true);
      final result = await _tts
          .speak(text)
          .timeout(const Duration(seconds: 25));
      return (result == 1 || result == true)
          ? VoiceOutcome.played
          : VoiceOutcome.unverified;
    } catch (e, st) {
      logError('VoiceService._speakDevice', e, st);
      return VoiceOutcome.playbackFailed;
    }
  }

  /// Speaks [text] and reports what actually happened. Device voice
  /// first (3.5 behaviour); if it cannot be verified, the online cached
  /// voice is tried so the user still hears something.
  Future<VoiceTestResult> speakWithResult(String text) async {
    final deviceFound = await deviceVoiceAvailable();
    if (deviceFound) {
      final outcome = await _speakDevice(text);
      if (outcome == VoiceOutcome.played) {
        return VoiceTestResult(outcome, 'device', true);
      }
      final file = await ensureCached(text);
      if (file != null) {
        final online = await _playFile(file);
        if (online == VoiceOutcome.played) {
          return VoiceTestResult(online, 'online', true);
        }
      }
      return VoiceTestResult(outcome, 'device', true);
    }
    final file = await ensureCached(text);
    if (file == null) {
      return const VoiceTestResult(
        VoiceOutcome.noVoiceAvailable,
        'online',
        false,
      );
    }
    final outcome = await _playFile(file);
    return VoiceTestResult(outcome, 'online', false);
  }

  /// Settings voice test: speaks a Burmese line, honest result.
  Future<VoiceTestResult> testVoice() => speakWithResult(
    'မြန်မာဘာသာ အသံစမ်းသပ်မှု ဖြစ်ပါတယ်။ နောက်မှတ်တိုင် ရောက်ခါနီးပါပြီ။',
  );

  Future<void> speak(String text) async {
    try {
      await speakWithResult(text);
    } catch (e, st) {
      logError('VoiceService.speak', e, st);
    }
  }

  // ---- Offline voice pack ----

  Future<Directory> _cacheDir() async {
    final dir = await getApplicationDocumentsDirectory();
    final cacheDir = Directory('${dir.path}/voice_cache');
    if (!await cacheDir.exists()) await cacheDir.create(recursive: true);
    return cacheDir;
  }

  /// Announcement phrases for one stop, exactly as trip mode phrases
  /// them, so the pack hits the same cache keys announcements use.
  static List<String> announcementPhrasesForStop(String stopNameMm) => [
    '$stopNameMm မှတ်တိုင် ရောက်ပါပြီ',
    '$stopNameMm မှတ်တိုင် နီးပါပြီ',
    '$stopNameMm မှတ်တိုင်အနီးရောက်ပါပြီ',
  ];

  static const List<String> packExtraPhrases = [
    'ခရီးစဉ် ပြီးဆုံးပါပြီ',
    'မြန်မာဘာသာ အသံစမ်းသပ်မှု ဖြစ်ပါတယ်။ နောက်မှတ်တိုင် ရောက်ခါနီးပါပြီ။',
  ];

  /// (fileCount, totalBytes) currently in the voice cache.
  Future<(int, int)> cacheStats() async {
    try {
      final dir = await _cacheDir();
      var count = 0;
      var bytes = 0;
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.mp3')) {
          count++;
          bytes += await entity.length();
        }
      }
      return (count, bytes);
    } catch (e, st) {
      logError('VoiceService.cacheStats', e, st);
      return (0, 0);
    }
  }

  Future<void> clearCache() async {
    try {
      final dir = await _cacheDir();
      await for (final entity in dir.list()) {
        if (entity is File) await entity.delete();
      }
    } catch (e, st) {
      logError('VoiceService.clearCache', e, st);
    }
  }

  /// Downloads announcement audio for every phrase in [phrases] with
  /// limited concurrency. Already-cached phrases are skipped, so
  /// re-running (or resuming after cancel) only fetches what is missing.
  /// Set [cancelled] to true from the UI to stop after in-flight items.
  Future<VoicePackProgress> downloadPack(
    List<String> phrases, {
    required void Function(VoicePackProgress) onProgress,
    required bool Function() cancelled,
    int concurrency = 4,
  }) async {
    final unique = phrases.toSet().toList();
    var done = 0;
    var failed = 0;
    var bytes = 0;
    var index = 0;

    Future<void> worker() async {
      while (index < unique.length && !cancelled()) {
        final phrase = unique[index++];
        final file = await ensureCached(phrase);
        if (file == null) {
          failed++;
        } else {
          try {
            bytes += await file.length();
          } catch (_) {}
        }
        done++;
        onProgress(VoicePackProgress(done, unique.length, failed, bytes));
      }
    }

    await Future.wait([
      for (var i = 0; i < concurrency; i++) worker(),
    ]);
    final result = VoicePackProgress(done, unique.length, failed, bytes);
    onProgress(result);
    return result;
  }
}
