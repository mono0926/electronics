import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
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
      'builds setup message with memory, compression, and 10 tools',
      () {
        final setupMsg = GeminiLiveProtocol.buildSetupMessage(
          memoryPromptBlock: '【これまでの記憶】\n- [profile] 犬が大好き',
          resumptionHandle: 'resume_tok_999',
        );
        final setup = setupMsg['setup'] as Map<String, dynamic>;
        expect(setup['model'], 'models/gemini-3.8-live');

        final genConfig = setup['generationConfig'] as Map<String, dynamic>;
        expect(genConfig['responseModalities'], ['AUDIO']);

        final sysParts =
            (setup['systemInstruction'] as Map<String, dynamic>)['parts']
                as List<dynamic>;
        final sysText =
            (sysParts.first as Map<String, dynamic>)['text'] as String;
        expect(sysText, contains('みぃちゃん'));
        expect(sysText, contains('犬が大好き'));

        final oneesanSetup =
            GeminiLiveProtocol.buildSetupMessage(
                  faceStyle: FaceStyle.oneesanIllust,
                )['setup']
                as Map<String, dynamic>;
        final oneesanParts =
            (oneesanSetup['systemInstruction'] as Map<String, dynamic>)['parts']
                as List<dynamic>;
        expect(
          (oneesanParts.first as Map<String, dynamic>)['text'] as String,
          contains('ここねお姉さん'),
        );

        final standardSetup =
            GeminiLiveProtocol.buildSetupMessage(
                  faceStyle: FaceStyle.dogRive,
                )['setup']
                as Map<String, dynamic>;
        final stdParts =
            (standardSetup['systemInstruction']
                    as Map<String, dynamic>)['parts']
                as List<dynamic>;
        expect(
          (stdParts.first as Map<String, dynamic>)['text'] as String,
          contains('エレクトロパップ'),
        );

        expect(setup['contextWindowCompression'], isA<Map<String, dynamic>>());
        expect(
          (setup['sessionResumption'] as Map<String, dynamic>)['handle'],
          'resume_tok_999',
        );

        final tools = setup['tools'] as List<dynamic>;
        final decls =
            (tools.first as Map<String, dynamic>)['functionDeclarations']
                as List<dynamic>;
        expect(decls.length, 10);
        final names = <String>[];
        for (final decl in decls) {
          final m = decl as Map<String, dynamic>;
          expect(m['behavior'], 'NON_BLOCKING');
          names.add(m['name'] as String);
        }
        expect(
          names,
          containsAll([
            'run_action_sequence',
            'set_follow_mode',
            'save_memory',
            'forget_memory',
          ]),
        );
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
        'sessionResumptionUpdate': {
          'newHandle': 'new_handle_abc',
          'resumable': true,
        },
        'goAway': {'timeLeft': '30s'},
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
      expect(parsed.resumptionHandle, 'new_handle_abc');
      expect(parsed.resumptionResumable, isTrue);
      expect(parsed.goAwayTimeLeft, '30s');
    });
  });
}
