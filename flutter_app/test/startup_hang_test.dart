import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:ybs_guide/services/voice_service.dart';

/// Regression coverage for the black-screen launch hang: on phones whose
/// TTS engine never answers, Burmese voice setup must time out and report
/// "no device voice" instead of blocking startup forever.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('flutter_tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'setupBurmeseTts times out when the TTS engine never answers',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) {
        // Simulate a wedged/missing TTS engine: never complete.
        return Completer<dynamic>().future;
      });

      final stopwatch = Stopwatch()..start();
      final result = await setupBurmeseTts(FlutterTts());
      stopwatch.stop();

      expect(result, isFalse);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 10)));
    },
    timeout: const Timeout(Duration(seconds: 20)),
  );

  test('setupBurmeseTts still selects a Burmese voice when present', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getLanguages':
          return ['en-US', 'my-MM'];
        case 'setLanguage':
          return call.arguments == 'my-MM' ? 1 : 0;
        default:
          return 1;
      }
    });

    expect(await setupBurmeseTts(FlutterTts()), isTrue);
  });
}
