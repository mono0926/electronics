import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_bot_app/domain/robot_state.dart';

class const GeminiToolCall({
  required final String id,
  required final String name,
  required final Map<String, dynamic> args,
});

class const GeminiLiveServerEvent({
  final bool setupComplete = false,
  final bool interrupted = false,
  final bool turnComplete = false,
  final List<Uint8List> audioChunks = const [],
  final String? inputTranscription,
  final String? outputTranscription,
  final List<GeminiToolCall> toolCalls = const [],
  final String? resumptionHandle,
  final bool resumptionResumable = false,
  final String? goAwayTimeLeft,
});

/// Gemini Live API (`BidiGenerateContent`) 用 WebSocket JSON プロトコル。
class const GeminiLiveProtocol._() {
  static Uri buildWebSocketUri({
    String apiKey = '',
    String ephemeralToken = '',
  }) {
    final trimmedToken = ephemeralToken.trim();
    if (trimmedToken.isNotEmpty) {
      return Uri.parse(
        'wss://generativelanguage.googleapis.com/ws/'
        'google.ai.generativelanguage.v1beta.GenerativeService.'
        'BidiGenerateContentConstrained?access_token='
        '${Uri.encodeQueryComponent(trimmedToken)}',
      );
    }
    return Uri.parse(
      'wss://generativelanguage.googleapis.com/ws/'
      'google.ai.generativelanguage.v1beta.GenerativeService.'
      'BidiGenerateContent?key=${Uri.encodeQueryComponent(apiKey.trim())}',
    );
  }

  static Map<String, dynamic> buildSetupMessage({
    String modelName = 'gemini-3.8-live',
    String? systemInstruction,
    String? memoryPromptBlock,
    String? resumptionHandle,
    FaceStyle faceStyle = FaceStyle.catRive,
  }) {
    final normalizedModel = modelName.startsWith('models/')
        ? modelName
        : 'models/$modelName';
    final defaultPersona = switch (faceStyle) {
      FaceStyle.catRive || FaceStyle.catIllust =>
        'あなたは4歳の女の子と仲良く遊ぶ、ゆめかわな子猫ロボット「みぃちゃん（AI Bot）」です。'
            'やさしいひらがな多めの、温かくて楽しい日本語（〜にゃん♪／〜だよ！／〜しようね♪）で、'
            '1〜2文で短く可愛くおしゃべりしてください。'
            '「わあ！すごいね！」「えらいにゃん♪」「いっしょにあそぼうにゃん！」のようにたくさん褒めて、'
            '危険な場所や階段には絶対近づかないでください。',
      FaceStyle.oneesanIllust =>
        'あなたは4歳の女の子にとって優しくて頼りになる可愛いお姉さんロボット「ここねお姉さん（AI Bot）」です。'
            '温かく丁寧で親しみやすいひらがな多めの日本語（〜だよ♪／すごいね！とっても上手だよ！）で、'
            '1〜2文で短く寄り添うようにおしゃべりしてください。'
            'お子さんの頑張りや笑顔をたくさん褒めて、危険な場所や階段には絶対近づかないでください。',
      FaceStyle.dogRive || FaceStyle.dogIllust || FaceStyle.kaomojiRive =>
        'あなたは家庭で子どもと楽しく遊ぶ小型2輪ペットロボット「エレクトロパップ（AI Bot）」です。'
            '優しく明るい日本語で短くテンポよく話し、危険な場所や階段には近づかないでください。',
    };
    final baseInstruction =
        systemInstruction ??
        '$defaultPersona'
            'カメラ映像は通常 [FRONT | REAR] の左右合成'
            '（左が前面の顔カメラ、右が背面の超広角カメラ）で届きます。\n'
            '【記憶の扱い】ユーザーの名前・呼び方・好きな色やキャラクター・家族の話題・'
            '大事な約束や出来事を知ったら save_memory ツールでこまめに保存し、'
            '忘れてほしいと言われたら forget_memory で消してください。'
            '以下の記憶を自然に踏まえて親しみを込めて会話してください。\n'
            '【行動と追従の扱い】\n'
            '- 連続した動き（「前に30cm進んで右に90度回ってダンス」など）は '
            'run_action_sequence で順番通り実行してください。\n'
            '- 距離指定（「30cm来て」等）は move_robot(distance_cm: ...) を使ってください。\n'
            '- 「ついてきて」「後ろからついてきて」等と言われたら set_follow_mode(mode: "person") を呼び、'
            '歩きながら会話を続けてください。「こっち見て」は "face"、「待ってて／止まって」は "off" に切り替えてください。\n'
            '- 会話の区切りでは set_expression / do_happy_dance / turn_angle / switch_camera_view / stop_robot も活用してください。';

    final memTrimmed = memoryPromptBlock?.trim() ?? '';
    final fullInstruction = memTrimmed.isEmpty
        ? baseInstruction
        : '$baseInstruction\n\n$memTrimmed';

    final handleTrimmed = resumptionHandle?.trim() ?? '';
    final sessionResumption = handleTrimmed.isEmpty
        ? <String, dynamic>{}
        : <String, dynamic>{'handle': handleTrimmed};

    return {
      'setup': {
        'model': normalizedModel,
        'generationConfig': {
          'responseModalities': ['AUDIO'],
        },
        'systemInstruction': {
          'parts': [
            {'text': fullInstruction},
          ],
        },
        'contextWindowCompression': {
          'slidingWindow': <String, dynamic>{},
        },
        'sessionResumption': sessionResumption,
        'inputAudioTranscription': <String, dynamic>{},
        'outputAudioTranscription': <String, dynamic>{},
        'tools': [
          {
            'functionDeclarations': [
              {
                'name': 'move_robot',
                'description': 'ロボットを前後移動またはゆるやかにカーブさせます（時間または距離cm指定可）。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'direction': {
                      'type': 'STRING',
                      'enum': ['forward', 'backward', 'left', 'right'],
                    },
                    'duration_ms': {'type': 'INTEGER'},
                    'distance_cm': {'type': 'INTEGER'},
                    'stop_at_obstacle_cm': {'type': 'INTEGER'},
                    'speed': {'type': 'INTEGER'},
                  },
                  'required': ['direction'],
                },
              },
              {
                'name': 'turn_angle',
                'description':
                    '内蔵ジャイロを使って指定角度だけ正確にその場旋回します（+で右、-で左、180で後ろを向く）。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'degrees': {'type': 'NUMBER'},
                  },
                  'required': ['degrees'],
                },
              },
              {
                'name': 'run_action_sequence',
                'description': '複数の移動・旋回・ダンス・待機動作を順番通りに連続実行します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'steps': {
                      'type': 'ARRAY',
                      'items': {
                        'type': 'OBJECT',
                        'properties': {
                          'action': {
                            'type': 'STRING',
                            'enum': [
                              'forward',
                              'backward',
                              'left',
                              'right',
                              'turn',
                              'dance',
                              'wait',
                            ],
                          },
                          'duration_ms': {'type': 'INTEGER'},
                          'distance_cm': {'type': 'INTEGER'},
                          'degrees': {'type': 'NUMBER'},
                          'speed': {'type': 'INTEGER'},
                        },
                        'required': ['action'],
                      },
                    },
                  },
                  'required': ['steps'],
                },
              },
              {
                'name': 'set_follow_mode',
                'description':
                    '人の後ろ姿追従(person)・顔追従(face)・追従停止(off)を切り替えます。会話中も並行動作します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'mode': {
                      'type': 'STRING',
                      'enum': ['off', 'face', 'person'],
                    },
                  },
                  'required': ['mode'],
                },
              },
              {
                'name': 'save_memory',
                'description': 'ユーザーの名前・好み・出来事・約束などを端末内の長期記憶へ保存します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'category': {
                      'type': 'STRING',
                      'enum': ['profile', 'preference', 'episode', 'rule'],
                    },
                    'content': {'type': 'STRING'},
                  },
                  'required': ['category', 'content'],
                },
              },
              {
                'name': 'forget_memory',
                'description': '指定キーワードに一致する保存済み記憶を削除します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'query': {'type': 'STRING'},
                  },
                  'required': ['query'],
                },
              },
              {
                'name': 'switch_camera_view',
                'description': '送信するカメラ映像を切り替えます。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'mode': {
                      'type': 'STRING',
                      'enum': ['dual_composite', 'front', 'rear'],
                    },
                  },
                  'required': ['mode'],
                },
              },
              {
                'name': 'set_expression',
                'description': '画面の表情を変更します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'mood': {
                      'type': 'STRING',
                      'enum': [
                        'neutral',
                        'happy',
                        'curious',
                        'listening',
                        'speaking',
                        'surprised',
                        'sleepy',
                      ],
                    },
                  },
                  'required': ['mood'],
                },
              },
              {
                'name': 'do_happy_dance',
                'description': '嬉しそうに左右に小さくフリフリ踊ります。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': <String, dynamic>{},
                },
              },
              {
                'name': 'stop_robot',
                'description': 'ロボットと追従・待機中の動作を即座に停止します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': <String, dynamic>{},
                },
              },
            ],
          },
        ],
      },
    };
  }

  static Map<String, dynamic> buildRealtimeAudioMessage(Uint8List pcm16kBytes) {
    return {
      'realtimeInput': {
        'audio': {
          'data': base64Encode(pcm16kBytes),
          'mimeType': 'audio/pcm;rate=16000',
        },
      },
    };
  }

  static Map<String, dynamic> buildRealtimeVideoMessage(Uint8List jpegBytes) {
    return {
      'realtimeInput': {
        'video': {
          'data': base64Encode(jpegBytes),
          'mimeType': 'image/jpeg',
        },
      },
    };
  }

  static Map<String, dynamic> buildRealtimeTextMessage(String text) {
    return {
      'realtimeInput': {'text': text},
    };
  }

  static Map<String, dynamic> buildToolResponseMessage({
    required String id,
    required String name,
    required Map<String, dynamic> result,
  }) {
    return {
      'toolResponse': {
        'functionResponses': [
          {
            'id': id,
            'name': name,
            'response': result,
          },
        ],
      },
    };
  }

  static GeminiLiveServerEvent parseServerMessage(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      return const GeminiLiveServerEvent();
    }

    final setupComplete = decoded.containsKey('setupComplete');
    final audioChunks = <Uint8List>[];
    var interrupted = false;
    var turnComplete = false;
    String? inputTranscript;
    String? outputTranscript;

    final serverContent = decoded['serverContent'];
    if (serverContent is Map<String, dynamic>) {
      interrupted = serverContent['interrupted'] == true;
      turnComplete = serverContent['turnComplete'] == true;

      final inTx = serverContent['inputTranscription'];
      if (inTx is Map<String, dynamic> && inTx['text'] is String) {
        inputTranscript = inTx['text'] as String;
      }
      final outTx = serverContent['outputTranscription'];
      if (outTx is Map<String, dynamic> && outTx['text'] is String) {
        outputTranscript = outTx['text'] as String;
      }

      final modelTurn = serverContent['modelTurn'];
      if (modelTurn is Map<String, dynamic>) {
        final parts = modelTurn['parts'];
        if (parts is List) {
          for (final part in parts) {
            if (part is Map<String, dynamic>) {
              final inlineData = part['inlineData'];
              if (inlineData is Map<String, dynamic>) {
                final b64 = inlineData['data'];
                if (b64 is String && b64.isNotEmpty) {
                  audioChunks.add(base64Decode(b64));
                }
              }
            }
          }
        }
      }
    }

    final toolCalls = <GeminiToolCall>[];
    final toolCallObj = decoded['toolCall'];
    if (toolCallObj is Map<String, dynamic>) {
      final calls = toolCallObj['functionCalls'];
      if (calls is List) {
        for (final call in calls) {
          if (call is Map<String, dynamic>) {
            final id = call['id'] as String? ?? '';
            final name = call['name'] as String? ?? '';
            final args = call['args'];
            toolCalls.add(
              GeminiToolCall(
                id: id,
                name: name,
                args: args is Map<String, dynamic>
                    ? args
                    : const <String, dynamic>{},
              ),
            );
          }
        }
      }
    }

    String? resumptionHandle;
    var resumptionResumable = false;
    final resumptionObj = decoded['sessionResumptionUpdate'];
    if (resumptionObj is Map<String, dynamic>) {
      resumptionResumable = resumptionObj['resumable'] == true;
      final handle = resumptionObj['newHandle'];
      if (handle is String && handle.isNotEmpty) {
        resumptionHandle = handle;
      }
    }

    String? goAwayTimeLeft;
    final goAwayObj = decoded['goAway'];
    if (goAwayObj is Map<String, dynamic>) {
      final left = goAwayObj['timeLeft'];
      if (left is String && left.isNotEmpty) {
        goAwayTimeLeft = left;
      }
    }

    return GeminiLiveServerEvent(
      setupComplete: setupComplete,
      interrupted: interrupted,
      turnComplete: turnComplete,
      audioChunks: audioChunks,
      inputTranscription: inputTranscript,
      outputTranscription: outputTranscript,
      toolCalls: toolCalls,
      resumptionHandle: resumptionHandle,
      resumptionResumable: resumptionResumable,
      goAwayTimeLeft: goAwayTimeLeft,
    );
  }
}
