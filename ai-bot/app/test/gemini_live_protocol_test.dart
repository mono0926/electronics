import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GeminiLiveProtocol', () {
    test('builds API key or ephemeral token WebSocket URI properly', () {
      final apiKeyUri = GeminiLiveProtocol.buildWebSocketUri(
        apiKey: 'test-key-123',
      );
      expect(
        apiKeyUri.toString(),
        contains('BidiGenerateContent?key=test-key-123'),
      );

      final tokenUri = GeminiLiveProtocol.buildWebSocketUri(
        apiKey: 'ignored',
        ephemeralToken: 'eph-tok',
      );
      expect(
        tokenUri.toString(),
        contains('BidiGenerateContentConstrained?access_token=eph-tok'),
      );
    });

    test(
      'builds setup message with gemini-3.8-live and NON_BLOCKING tools',
      () {
        final setupMsg = GeminiLiveProtocol.buildSetupMessage();
        final setup = setupMsg['setup'] as Map<String, dynamic>;
        expect(setup['model'], 'models/gemini-3.8-live');

        final genConfig = setup['generationConfig'] as Map<String, dynamic>;
        expect(genConfig['responseModalities'], ['AUDIO']);

        final tools = setup['tools'] as List<dynamic>;
        final decls =
            (tools.first as Map<String, dynamic>)['functionDeclarations']
                as List<dynamic>;
        expect(decls.length, 6);
        for (final decl in decls) {
          expect((decl as Map<String, dynamic>)['behavior'], 'NON_BLOCKING');
        }
      },
    );

    test('parses server audio, transcripts, interruption, and tools', () {
      final rawPcm = Uint8List.fromList([1, 2, 3, 4]);
      final payload = jsonEncode({
        'setupComplete': <String, dynamic>{},
        'serverContent': {
          'interrupted': true,
          'turnComplete': false,
          'inputTranscription': {'text': '後ろ向いて'},
          'outputTranscription': {'text': 'くるっと回るね！'},
          'modelTurn': {
            'parts': [
              {
                'inlineData': {
                  'mimeType': 'audio/pcm;rate=24000',
                  'data': base64Encode(rawPcm),
                },
              },
            ],
          },
        },
        'toolCall': {
          'functionCalls': [
            {
              'id': 'call_1',
              'name': 'turn_angle',
              'args': {'degrees': 180},
            },
          ],
        },
      });

      final parsed = GeminiLiveProtocol.parseServerMessage(payload);
      expect(parsed.setupComplete, isTrue);
      expect(parsed.interrupted, isTrue);
      expect(parsed.inputTranscription, '後ろ向いて');
      expect(parsed.outputTranscription, 'くるっと回るね！');
      expect(parsed.audioChunks.length, 1);
      expect(parsed.audioChunks.first, rawPcm);
      expect(parsed.toolCalls.length, 1);
      expect(parsed.toolCalls.first.name, 'turn_angle');
      expect(parsed.toolCalls.first.args['degrees'], 180);
    });
  });
}
