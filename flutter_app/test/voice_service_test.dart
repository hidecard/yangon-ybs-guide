import 'package:flutter_test/flutter_test.dart';

import 'package:ybs_guide/services/voice_service.dart';

void main() {
  group('VoiceService.chunkText', () {
    test('empty text produces no chunks', () {
      expect(VoiceService.chunkText('   '), isEmpty);
    });

    test('short text stays one chunk', () {
      expect(
        VoiceService.chunkText('နောက်မှတ်တိုင် ရောက်ခါနီးပါပြီ။'),
        ['နောက်မှတ်တိုင် ရောက်ခါနီးပါပြီ။'],
      );
    });

    test('long assistant reply is split under the online TTS limit', () {
      final sentence = 'လှည်းတန်းကနေ ဆင်မင်းဈေးကို YBS ၄၁ စီးရပါမယ်။ ';
      final text = sentence * 12; // ~500 chars, several sentences.
      final chunks = VoiceService.chunkText(text);
      expect(chunks.length, greaterThan(1));
      for (final chunk in chunks) {
        expect(chunk.length, lessThanOrEqualTo(VoiceService.maxChunkLength));
        expect(chunk, isNotEmpty);
      }
      // No words are lost or reordered by chunking.
      expect(chunks.join(' '), text.trim());
    });

    test('one over-long sentence is packed by words', () {
      final text = List.filled(80, 'မှတ်တိုင်').join(' ');
      final chunks = VoiceService.chunkText(text);
      expect(chunks.length, greaterThan(1));
      for (final chunk in chunks) {
        expect(chunk.length, lessThanOrEqualTo(VoiceService.maxChunkLength));
      }
      expect(chunks.join(' '), text);
    });
  });
}
