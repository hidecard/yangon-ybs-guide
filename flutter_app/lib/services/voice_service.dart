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
        // Make speak() complete only when the utterance finishes, so
        // chunked fallback speech stays in order.
        await tts.awaitSpeakCompletion(true);
        return true;
      }
    }
  } catch (e, st) {
    logError('setupBurmeseTts', e, st);
  }
  return false;
}

/// Spoken Burmese announcements.
///
/// The online cached voice is tried first: some phone TTS engines
/// report a Myanmar language as available yet produce no audible
/// speech. Device TTS remains the fallback when the online voice
/// cannot be downloaded or played (for example, while offline with
/// nothing cached yet).
class VoiceService {
  VoiceService._();
  static final VoiceService instance = VoiceService._();

  /// Google Translate TTS rejects long input, so speech is sent in
  /// sentence-sized chunks comfortably below its limit.
  static const int maxChunkLength = 180;

  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _player = AudioPlayer();
  bool? _deviceVoiceAvailable;

  // Serialize utterances so two announcements (or two chunks of one
  // Assistant reply) can never talk over each other.
  Future<void> _speakQueue = Future<void>.value();

  Future<bool> deviceVoiceAvailable() async {
    _deviceVoiceAvailable ??= await setupBurmeseTts(_tts);
    return _deviceVoiceAvailable!;
  }

  /// Splits [text] into chunks of at most [maxChunkLength] characters,
  /// preferring sentence boundaries, then spaces, and only hard-splitting
  /// a single over-long token as a last resort.
  static List<String> chunkText(String text) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) return const [];

    final sentences = normalized
        .split(RegExp(r'(?<=[။.!?;])\s+'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty);

    final chunks = <String>[];
    var current = '';

    void flush() {
      if (current.isNotEmpty) {
        chunks.add(current);
        current = '';
      }
    }

    void addPiece(String piece) {
      if (piece.isEmpty) return;
      if (current.isEmpty) {
        current = piece;
      } else if (current.length + 1 + piece.length <= maxChunkLength) {
        current = '$current $piece';
      } else {
        flush();
        current = piece;
      }
    }

    for (final sentence in sentences) {
      if (sentence.length <= maxChunkLength) {
        addPiece(sentence);
        continue;
      }
      // One very long sentence: pack its words instead.
      for (final word in sentence.split(' ')) {
        if (word.length <= maxChunkLength) {
          addPiece(word);
          continue;
        }
        flush();
        var rest = word;
        while (rest.length > maxChunkLength) {
          chunks.add(rest.substring(0, maxChunkLength));
          rest = rest.substring(maxChunkLength);
        }
        current = rest;
      }
    }
    flush();
    return chunks;
  }

  Future<File> _cacheFile(String text) async {
    final dir = await getApplicationDocumentsDirectory();
    final cacheDir = Directory('${dir.path}/voice_cache');
    if (!await cacheDir.exists()) await cacheDir.create(recursive: true);
    final name = sha1.convert(text.codeUnits).toString();
    return File('${cacheDir.path}/$name.mp3');
  }

  static bool _looksLikeMp3(List<int> bytes) {
    if (bytes.length < 3) return false;
    // ID3 tag, or an MPEG audio frame sync (0xFF 0xFB/0xF3/0xF2).
    if (bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) {
      return true;
    }
    return bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0;
  }

  /// Downloads [text] as speech into the cache if not already there.
  /// Returns the cached file, or null when offline / download failed.
  /// [text] must already be chunk-sized; see [chunkText].
  Future<File?> ensureCached(String text) async {
    try {
      final file = await _cacheFile(text);
      if (await file.exists() && await file.length() > 0) {
        // Older builds could cache a non-audio error page for over-long
        // text; never trust a cached file that is not really MP3 data.
        final head = await file.openRead(0, 3).first;
        if (_looksLikeMp3(head)) return file;
        await file.delete();
      }
      final uri = Uri.https('translate.google.com', '/translate_tts', {
        'ie': 'UTF-8',
        'client': 'tw-ob',
        'tl': 'my',
        'q': text,
      });
      final response = await http
          .get(uri, headers: {'User-Agent': 'Mozilla/5.0'})
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200 ||
          !_looksLikeMp3(response.bodyBytes)) {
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
  /// play offline later. This runs regardless of the device TTS report:
  /// the online voice is what [speak] tries first.
  Future<void> prefetch(Iterable<String> texts) async {
    for (final text in texts) {
      for (final chunk in chunkText(text)) {
        await ensureCached(chunk);
      }
    }
  }

  static Duration _speechTimeout(String chunk) {
    // Generous ceiling for a slow voice, still bounded so a wedged
    // player/engine can never hang the caller forever.
    final seconds = 15 + (chunk.length / 6).ceil();
    return Duration(seconds: seconds > 60 ? 60 : seconds);
  }

  Future<bool> _speakOnline(String chunk) async {
    final file = await ensureCached(chunk);
    if (file == null) return false;
    await _player.stop();
    // Subscribe before play() so a short clip cannot finish before we
    // start listening for completion.
    final completed = _player.onPlayerComplete.first.timeout(
      _speechTimeout(chunk),
      onTimeout: () {},
    );
    await _player.play(DeviceFileSource(file.path));
    await completed;
    return true;
  }

  Future<bool> _speakDevice(String chunk) async {
    if (!await deviceVoiceAvailable()) return false;
    // Time-boxed like setup: a wedged engine must not hang the caller
    // (Settings test, arrival announcement) forever.
    await _tts.speak(chunk).timeout(_speechTimeout(chunk));
    return true;
  }

  Future<void> _speakNow(String text) async {
    for (final chunk in chunkText(text)) {
      var spoken = false;
      try {
        spoken = await _speakOnline(chunk);
      } catch (e, st) {
        logError('VoiceService.speak.online', e, st);
      }
      if (spoken) continue;
      try {
        await _speakDevice(chunk);
      } catch (e, st) {
        logError('VoiceService.speak.device', e, st);
      }
    }
  }

  Future<void> speak(String text) {
    final run = _speakQueue.then((_) => _speakNow(text));
    // Keep the queue alive even if one utterance fails unexpectedly.
    _speakQueue = run.then(
      (_) {},
      onError: (Object e, StackTrace st) {
        logError('VoiceService.speak', e, st);
      },
    );
    return run;
  }
}
