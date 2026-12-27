import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../data/announcement_gate.dart';
import '../util/app_log.dart' show logError, logInfo;
import 'local_store.dart';

/// Voice playback, in the order that actually works on real Myanmar
/// phones (Redmi / MIUI included):
///
/// 1. A previously downloaded Burmese clip from the on-device cache.
/// 2. The same clip fetched from translate.google.com, then
///    translate.googleapis.com, played from the downloaded bytes and
///    only written to the cache once playback is verified.
/// 3. The device TTS engine, forced to a Burmese voice even when that
///    voice is network-only / not installed.
///
/// The previous order (device TTS first) is what made the phone go
/// silent: Google TTS reports Burmese in `getLanguages` and accepts
/// `setLanguage('my-MM')` even when the Myanmar voice data was never
/// downloaded, then "speaks" an utterance that produces no sound (or
/// errors, in which case flutter_tts never completes the speak future
/// at all). The app believed the success result and never fell back.
///
/// Every route is verified before it is believed: a clip must report a
/// plausible duration/position and complete, a device utterance must
/// take a plausible amount of time and not raise the TTS error handler.
/// Anything else falls through to the next route instead of silence.

// ---------------------------------------------------------------------------
// Burmese device-voice selection
// ---------------------------------------------------------------------------

bool _isBurmeseLocaleTag(String tag) {
  final lower = tag.toLowerCase().replaceAll('_', '-');
  return lower == 'my' ||
      lower.startsWith('my-') ||
      lower == 'mya' ||
      lower.startsWith('mya-');
}

/// Picks the best Burmese voice from a flutter_tts `getVoices` list.
///
/// A voice is only *reliable* when it can speak offline: installed
/// (features do not contain `notInstalled`, Android's
/// KEY_FEATURE_NOT_INSTALLED) and not network-required. Engines happily
/// list Burmese voices that meet neither condition, and those are
/// exactly the ones that speak silence. With [reliableOnly] false the
/// best Burmese voice of any kind is returned (for the forced last
/// resort). Returns null when no Burmese voice matches.
@visibleForTesting
Map<String, String>? selectBurmeseVoice(
  List<dynamic> voices, {
  required bool reliableOnly,
}) {
  final candidates = <({Map<String, String> voice, bool reliable, int rank})>[];
  for (final entry in voices) {
    if (entry is! Map) continue;
    final voice = <String, String>{
      for (final e in entry.entries) e.key.toString(): e.value.toString(),
    };
    final locale = voice['locale'] ?? '';
    if (!_isBurmeseLocaleTag(locale)) continue;
    final features = voice['features'] ?? '';
    final networkRequired =
        voice['network_required'] == '1' || voice['network_required'] == 'true';
    final notInstalled = features.contains('notInstalled');
    final reliable = !networkRequired && !notInstalled;
    if (reliableOnly && !reliable) continue;
    final qualityRank = switch (voice['quality']) {
      'very high' => 0,
      'high' => 1,
      'normal' => 2,
      'low' => 3,
      'very low' => 4,
      _ => 2,
    };
    candidates.add((
      voice: voice,
      reliable: reliable,
      rank: (reliable ? 0 : 100) + qualityRank,
    ));
  }
  if (candidates.isEmpty) return null;
  candidates.sort((a, b) => a.rank.compareTo(b.rank));
  return candidates.first.voice;
}

/// Prepares [tts] for Burmese and reports whether a *reliable* (offline,
/// installed) Burmese voice was selected. Even when it returns false the
/// engine is left pointed at Burmese, so a forced speak can still try a
/// network voice as the last resort.
///
/// Time-boxed: on phones whose TTS engine is missing, disabled, or has
/// no Myanmar voice, the platform calls below can simply never return.
/// That must degrade to "no reliable device voice", never hang an
/// announcement.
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

Future<void> _applyTtsSettings(FlutterTts tts) async {
  // Every platform call is time-boxed: a wedged TTS engine that never
  // answers one of these used to hang the serialized speak chain
  // forever, silencing every later announcement AND the Settings
  // test (they all queue behind the same chain).
  Future<void> boxed(Future<dynamic> call) async {
    try {
      await call.timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
  // flutter_tts maps rates differently per platform: Android takes the
  // rate as-is (1.0 = normal), iOS uses 0..1 with 0.5 = normal, so the
  // old flat 0.9 was near-normal on Android but very fast on iOS.
  final isIos = !kIsWeb && Platform.isIOS;
  await boxed(tts.setSpeechRate(isIos ? 0.5 : 0.9));
  await boxed(tts.setVolume(1.0));
  await boxed(tts.setPitch(1.0));
  // Deliberately NOT setAudioAttributesForNavigation(): navigation-
  // guidance usage routes to its own volume stream on many phones
  // (MIUI included), which can sit at zero while media volume is up --
  // announcements then "play" verified but inaudible, and the
  // media-volume advice in Settings cannot help. Default media
  // attributes keep voice on the volume the user actually controls.
  await boxed(tts.awaitSpeakCompletion(true));
}

Future<bool> _setupBurmeseTts(FlutterTts tts) async {
  try {
    // Prefer the voice list: it is the only source that says whether a
    // Burmese voice is actually installed / usable offline.
    List<dynamic>? voices;
    try {
      final raw = await tts.getVoices;
      if (raw is List) voices = raw;
    } catch (_) {
      voices = null;
    }
    if (voices != null && voices.isNotEmpty) {
      final reliable = selectBurmeseVoice(voices, reliableOnly: true);
      final any = reliable ?? selectBurmeseVoice(voices, reliableOnly: false);
      if (any == null) {
        // The engine enumerated its voices and none is Burmese. A
        // language tag claim on top of that would be hollow.
        return false;
      }
      final name = any['name'];
      final locale = any['locale'] ?? 'my-MM';
      if (name != null && name.isNotEmpty) {
        try {
          await tts.setVoice({'name': name, 'locale': locale});
        } catch (_) {}
      }
      final result = await tts.setLanguage(locale);
      await _applyTtsSettings(tts);
      final accepted = result == 1 || result == 2 || result == true;
      return reliable != null && accepted;
    }

    // No usable voice list (some engines / iOS / test doubles): fall
    // back to the language list, but remember this is only a claim --
    // playback verification in VoiceService is what protects the user
    // if the claim turns out to be a silent voice.
    final languages = await tts.getLanguages;
    final tags = <String>[
      for (final l in (languages as List? ?? const [])) l.toString(),
    ];
    final burmese = tags.where(_isBurmeseLocaleTag).toList();
    for (final tag in [...burmese, 'my-MM', 'my']) {
      final result = await tts.setLanguage(tag);
      // The plugin collapses Android's LANG_* codes to 1/0.
      if (result == 1 || result == 2 || result == true) {
        await _applyTtsSettings(tts);
        // Only believe it when the engine actually listed Burmese;
        // setLanguage('my-MM') succeeding on an engine that never
        // listed it is the silent-voice trap.
        return burmese.isNotEmpty;
      }
    }
  } catch (e, st) {
    logError('setupBurmeseTts', e, st);
  }
  return false;
}

// ---------------------------------------------------------------------------
// Result types
// ---------------------------------------------------------------------------

/// Outcome of a voice test / playback attempt, so Settings can report
/// honestly instead of claiming success whenever a button was tapped.
enum VoiceOutcome {
  /// Audio playback was verified (clip completed after really playing,
  /// or device TTS took a plausible time with no error).
  played,

  /// Playback finished suspiciously fast / could not be verified as
  /// audible. Treated as failure by the fallback chain.
  unverified,

  /// No route could produce audio: downloads blocked/offline and no
  /// usable device voice.
  noVoiceAvailable,

  /// A route existed but playback errored.
  playbackFailed,
}

class VoiceTestResult {
  final VoiceOutcome outcome;

  /// Which route produced (or last attempted) the audio:
  /// 'cached' | 'online' | 'device' | 'mixed'.
  final String route;

  /// Whether a reliable offline Burmese device voice is known to exist.
  final bool deviceVoiceFound;

  /// Machine-readable reason trail (route attempts, HTTP status,
  /// timeout...) shown under the Settings test result so a silent
  /// phone can be diagnosed from a screenshot.
  final String detail;
  const VoiceTestResult(
    this.outcome,
    this.route,
    this.deviceVoiceFound, {
    this.detail = '',
  });

  bool get ok => outcome == VoiceOutcome.played;

  /// Burmese, user-facing explanation, plus a diagnostic line.
  String get messageMm => '$_messageMm\n'
      '(Route: $route · Device voice: ${deviceVoiceFound ? 'ရှိ' : 'မရှိ'}'
      '${detail.isEmpty ? '' : ' · $detail'})';

  String get _messageMm => switch (outcome) {
    VoiceOutcome.played => switch (route) {
      'device' => 'အသံ ထွက်ပါတယ် — ဖုန်းထဲက မြန်မာအသံကို သုံးထားပါတယ်။',
      'cached' => 'အသံ ထွက်ပါတယ် — ကြိုဒေါင်းထားတဲ့ မြန်မာအသံကို သုံးထားပါတယ်။',
      _ => 'အသံ ထွက်ပါတယ် — Online မြန်မာအသံကို သုံးထားပါတယ်။',
    },
    VoiceOutcome.unverified =>
      'အသံ မထွက်ပါ — ဖွင့်လိုက်ပေမယ့် အသံ တကယ် ထွက်တာ အတည်မပြုနိုင်ပါ။ '
          'Media volume တင်ပြီး ထပ်စမ်းကြည့်ပါ။',
    VoiceOutcome.noVoiceAvailable =>
      'အသံ မထွက်ပါ — ဒီဖုန်းမှာ မြန်မာအသံ မရှိဘဲ Online အသံလည်း '
          'ဒေါင်းလို့ မရပါ။ Internet ဖွင့်ပြီး ထပ်စမ်းပါ၊ '
          'သို့မဟုတ် Offline အသံ pack ကို ကြိုဒေါင်းထားပါ။',
    VoiceOutcome.playbackFailed =>
      'အသံ မထွက်ပါ — ဖွင့်ရာမှာ အမှားဖြစ်ပါတယ်။ '
          'Media volume စစ်ပြီး ထပ်စမ်းပါ။',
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

// ---------------------------------------------------------------------------
// Pure helpers (chunking / MP3 validation / cache keys)
// ---------------------------------------------------------------------------

/// The online voice endpoint rejects long input (HTTP 400 above roughly
/// 200 characters), so announcements are split well below that.
const int voiceChunkMaxChars = 180;

/// Splits [text] into chunks the online voice endpoint accepts,
/// preferring sentence and then word boundaries. Never starts a chunk
/// with a Burmese combining mark when a hard split is unavoidable.
@visibleForTesting
List<String> chunkTextForVoice(
  String text, {
  int maxChars = voiceChunkMaxChars,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return const [];
  if (trimmed.length <= maxChars) return [trimmed];

  final chunks = <String>[];
  var rest = trimmed;
  while (rest.length > maxChars) {
    var cut = -1;
    // Sentence boundary first (Burmese ။ / ၊ and ASCII punctuation).
    for (final sep in ['။ ', '။', '၊ ', '. ', '! ', '? ', '၊']) {
      final idx = rest.lastIndexOf(sep, maxChars);
      if (idx > maxChars ~/ 3) {
        cut = idx + sep.length;
        break;
      }
    }
    if (cut <= 0) {
      final space = rest.lastIndexOf(' ', maxChars);
      if (space > maxChars ~/ 3) cut = space + 1;
    }
    if (cut <= 0) {
      cut = maxChars;
      // Do not split a surrogate pair or orphan a combining mark
      // (Burmese vowel signs / virama live in U+102B..U+103E, plus the
      // generic combining block U+0300..U+036F). Prefer extending the
      // chunk a few chars to swallow the marks (maxChars leaves
      // headroom under the endpoint limit); only backtrack a short
      // distance, never all the way to the previous base character.
      bool isMark(int unit) =>
          (unit >= 0x102B && unit <= 0x103E) ||
          (unit >= 0x0300 && unit <= 0x036F);
      if (cut < rest.length && isMark(rest.codeUnitAt(cut))) {
        var extended = cut;
        while (extended < rest.length &&
            extended < maxChars + 20 &&
            isMark(rest.codeUnitAt(extended))) {
          extended++;
        }
        if (extended >= rest.length || !isMark(rest.codeUnitAt(extended))) {
          cut = extended;
        } else {
          var back = cut;
          while (back > cut - 16 && back > 1 && isMark(rest.codeUnitAt(back))) {
            back--;
          }
          if (!isMark(rest.codeUnitAt(back))) {
            cut = back;
          } else if (rest.length - cut <= 80) {
            // Tail is (almost) all combining marks: keep it with its
            // base characters instead of emitting an orphan chunk.
            cut = rest.length;
          }
        }
      }
      if (cut > 1 && cut < rest.length) {
        final prev = rest.codeUnitAt(cut - 1);
        if (prev >= 0xD800 && prev <= 0xDBFF) cut--;
      }
    }
    final chunk = rest.substring(0, cut).trim();
    if (chunk.isNotEmpty) chunks.add(chunk);
    rest = rest.substring(cut).trim();
  }
  if (rest.isNotEmpty) chunks.add(rest);
  return chunks;
}

/// Offset of the first MPEG audio frame, skipping an ID3v2 tag, or -1
/// when [bytes] does not start with a plausible MP3 frame. Checks the
/// frame header fields, not just the sync bits, so an HTML error page
/// or a truncated/garbage body is rejected.
@visibleForTesting
int mp3FrameOffset(List<int> bytes) {
  var offset = 0;
  if (bytes.length >= 10 &&
      bytes[0] == 0x49 && // I
      bytes[1] == 0x44 && // D
      bytes[2] == 0x33) {
    // ID3v2: syncsafe size in bytes 6..9, optional footer flag.
    final size =
        ((bytes[6] & 0x7F) << 21) |
        ((bytes[7] & 0x7F) << 14) |
        ((bytes[8] & 0x7F) << 7) |
        (bytes[9] & 0x7F);
    offset = 10 + size + ((bytes[5] & 0x10) != 0 ? 10 : 0);
  }
  if (bytes.length < offset + 4) return -1;
  final b0 = bytes[offset];
  final b1 = bytes[offset + 1];
  final b2 = bytes[offset + 2];
  if (b0 != 0xFF || (b1 & 0xE0) != 0xE0) return -1;
  final version = (b1 >> 3) & 0x03;
  final layer = (b1 >> 1) & 0x03;
  final bitrateIndex = (b2 >> 4) & 0x0F;
  final sampleRateIndex = (b2 >> 2) & 0x03;
  if (version == 1 || layer == 0) return -1; // reserved
  if (bitrateIndex == 0 || bitrateIndex == 15) return -1;
  if (sampleRateIndex == 3) return -1;
  return offset;
}

/// A real announcement clip is tens of KB; anything tiny is an error
/// page or a truncated write even if its first bytes look like audio.
const int voiceClipMinBytes = 2048;

@visibleForTesting
bool isValidMp3Bytes(List<int> bytes) =>
    bytes.length >= voiceClipMinBytes && mp3FrameOffset(bytes) >= 0;

/// Cache key for one chunk. UTF-8 bytes, not UTF-16 code units: the old
/// `sha1.convert(text.codeUnits)` fed values above 255 into a byte hash,
/// so different Burmese texts could collide onto the same cached clip.
@visibleForTesting
String voiceCacheKey(String text) => sha1.convert(utf8.encode(text)).toString();

String _legacyVoiceCacheKey(String text) =>
    sha1.convert(text.codeUnits).toString();

// ---------------------------------------------------------------------------
// VoiceService
// ---------------------------------------------------------------------------

/// Test seams. Production code leaves these null and uses the real
/// network / player / TTS engine.
typedef VoiceBytesDownloader = Future<Uint8List?> Function(Uri uri);
typedef VoiceClipPlayer = Future<VoiceOutcome> Function(Source source);
typedef VoiceDeviceSpeaker = Future<VoiceOutcome> Function(String text);

class VoiceService {
  VoiceService._()
    : _cacheDirOverride = null,
      _downloader = null,
      _clipPlayer = null,
      _deviceSpeaker = null,
      _speakTimeout = null;

  @visibleForTesting
  VoiceService.forTesting({
    required Directory cacheDirectory,
    this._downloader,
    this._clipPlayer,
    this._deviceSpeaker,
    this._deviceReliable,
    Duration? speakTimeout,
  }) : _cacheDirOverride = cacheDirectory,
       _speakTimeout = speakTimeout;

  static final VoiceService instance = VoiceService._();

  /// Both hosts serve the same endpoint; some Myanmar carriers / DNS
  /// setups block one of them, so both are always tried.
  static const List<String> voiceHosts = [
    'translate.google.com',
    'translate.googleapis.com',
  ];

  final Directory? _cacheDirOverride;
  final VoiceBytesDownloader? _downloader;
  final VoiceClipPlayer? _clipPlayer;
  final VoiceDeviceSpeaker? _deviceSpeaker;
  final Duration? _speakTimeout;

  /// Last online-download failure reason, for the diagnostic line.
  String _lastDownloadError = '';

  // Lazily built so tests (and isolates that never speak) never touch
  // the platform channels. There must be exactly one FlutterTts per
  // isolate: its constructor steals the shared 'flutter_tts' method
  // handler, so NotifyService / the background service must not create
  // their own instances.
  late final FlutterTts _tts = FlutterTts()
    ..setStartHandler(() => _ttsStarted = true)
    ..setErrorHandler((_) {
      final completer = _ttsError;
      if (completer != null && !completer.isCompleted) {
        completer.complete();
      }
    })
    ..setCancelHandler(() {
      final completer = _ttsError;
      if (completer != null && !completer.isCompleted) {
        completer.complete();
      }
    });
  late final AudioPlayer _player = AudioPlayer();

  bool? _deviceReliable;
  DateTime? _deviceProbedAt;
  bool _devicePrepared = false;
  bool _ttsStarted = false;
  Completer<void>? _ttsError;

  /// Announcements are serialized: two speak calls racing used to stop
  /// each other's clip / get discarded by the TTS engine's speaking
  /// flag, so one of them was always silent.
  Future<void> _speakChain = Future<void>.value();

  /// In-flight cache downloads, so prefetch + pack + a live
  /// announcement for the same phrase do not write the same file at
  /// the same time.
  final Map<String, Future<File?>> _ensureInFlight = {};
  int _tmpCounter = 0;

  // ---- Device voice probe ----

  /// Whether a reliable offline Burmese device voice exists. A "no" is
  /// re-probed after a few minutes (the user may download the voice, or
  /// the first probe may have raced engine startup); a "yes" is kept.
  Future<bool> deviceVoiceAvailable({bool forceRefresh = false}) async {
    final probedAt = _deviceProbedAt;
    final fresh =
        probedAt != null &&
        DateTime.now().difference(probedAt) < const Duration(minutes: 10);
    if (!forceRefresh &&
        _deviceReliable != null &&
        (_deviceReliable! || fresh)) {
      return _deviceReliable!;
    }
    if (_deviceSpeaker != null) {
      // Test seam: no real engine to probe.
      return _deviceReliable ?? false;
    }
    final reliable = await setupBurmeseTts(_tts);
    _deviceReliable = reliable;
    _deviceProbedAt = DateTime.now();
    _devicePrepared = reliable;
    return reliable;
  }

  // ---- Cache files ----

  Future<Directory> _cacheDir() async {
    final override = _cacheDirOverride;
    if (override != null) {
      if (!await override.exists()) await override.create(recursive: true);
      return override;
    }
    final dir = await getApplicationDocumentsDirectory();
    final cacheDir = Directory('${dir.path}/voice_cache');
    if (!await cacheDir.exists()) await cacheDir.create(recursive: true);
    return cacheDir;
  }

  Future<bool> _fileLooksLikeClip(File file) async {
    try {
      final length = await file.length();
      if (length < voiceClipMinBytes) return false;
      final head = await file.openRead(0, 8192).first;
      if (mp3FrameOffset(head) >= 0) return true;
      // A large ID3 tag can push the first frame past the head window;
      // accept the tag and let playback verification be the judge (a
      // bad file is deleted and re-downloaded after a failed play).
      return head.length >= 3 &&
          head[0] == 0x49 &&
          head[1] == 0x44 &&
          head[2] == 0x33;
    } catch (_) {
      return false;
    }
  }

  /// The valid cached clip for [chunk], migrating a pre-fix cache file
  /// (old code-unit key) when one exists. Invalid files are deleted so
  /// they cannot poison every future announcement of this phrase.
  Future<File?> _cachedFileFor(String chunk) async {
    try {
      final dir = await _cacheDir();
      final file = File('${dir.path}/${voiceCacheKey(chunk)}.mp3');
      if (await file.exists()) {
        if (await _fileLooksLikeClip(file)) return file;
        await file.delete().catchError((_) => file);
      }
      final legacy = File('${dir.path}/${_legacyVoiceCacheKey(chunk)}.mp3');
      if (legacy.path != file.path && await legacy.exists()) {
        if (await _fileLooksLikeClip(legacy)) {
          try {
            return await legacy.rename(file.path);
          } catch (_) {
            return legacy;
          }
        }
        await legacy.delete().catchError((_) => legacy);
      }
    } catch (e, st) {
      logError('VoiceService._cachedFileFor', e, st);
    }
    return null;
  }

  Future<File?> _writeCache(String chunk, Uint8List bytes) async {
    try {
      final dir = await _cacheDir();
      final file = File('${dir.path}/${voiceCacheKey(chunk)}.mp3');
      // Atomic-ish: write a unique temp file, then rename. A killed app
      // or a concurrent isolate can no longer leave a truncated clip
      // under the real name.
      final tmp = File(
        '${file.path}.tmp.${DateTime.now().microsecondsSinceEpoch}.${_tmpCounter++}',
      );
      await tmp.writeAsBytes(bytes, flush: true);
      try {
        return await tmp.rename(file.path);
      } catch (_) {
        // Another isolate may have won the rename race; its file is the
        // same clip. Clean up and use whatever is there.
        await tmp.delete().catchError((_) => tmp);
        return await file.exists() ? file : null;
      }
    } catch (e, st) {
      logError('VoiceService._writeCache', e, st);
      return null;
    }
  }

  // ---- Online fetch ----

  Uri _voiceUri(String host, String chunk) =>
      Uri.https(host, '/translate_tts', {
        'ie': 'UTF-8',
        'client': 'tw-ob',
        'tl': 'my',
        'q': chunk,
        'total': '1',
        'idx': '0',
        'textlen': '${chunk.length}',
        'prev': 'input',
      });

  Future<Uint8List?> _downloadFromHost(String host, String chunk) async {
    final uri = _voiceUri(host, chunk);
    final downloader = _downloader;
    if (downloader != null) {
      final bytes = await downloader(uri);
      if (bytes == null || !isValidMp3Bytes(bytes)) {
        _lastDownloadError = '$host: no clip';
        return null;
      }
      return bytes;
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await http
            .get(
              uri,
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
                'Accept': 'audio/mpeg,audio/*;q=0.9',
                'Referer': 'https://translate.google.com/',
              },
            )
            .timeout(const Duration(seconds: 12));
        if (response.statusCode == 200 && isValidMp3Bytes(response.bodyBytes)) {
          return response.bodyBytes;
        }
        _lastDownloadError =
            '$host: HTTP ${response.statusCode} '
            '(${response.bodyBytes.length}B)';
        logInfo(
          'VoiceService.download',
          '$host -> HTTP ${response.statusCode}, '
              '${response.bodyBytes.length} bytes (attempt $attempt)',
        );
        // Rate-limited / transient: one short backoff, then next host.
        if ((response.statusCode == 429 || response.statusCode == 503) &&
            attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
          continue;
        }
        return null;
      } catch (e) {
        _lastDownloadError = '$host: $e';
        logInfo('VoiceService.download', '$host failed: $e');
        return null;
      }
    }
    return null;
  }

  /// Downloads [text] (every chunk of it) into the cache if not already
  /// there. Returns the first chunk's file, or null when any chunk
  /// could not be fetched from either host.
  Future<File?> ensureCached(String text, {bool Function()? cancelled}) async {
    final chunks = chunkTextForVoice(text);
    if (chunks.isEmpty) return null;
    File? first;
    for (final chunk in chunks) {
      if (cancelled?.call() ?? false) return null;
      final file = await _ensureChunkCached(chunk, cancelled: cancelled);
      if (file == null) return null;
      first ??= file;
    }
    return first;
  }

  Future<File?> _ensureChunkCached(String chunk, {bool Function()? cancelled}) {
    final inFlight = _ensureInFlight[chunk];
    if (inFlight != null) return inFlight;
    final future = () async {
      try {
        final cached = await _cachedFileFor(chunk);
        if (cached != null) return cached;
        for (final host in voiceHosts) {
          // Pack cancel: do not start the second host's download
          // (up to 12 s) after the user already tapped stop. An
          // in-flight request still finishes; it cannot be aborted.
          if (cancelled?.call() ?? false) return null;
          final bytes = await _downloadFromHost(host, chunk);
          if (bytes != null) return await _writeCache(chunk, bytes);
        }
        return null;
      } catch (e, st) {
        logError('VoiceService.ensureCached', e, st);
        return null;
      } finally {
        _ensureInFlight.remove(chunk);
      }
    }();
    _ensureInFlight[chunk] = future;
    return future;
  }

  /// Pre-downloads announcements (e.g. every stop of a trip) so they
  /// can play offline later. Always downloads, even when a device
  /// voice exists: the cached clip is the first route now, and a
  /// device voice that later turns out silent must not leave the trip
  /// with an empty cache.
  Future<void> prefetch(Iterable<String> texts) async {
    final unique = texts.toSet().toList();
    var index = 0;
    Future<void> worker() async {
      while (index < unique.length) {
        await ensureCached(unique[index++]);
      }
    }

    await Future.wait([for (var i = 0; i < 3; i++) worker()]);
  }

  // ---- Verified playback ----

  static AudioContext get _audioContext => AudioContext(
    android: const AudioContextAndroid(
      // Speech content on the MEDIA usage: navigation-guidance usage
      // has its own volume stream on many phones (MIUI included) and
      // can be muted while media volume is up, making verified
      // playback inaudible. Media usage ducks other audio, follows
      // the volume the user controls, and stayAwake holds a partial
      // wake lock so a clip started from the background service with
      // the screen off is not frozen mid-playback when the CPU
      // sleeps. Explicit mediaPlayer mode below matters too:
      // lowLatency (SoundPool) silently drops clips of this size on
      // many phones.
      contentType: AndroidContentType.speech,
      usageType: AndroidUsageType.media,
      audioFocus: AndroidAudioFocus.gainTransientMayDuck,
      stayAwake: true,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playback,
      options: const {AVAudioSessionOptions.duckOthers},
    ),
  );

  /// Plays [source] and verifies it really played: completion must
  /// arrive, after a plausible elapsed time, with the playhead having
  /// actually advanced through most of the clip. A completion timeout
  /// is a failure, not a success (the old code reported "played" when
  /// its 30s timeout fired).
  Future<VoiceOutcome> _playSource(Source source, int textLength) async {
    final clipPlayer = _clipPlayer;
    if (clipPlayer != null) return clipPlayer(source);
    final subscriptions = <StreamSubscription<dynamic>>[];
    try {
      try {
        await _player.stop().timeout(const Duration(seconds: 3));
      } catch (_) {}
      await _player
          .setReleaseMode(ReleaseMode.stop)
          .timeout(const Duration(seconds: 3));

      final completed = Completer<void>();
      var maxPosition = Duration.zero;
      Duration? duration;
      subscriptions.add(
        _player.onPositionChanged.listen((pos) {
          if (pos > maxPosition) maxPosition = pos;
        }),
      );
      subscriptions.add(_player.onDurationChanged.listen((d) => duration = d));
      subscriptions.add(
        _player.onPlayerComplete.listen((_) {
          if (!completed.isCompleted) completed.complete();
        }),
      );

      final started = DateTime.now();
      await _player
          .play(
            source,
            volume: 1.0,
            ctx: _audioContext,
            mode: PlayerMode.mediaPlayer,
          )
          .timeout(const Duration(seconds: 10));
      duration ??= await _player
          .getDuration()
          .timeout(const Duration(seconds: 3))
          .catchError((_) => null);

      final maxWait = Duration(
        seconds: (20 + textLength * 0.3).clamp(20, 45).round(),
      );
      await completed.future.timeout(maxWait);
      final elapsed = DateTime.now().difference(started);

      if (elapsed.inMilliseconds < 500) return VoiceOutcome.unverified;
      final total = duration;
      if (total != null && total.inMilliseconds > 0) {
        final advanced =
            maxPosition.inMilliseconds >= total.inMilliseconds * 0.5 ||
            elapsed.inMilliseconds >= total.inMilliseconds * 0.65;
        if (!advanced) return VoiceOutcome.unverified;
      } else if (elapsed.inMilliseconds < 800) {
        return VoiceOutcome.unverified;
      }
      return VoiceOutcome.played;
    } on TimeoutException catch (e, st) {
      logError('VoiceService._playSource.timeout', e, st);
      try {
        await _player.stop().timeout(const Duration(seconds: 3));
      } catch (_) {}
      return VoiceOutcome.playbackFailed;
    } catch (e, st) {
      logError('VoiceService._playSource', e, st);
      return VoiceOutcome.playbackFailed;
    } finally {
      for (final sub in subscriptions) {
        await sub.cancel().catchError((_) {});
      }
    }
  }

  /// Forced device TTS: tried even when no reliable Burmese voice was
  /// found (a network voice may still speak while online). Verified by
  /// elapsed time and the error handler, because flutter_tts on
  /// Android never completes the speak future when the utterance
  /// errors, and a missing voice can "complete" instantly in silence.
  Future<VoiceOutcome> _speakDevice(String text) async {
    final deviceSpeaker = _deviceSpeaker;
    if (deviceSpeaker != null) return deviceSpeaker(text);
    try {
      if (!_devicePrepared) {
        final reliable = await deviceVoiceAvailable();
        if (!reliable) {
          // Force Burmese anyway; setup already pointed the engine at
          // the best Burmese voice it found, if any.
          for (final tag in ['my-MM', 'my']) {
            try {
              final result = await _tts
                  .setLanguage(tag)
                  .timeout(const Duration(seconds: 3));
              if (result == 1 || result == 2 || result == true) break;
            } catch (_) {}
          }
          await _applyTtsSettings(_tts);
        }
      }
      // Clear any wedged utterance: the plugin discards a speak call
      // (returns 0) while its internal speaking flag is set, and that
      // flag is only cleared on done/stop/error.
      try {
        await _tts.stop().timeout(const Duration(seconds: 2));
      } catch (_) {}
      try {
        await _tts
            .awaitSpeakCompletion(true)
            .timeout(const Duration(seconds: 2));
      } catch (_) {}

      _ttsStarted = false;
      final error = Completer<void>();
      _ttsError = error;
      final started = DateTime.now();
      final speakFuture = _tts.speak(text, focus: true);
      // If the error handler wins the race, this future may complete
      // late or never; swallow its result either way.
      unawaited(speakFuture.catchError((_) => 0));

      final maxWait = Duration(
        seconds: (8 + text.length * 0.25).clamp(8, 35).round(),
      );
      final result = await Future.any<Object?>([
        speakFuture.then<Object?>((v) => v),
        error.future.then<Object?>((_) => 'tts-error'),
      ]).timeout(maxWait);
      final elapsed = DateTime.now().difference(started);
      _ttsError = null;

      if (result == 'tts-error') {
        _devicePrepared = false;
        return VoiceOutcome.playbackFailed;
      }
      if (result != 1 && result != true) {
        // 0 = discarded (engine busy) or rejected.
        return VoiceOutcome.playbackFailed;
      }
      // A real Burmese utterance of this length cannot finish this
      // fast; instant completion is the silent-voice signature.
      final minPlausibleMs = (400 + text.length * 10).clamp(400, 1500);
      if (elapsed.inMilliseconds < minPlausibleMs) {
        logInfo(
          'VoiceService._speakDevice',
          'utterance completed in ${elapsed.inMilliseconds}ms '
              '(started=$_ttsStarted) -- treating as silent',
        );
        _devicePrepared = false;
        return VoiceOutcome.unverified;
      }
      return VoiceOutcome.played;
    } on TimeoutException catch (e, st) {
      logError('VoiceService._speakDevice.timeout', e, st);
      _ttsError = null;
      _devicePrepared = false;
      try {
        await _tts.stop().timeout(const Duration(seconds: 2));
      } catch (_) {}
      return VoiceOutcome.playbackFailed;
    } catch (e, st) {
      logError('VoiceService._speakDevice', e, st);
      _ttsError = null;
      _devicePrepared = false;
      return VoiceOutcome.playbackFailed;
    }
  }

  // ---- Speak pipeline ----

  Future<({VoiceOutcome outcome, String route, String detail})> _speakChunk(
    String chunk,
  ) async {
    final trail = <String>[];
    // 1. Cached clip.
    final cached = await _cachedFileFor(chunk);
    if (cached != null) {
      final outcome = await _playSource(
        DeviceFileSource(cached.path, mimeType: 'audio/mpeg'),
        chunk.length,
      );
      if (outcome == VoiceOutcome.played) {
        return (outcome: outcome, route: 'cached', detail: trail.join(', '));
      }
      // A clip that will not play must not stay cached: delete it and
      // fall through to a fresh download.
      trail.add('cached:$outcome');
      logInfo(
        'VoiceService.speak',
        'cached clip failed ($outcome), re-downloading',
      );
      await cached.delete().catchError((_) => cached);
    }

    // 2. Download from both hosts, write the validated clip to the
    // cache file FIRST and play from that file. BytesSource playback
    // goes through a plugin temp-file path that silently fails on
    // some phones (MIUI); DeviceFileSource is the same path the
    // cached route already proves. A clip that will not play is
    // deleted again so it cannot poison the cache.
    var sawDownload = false;
    for (final host in voiceHosts) {
      final bytes = await _downloadFromHost(host, chunk);
      if (bytes == null) {
        trail.add(_lastDownloadError);
        continue;
      }
      sawDownload = true;
      final file = await _writeCache(chunk, bytes);
      final outcome = await _playSource(
        file != null
            ? DeviceFileSource(file.path, mimeType: 'audio/mpeg')
            : BytesSource(bytes, mimeType: 'audio/mpeg'),
        chunk.length,
      );
      if (outcome == VoiceOutcome.played) {
        return (outcome: outcome, route: 'online', detail: trail.join(', '));
      }
      trail.add('$host clip:$outcome');
      if (file != null) await file.delete().catchError((_) => file);
      logInfo(
        'VoiceService.speak',
        'clip from $host failed to play ($outcome), trying next route',
      );
    }

    // 3. Forced device TTS.
    final deviceOutcome = await _speakDevice(chunk);
    if (deviceOutcome == VoiceOutcome.played) {
      return (outcome: deviceOutcome, route: 'device', detail: trail.join(', '));
    }
    trail.add('device:$deviceOutcome');
    if (!sawDownload && _deviceReliable != true) {
      // Nothing could be fetched and there is no reliable device
      // voice: that is "no voice available", not a playback error.
      return (
        outcome: VoiceOutcome.noVoiceAvailable,
        route: 'online',
        detail: trail.join(', '),
      );
    }
    return (
      outcome: deviceOutcome == VoiceOutcome.unverified
          ? VoiceOutcome.unverified
          : VoiceOutcome.playbackFailed,
      route: sawDownload ? 'online' : 'device',
      detail: trail.join(', '),
    );
  }

  Future<VoiceTestResult> _speakNow(String text) async {
    final chunks = chunkTextForVoice(text);
    if (chunks.isEmpty) {
      return VoiceTestResult(
        VoiceOutcome.unverified,
        'online',
        _deviceReliable ?? false,
      );
    }
    final routes = <String>{};
    var detail = '';
    for (final chunk in chunks) {
      final result = await _speakChunk(chunk);
      routes.add(result.route);
      if (result.detail.isNotEmpty) detail = result.detail;
      if (result.outcome != VoiceOutcome.played) {
        return VoiceTestResult(
          result.outcome,
          result.route,
          _deviceReliable ?? false,
          detail: result.detail,
        );
      }
    }
    return VoiceTestResult(
      VoiceOutcome.played,
      routes.length == 1 ? routes.single : 'mixed',
      _deviceReliable ?? false,
      detail: detail,
    );
  }

  /// Speaks [text] through cached -> online (both hosts) -> forced
  /// device TTS, verifying each route, and reports what actually
  /// happened. Calls are serialized so announcements queue instead of
  /// cutting each other off.
  Future<VoiceTestResult> speakWithResult(String text) {
    final run = _speakChain.then((_) => _speakGuarded(text));
    _speakChain = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  /// Hard watchdog around one announcement. Every route inside is
  /// time-boxed, but a platform call that never returns must still
  /// not deadlock the serialized chain: one hung speak used to queue
  /// every later announcement and the Settings test behind it
  /// forever (total silence, spinner never ends). On timeout the
  /// player/TTS are stopped best-effort and the chain moves on.
  Future<VoiceTestResult> _speakGuarded(String text) async {
    final limit =
        _speakTimeout ??
        Duration(seconds: (45 + text.length * 0.2).clamp(45, 75).round());
    try {
      return await _speakNow(text).timeout(limit);
    } on TimeoutException {
      logError(
        'VoiceService.speakWatchdog',
        TimeoutException('speak exceeded $limit'),
        StackTrace.current,
      );
      // Test seams have no real player/engine to stop (and touching
      // the lazy platform objects in tests is pointless).
      if (_clipPlayer == null) {
        try {
          await _player.stop().timeout(const Duration(seconds: 2));
        } catch (_) {}
      }
      if (_deviceSpeaker == null) {
        try {
          await _tts.stop().timeout(const Duration(seconds: 2));
        } catch (_) {}
      }
      return VoiceTestResult(
        VoiceOutcome.playbackFailed,
        'timeout',
        _deviceReliable ?? false,
        detail: 'watchdog ${limit.inSeconds}s',
      );
    }
  }

  /// Settings voice test: speaks a Burmese line through the same
  /// pipeline announcements use, with an honest verified result.
  Future<VoiceTestResult> testVoice() => speakWithResult(
    'မြန်မာဘာသာ အသံစမ်းသပ်မှု ဖြစ်ပါတယ်။ နောက်မှတ်တိုင် ရောက်ခါနီးပါပြီ။',
  );

  /// Speaks [phrases] as ONE announcement, at most once ever for
  /// [dedupeKey] — across the UI and background isolates.
  ///
  /// Order matters. The cross-isolate speaking lock is taken FIRST
  /// and the dedupe key claimed only once this isolate actually holds
  /// the floor: the old claim-first order permanently lost an
  /// announcement whenever the other isolate was still speaking
  /// (arrived+next easily takes >8 s with downloads), because the key
  /// was already claimed when the lock wait gave up.
  ///
  /// The lock can never silence voice permanently:
  /// - a lock older than LocalStore.speakingLockStaleMs (12 s) is
  ///   taken over (holder died);
  /// - the heartbeat that keeps a live holder fresh is CAPPED, so a
  ///   holder hung mid-speak (its timer still running) goes stale
  ///   instead of blocking every later announcement forever -- that
  ///   was the v3.6.5 total-silence trap;
  /// - after a bounded ~14 s wait this announcement force-takes the
  ///   floor rather than being dropped (trip index advances whether
  ///   or not it spoke, so deferring = losing it).
  /// Returns false only when skipped as a duplicate.
  Future<bool> speakOncePhrases(
    List<String> phrases, {
    required String dedupeKey,
  }) async {
    if (phrases.isEmpty) return false;
    final owner = 'voice:${identityHashCode(this)}:$dedupeKey';
    var locked = false;
    for (var i = 0; i < 56 && !locked; i++) {
      locked = await LocalStore.instance.tryAcquireSpeakingLock(owner);
      if (!locked) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    if (!locked) {
      // Floor never freed: holder is hung or its heartbeat is wedged.
      // Force-take it -- this announcement must not be lost.
      locked = await LocalStore.instance.tryAcquireSpeakingLock(
        owner,
        force: true,
      );
      logInfo('VoiceService.speakOnce', 'floor force-taken: $dedupeKey');
    }
    var beats = 0;
    final heartbeat = Timer.periodic(const Duration(seconds: 4), (timer) {
      // Cap the heartbeat (~24 s): past that this holder is either
      // done, hung, or speaking something pathologically long, and
      // the lock must be allowed to go stale for the next announcer.
      if (++beats > 6) {
        timer.cancel();
        return;
      }
      unawaited(
        LocalStore.instance
            .tryAcquireSpeakingLock(owner)
            .catchError((_) => false),
      );
    });
    try {
      if (!await LocalStore.instance.claimAnnouncement(dedupeKey)) {
        logInfo('VoiceService.speakOnce', 'duplicate skipped: $dedupeKey');
        return false;
      }
      var anyPlayed = false;
      var allDefinitelySilent = true;
      for (final phrase in phrases) {
        final result = await speakWithResult(phrase);
        anyPlayed = anyPlayed || result.ok;
        // noVoiceAvailable / playbackFailed (incl. watchdog timeout)
        // definitively produced no audio; unverified might have.
        allDefinitelySilent =
            allDefinitelySilent &&
            result.outcome != VoiceOutcome.unverified &&
            !result.ok;
        if (!result.ok) {
          logInfo(
            'VoiceService.speakOnce',
            'not played: ${result.outcome} via ${result.route} '
            '(${result.detail}) for "$phrase"',
          );
        }
      }
      if (!anyPlayed && allDefinitelySilent) {
        // Definitively silent (offline, nothing cached, no device
        // voice, or a wedged route): release the claim so a later
        // tick can retry, e.g. destination-near once internet is
        // back. Any outcome that might have produced audio keeps
        // the claim -- once-only.
        await LocalStore.instance.releaseAnnouncementClaim(dedupeKey);
        logInfo(
          'VoiceService.speakOnce',
          'silent, claim released: $dedupeKey',
        );
      }
      return true;
    } finally {
      heartbeat.cancel();
      await LocalStore.instance.releaseSpeakingLock(owner);
    }
  }

  Future<void> speak(String text) async {
    try {
      final result = await speakWithResult(text);
      if (!result.ok) {
        logInfo(
          'VoiceService.speak',
          'not played: ${result.outcome} via ${result.route} for "$text"',
        );
      }
    } catch (e, st) {
      logError('VoiceService.speak', e, st);
    }
  }

  // ---- Offline voice pack ----

  /// Announcement phrases for one stop, exactly as spoken: arrived,
  /// next stop, destination near — the only three announcements
  /// (see announcement_gate.dart). The offline pack caches exactly
  /// these; no prepare/pre-alert phrase exists anymore.
  static List<String> announcementPhrasesForStop(String stopNameMm) => [
    arrivedPhrase(stopNameMm),
    nextStopPhrase(stopNameMm),
    destinationNearPhrase(stopNameMm),
  ];

  static const List<String> packExtraPhrases = [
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
        if (entity is File) await entity.delete().catchError((_) => entity);
      }
    } catch (e, st) {
      logError('VoiceService.clearCache', e, st);
    }
  }

  /// Downloads announcement audio for every phrase in [phrases] with
  /// limited concurrency. Already-cached phrases are skipped, so
  /// re-running (or resuming after cancel) only fetches what is
  /// missing. Set [cancelled] to true from the UI to stop after
  /// in-flight items. Concurrency is deliberately low: hammering the
  /// free endpoint with parallel requests earns HTTP 429s that fail
  /// the whole pack.
  Future<VoicePackProgress> downloadPack(
    List<String> phrases, {
    required void Function(VoicePackProgress) onProgress,
    required bool Function() cancelled,
    int concurrency = 2,
  }) async {
    final unique = phrases.toSet().toList();
    var done = 0;
    var failed = 0;
    var bytes = 0;
    var index = 0;

    Future<void> worker() async {
      while (index < unique.length && !cancelled()) {
        final phrase = unique[index++];
        final file = await ensureCached(phrase, cancelled: cancelled);
        if (file == null && cancelled()) {
          // The user's own cancel cut this item off: it is neither
          // done nor failed. Counting it made the result claim a
          // download error (and inflated the saved count) for a
          // plain stop tap.
          continue;
        }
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
      for (var i = 0; i < concurrency.clamp(1, 4); i++) worker(),
    ]);
    final result = VoicePackProgress(done, unique.length, failed, bytes);
    onProgress(result);
    return result;
  }
}
