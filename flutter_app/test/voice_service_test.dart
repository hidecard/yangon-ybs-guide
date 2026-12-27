import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:ybs_guide/services/local_store.dart';
import 'package:ybs_guide/services/voice_service.dart';

/// A plausible MP3 clip: valid MPEG frame header (FF F3, as the online
/// voice endpoint returns) padded to a realistic size.
Uint8List fakeMp3([int size = 8192]) {
  final bytes = Uint8List(size);
  bytes[0] = 0xFF;
  bytes[1] = 0xF3;
  bytes[2] = 0x84;
  bytes[3] = 0xC4;
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('chunkTextForVoice', () {
    test('short announcement stays whole', () {
      expect(chunkTextForVoice('လှည်းတန်း မှတ်တိုင်အနီးရောက်ပါပြီ'), [
        'လှည်းတန်း မှတ်တိုင်အနီးရောက်ပါပြီ',
      ]);
    });

    test('empty text has no chunks', () {
      expect(chunkTextForVoice('  '), isEmpty);
    });

    test('long text splits under the endpoint limit', () {
      // The endpoint answers HTTP 400 above ~200 chars.
      final text = List.filled(
        30,
        'မြန်မာဘာသာ အသံစမ်းသပ်မှု ဖြစ်ပါတယ်။',
      ).join(' ');
      final chunks = chunkTextForVoice(text);
      expect(chunks.length, greaterThan(1));
      for (final chunk in chunks) {
        expect(chunk.length, lessThanOrEqualTo(voiceChunkMaxChars));
        expect(chunk, isNotEmpty);
      }
    });

    test('hard split never orphans a Burmese combining mark', () {
      // No spaces or punctuation to split on.
      final text = 'က' * 400 + 'ော' * 100;
      final chunks = chunkTextForVoice(text);
      for (final chunk in chunks.skip(1)) {
        final first = chunk.codeUnitAt(0);
        expect(first < 0x102B || first > 0x103E, isTrue);
      }
    });
  });

  group('MP3 validation', () {
    test('accepts a real frame header at realistic size', () {
      expect(isValidMp3Bytes(fakeMp3()), isTrue);
    });

    test('rejects an HTML error page', () {
      final html = Uint8List.fromList(
        '<html><body>blocked</body></html>'.codeUnits,
      );
      expect(isValidMp3Bytes(html), isFalse);
    });

    test('rejects a tiny/truncated body with a valid header', () {
      expect(isValidMp3Bytes(fakeMp3(200)), isFalse);
    });

    test('rejects reserved frame header fields', () {
      final bytes = fakeMp3();
      bytes[2] = 0xF4; // bitrate index 15 = reserved
      expect(isValidMp3Bytes(bytes), isFalse);
    });

    test('accepts an ID3-tagged clip', () {
      final bytes = Uint8List(8192);
      bytes.setAll(0, [0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0, 0, 0, 0]);
      bytes.setAll(10, [0xFF, 0xF3, 0x84, 0xC4]);
      expect(mp3FrameOffset(bytes), 10);
      expect(isValidMp3Bytes(bytes), isTrue);
    });
  });

  group('cache key', () {
    test('texts differing only above the low byte do not collide', () {
      // U+1000 and U+2000 share low byte 0x00; the old code-unit hash
      // fed both to sha1 as the same byte.
      expect(voiceCacheKey('က'), isNot(voiceCacheKey(' ')));
    });
  });

  group('selectBurmeseVoice', () {
    final voices = <dynamic>[
      {
        'name': 'my-mm-network',
        'locale': 'my-MM',
        'network_required': '1',
        'features': '',
        'quality': 'very high',
      },
      {
        'name': 'my-mm-not-installed',
        'locale': 'my-MM',
        'network_required': '0',
        'features': 'notInstalled',
        'quality': 'high',
      },
      {
        'name': 'en-us',
        'locale': 'en-US',
        'network_required': '0',
        'features': '',
        'quality': 'normal',
      },
    ];

    test('network / not-installed Burmese voices are not reliable', () {
      expect(selectBurmeseVoice(voices, reliableOnly: true), isNull);
    });

    test('forced selection still finds a Burmese voice', () {
      final any = selectBurmeseVoice(voices, reliableOnly: false);
      expect(any?['locale'], 'my-MM');
    });

    test('installed offline Burmese voice is reliable and preferred', () {
      final withInstalled = <dynamic>[
        ...voices,
        {
          'name': 'my-mm-local',
          'locale': 'my-MM',
          'network_required': '0',
          'features': '',
          'quality': 'normal',
        },
      ];
      final picked = selectBurmeseVoice(withInstalled, reliableOnly: true);
      expect(picked?['name'], 'my-mm-local');
    });
  });

  group('setupBurmeseTts voice-list handling', () {
    const channel = MethodChannel('flutter_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('only network Burmese voice -> not reliable', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getVoices':
            return [
              {
                'name': 'my-network',
                'locale': 'my-MM',
                'network_required': '1',
                'features': '',
                'quality': 'high',
              },
            ];
          case 'getLanguages':
            return ['en-US', 'my-MM'];
          default:
            return 1;
        }
      });
      expect(await setupBurmeseTts(FlutterTts()), isFalse);
    });

    test('installed Burmese voice -> reliable, voice selected', () async {
      String? setVoiceName;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getVoices':
            return [
              {
                'name': 'my-local',
                'locale': 'my-MM',
                'network_required': '0',
                'features': '',
                'quality': 'normal',
              },
            ];
          case 'setVoice':
            setVoiceName = (call.arguments as Map)['name'] as String?;
            return 1;
          default:
            return 1;
        }
      });
      expect(await setupBurmeseTts(FlutterTts()), isTrue);
      expect(setVoiceName, 'my-local');
    });

    test('no Burmese voice at all -> false even if language listed', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getVoices':
            return [
              {
                'name': 'en-local',
                'locale': 'en-US',
                'network_required': '0',
                'features': '',
                'quality': 'normal',
              },
            ];
          case 'getLanguages':
            return ['en-US', 'my-MM'];
          default:
            return 1;
        }
      });
      expect(await setupBurmeseTts(FlutterTts()), isFalse);
    });
  });

  group('speak pipeline order: cached -> hosts -> forced device', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('voice_test_');
    });
    tearDown(() async {
      await dir.delete(recursive: true);
    });

    test('cached clip plays first; no download, no device', () async {
      const text = 'လှည်းတန်း မှတ်တိုင်အနီးရောက်ပါပြီ';
      await File(
        '${dir.path}/${voiceCacheKey(text)}.mp3',
      ).writeAsBytes(fakeMp3());
      var downloads = 0;
      var deviceCalls = 0;
      final service = VoiceService.forTesting(
        cacheDirectory: dir,
        downloader: (_) async {
          downloads++;
          return fakeMp3();
        },
        clipPlayer: (source) async {
          expect(source, isA<DeviceFileSource>());
          return VoiceOutcome.played;
        },
        deviceSpeaker: (_) async {
          deviceCalls++;
          return VoiceOutcome.played;
        },
      );
      final result = await service.speakWithResult(text);
      expect(result.ok, isTrue);
      expect(result.route, 'cached');
      expect(downloads, 0);
      expect(deviceCalls, 0);
    });

    test('corrupt cache is deleted; second host serves the clip', () async {
      const text = 'နောက် မှတ်တိုင် လှည်းတန်း ပါ';
      final cacheFile = File('${dir.path}/${voiceCacheKey(text)}.mp3');
      await cacheFile.writeAsBytes(fakeMp3(300)); // truncated poison
      final hosts = <String>[];
      final service = VoiceService.forTesting(
        cacheDirectory: dir,
        downloader: (uri) async {
          hosts.add(uri.host);
          return uri.host == 'translate.google.com' ? null : fakeMp3();
        },
        clipPlayer: (source) async {
          // Online clips play from the cache file, not BytesSource.
          expect(source, isA<DeviceFileSource>());
          return VoiceOutcome.played;
        },
        deviceSpeaker: (_) async => VoiceOutcome.playbackFailed,
      );
      final result = await service.speakWithResult(text);
      expect(result.ok, isTrue);
      expect(result.route, 'online');
      expect(hosts, ['translate.google.com', 'translate.googleapis.com']);
      // Verified clip is written back to the cache for offline reuse.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await cacheFile.exists(), isTrue);
      expect(await cacheFile.length(), greaterThan(voiceClipMinBytes));
    });

    test('both hosts blocked -> forced device TTS speaks', () async {
      final service = VoiceService.forTesting(
        cacheDirectory: dir,
        downloader: (_) async => null,
        clipPlayer: (_) async => VoiceOutcome.playbackFailed,
        deviceSpeaker: (_) async => VoiceOutcome.played,
        deviceReliable: false,
      );
      final result = await service.speakWithResult('ခရီးစဉ် ပြီးဆုံးပါပြီ');
      expect(result.ok, isTrue);
      expect(result.route, 'device');
    });

    test('everything fails offline -> honest noVoiceAvailable', () async {
      final service = VoiceService.forTesting(
        cacheDirectory: dir,
        downloader: (_) async => null,
        clipPlayer: (_) async => VoiceOutcome.playbackFailed,
        deviceSpeaker: (_) async => VoiceOutcome.playbackFailed,
        deviceReliable: false,
      );
      final result = await service.testVoice();
      expect(result.ok, isFalse);
      expect(result.outcome, VoiceOutcome.noVoiceAvailable);
      expect(result.messageMm, contains('အသံ မထွက်ပါ'));
    });

    test(
      'downloaded clip that will not play falls to device, not cache',
      () async {
        const text = 'ခရီးစဉ် ပြီးဆုံးပါပြီ';
        final service = VoiceService.forTesting(
          cacheDirectory: dir,
          downloader: (_) async => fakeMp3(),
          clipPlayer: (_) async => VoiceOutcome.unverified,
          deviceSpeaker: (_) async => VoiceOutcome.played,
        );
        final result = await service.speakWithResult(text);
        expect(result.ok, isTrue);
        expect(result.route, 'device');
        final cacheFile = File('${dir.path}/${voiceCacheKey(text)}.mp3');
        expect(await cacheFile.exists(), isFalse);
      },
    );

    test('announcements serialize instead of cutting each other off', () async {
      final order = <String>[];
      final service = VoiceService.forTesting(
        cacheDirectory: dir,
        downloader: (_) async => null,
        clipPlayer: (_) async => VoiceOutcome.playbackFailed,
        deviceSpeaker: (text) async {
          order.add('start:$text');
          await Future<void>.delayed(const Duration(milliseconds: 30));
          order.add('end:$text');
          return VoiceOutcome.played;
        },
      );
      await Future.wait([
        service.speakWithResult('ပထမ'),
        service.speakWithResult('ဒုတိယ'),
      ]);
      expect(order, ['start:ပထမ', 'end:ပထမ', 'start:ဒုတိယ', 'end:ဒုတိယ']);
    });

    test('hung speak hits watchdog; chain stays alive', () async {
      var calls = 0;
      final service = VoiceService.forTesting(
        cacheDirectory: dir,
        speakTimeout: const Duration(milliseconds: 300),
        downloader: (_) async => fakeMp3(),
        clipPlayer: (_) async {
          calls++;
          if (calls == 1) {
            // Wedged platform playback: never returns.
            await Future<void>.delayed(const Duration(seconds: 30));
          }
          return VoiceOutcome.played;
        },
        deviceSpeaker: (_) async => VoiceOutcome.playbackFailed,
      );
      final first = await service.speakWithResult('ပထမ ကြေညာချက်');
      expect(first.ok, isFalse);
      expect(first.route, 'timeout');
      // The next announcement is not queued behind the hung one.
      final second = await service.speakWithResult('ဒုတိယ ကြေညာချက်');
      expect(second.ok, isTrue);
    });

    test('ensureCached caches every chunk of a long phrase', () async {
      final text = [
        for (var i = 0; i < 20; i++) 'မြန်မာဘာသာ အသံစမ်းသပ်မှု $i ဖြစ်ပါတယ်။',
      ].join(' ');
      final service = VoiceService.forTesting(
        cacheDirectory: dir,
        downloader: (_) async => fakeMp3(),
        clipPlayer: (_) async => VoiceOutcome.played,
        deviceSpeaker: (_) async => VoiceOutcome.played,
      );
      final file = await service.ensureCached(text);
      expect(file, isNotNull);
      final stats = await service.cacheStats();
      expect(stats.$1, chunkTextForVoice(text).length);
    });
  });

  group('speaking lock policy', () {
    const now = 1000000;
    bool can({String? holder, int at = now, bool force = false}) =>
        LocalStore.canAcquireSpeakingLock(
          holderOwner: holder,
          holderAtMs: at,
          nowMs: now,
          owner: 'me',
          force: force,
        );

    test('free / own / corrupt lock acquires', () {
      expect(can(holder: null), isTrue);
      expect(can(holder: 'me'), isTrue);
    });

    test('fresh lock held by another isolate blocks', () {
      expect(can(holder: 'other', at: now - 1000), isFalse);
      expect(
        can(holder: 'other', at: now - LocalStore.speakingLockStaleMs + 1),
        isFalse,
      );
    });

    test('stale lock is taken over (dead/hung holder)', () {
      expect(
        can(holder: 'other', at: now - LocalStore.speakingLockStaleMs),
        isTrue,
      );
      expect(can(holder: 'other', at: 0), isTrue);
    });

    test('force takeover always acquires', () {
      expect(can(holder: 'other', at: now, force: true), isTrue);
    });
  });
}
