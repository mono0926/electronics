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
  static const String defaultModelName = 'gemini-4-live';
  static const String defaultLanguageCode = 'ja-JP';
  static const int defaultCompressionTriggerTokens = 25000;
  static const int defaultCompressionTargetTokens = 8000;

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
    String modelName = defaultModelName,
    String? systemInstruction,
    String? memoryPromptBlock,
    String? resumptionHandle,
    FaceStyle faceStyle = FaceStyle.catRive,
    String languageCode = defaultLanguageCode,
    int compressionTriggerTokens = defaultCompressionTriggerTokens,
    int compressionTargetTokens = defaultCompressionTargetTokens,
  }) {
    final normalizedModel = modelName.startsWith('models/')
        ? modelName
        : 'models/$modelName';
    final profile = faceStyle.profile;
    final trimmedLang = languageCode.trim();
    const spokenRule =
        '【最重要・言語厳守】返答の音声・テキストは必ず100%自然な日本語のみで行ってください。'
        '環境雑音・生活音・子どもの短い発声・猫語（「にゃん」「みみ」等）が韓国語・中国語・英語など'
        '他言語に聞こえても、絶対に日本語以外の言語へ切り替えず、常にやさしい日本語だけで返答してください。\n'
        '【音声発話ルール】音声で直接おしゃべりするため、顔文字記号や「♪」「★」「〜」などの'
        '記号・括弧書きは声に出して読まず、自然な日本語の話し言葉だけで発話してください。\n';
    final baseInstruction =
        systemInstruction ??
        '${profile.personaInstruction}\n'
            '$spokenRule'
            'カメラ映像は通常 [FRONT | REAR] の左右合成'
            '（左が前面の顔カメラ、右が背面の超広角カメラ）で届きます。\n'
            'ただし探索モード（ARKit + LiDAR SLAM）中は背面空間カメラの 640×480 映像に\n'
            '番号付き移動候補ピン [1], [2]... が重畳して届きます。\n'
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
            '- 「部屋を見て回って」「探索して」「あっちへ行って」「マップを作って」と言われたら '
            'start_spatial_exploration を呼び、映像上の候補番号を見て '
            'navigate_to_waypoint(waypoint_id: 番号) で移動してください。\n'
            '- 「戻って」「元の場所へ」と言われたら return_home、探索を終えるときは '
            'stop_spatial_exploration を使ってください。\n'
            '- 「かくれんぼしよう」「かくれんぼする」と言われたら start_hide_and_seek を呼び、'
            'カウントダウン中は絶対に振り向いたりズルせず「もーいいかい？」の掛け合いをしてください。'
            '探索中に隠れている人を見つけたらすぐ report_hide_and_seek_found を呼び、'
            '「おわり」「やめる」と言われたら stop_hide_and_seek を呼んでください。\n'
            '- 遠くの文字や絵本・おもちゃをアップで詳しく見たいときは '
            'inspect_detail（背面2x望遠スポット撮影）を使ってください。\n'
            '- 会話の区切りでは set_expression / do_happy_dance / turn_angle / switch_camera_view / stop_robot も活用してください。';

    final memTrimmed = memoryPromptBlock?.trim() ?? '';
    final fullInstruction = memTrimmed.isEmpty
        ? baseInstruction
        : '$baseInstruction\n\n$memTrimmed';

    final handleTrimmed = resumptionHandle?.trim() ?? '';
    final sessionResumption = handleTrimmed.isEmpty
        ? <String, dynamic>{}
        : <String, dynamic>{'handle': handleTrimmed};

    final supportsSpeechLanguageCode =
        normalizedModel == 'models/gemini-4-live' ||
        normalizedModel.startsWith('models/gemini-4-live-');
    final speechConfig = <String, dynamic>{
      'voiceConfig': {
        'prebuiltVoiceConfig': {'voiceName': profile.voiceName},
      },
      if (supportsSpeechLanguageCode && trimmedLang.isNotEmpty)
        'languageCode': trimmedLang,
    };
    final transcriptionConfig = trimmedLang.isNotEmpty
        ? <String, dynamic>{
            'languageCodes': [trimmedLang],
          }
        : <String, dynamic>{};

    return {
      'setup': {
        'model': normalizedModel,
        'generationConfig': {
          'responseModalities': ['AUDIO'],
          'speechConfig': speechConfig,
        },
        'systemInstruction': {
          'parts': [
            {'text': fullInstruction},
          ],
        },
        'contextWindowCompression': {
          'triggerTokens': '$compressionTriggerTokens',
          'slidingWindow': {'targetTokens': '$compressionTargetTokens'},
        },
        'sessionResumption': sessionResumption,
        'inputAudioTranscription': transcriptionConfig,
        'outputAudioTranscription': transcriptionConfig,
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
              {
                'name': 'start_spatial_exploration',
                'description':
                    'ARKit + LiDAR 空間マップ探索モードを開始します。'
                    '現在位置をホーム原点として記録し、180度反転して背面カメラ映像上に'
                    '移動可能な経由点候補番号 [1], [2]... を表示します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'auto_turn_180': {
                      'type': 'BOOLEAN',
                      'description':
                          '開始時に180度旋回して背面 LiDAR/カメラを進行方向へ'
                          '向けるか（既定 true）。',
                    },
                  },
                },
              },
              {
                'name': 'stop_spatial_exploration',
                'description': '空間マップ探索モードを終了し、通常の前面/背面2眼カメラへ戻します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'auto_turn_back': {
                      'type': 'BOOLEAN',
                      'description': '終了時に180度旋回して正面へ戻るか（既定 false）。',
                    },
                  },
                },
              },
              {
                'name': 'navigate_to_waypoint',
                'description':
                    '探索映像上に重畳表示されている候補番号 [1], [2]... または '
                    'ワールド座標 (x, z) へ A* 経路計画と障害物回避を使って自律移動します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'waypoint_id': {
                      'type': 'INTEGER',
                      'description': '映像上の番号付き候補ピン ID (1 以上)。',
                    },
                    'x_m': {
                      'type': 'NUMBER',
                      'description': '直接指定する目標 X 座標 [m]（任意）。',
                    },
                    'z_m': {
                      'type': 'NUMBER',
                      'description': '直接指定する目標 Z 座標 [m]（任意）。',
                    },
                  },
                },
              },
              {
                'name': 'return_home',
                'description': '空間探索を開始したホーム原点 (0, 0) へ A* 経路で自動帰還します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': <String, dynamic>{},
                },
              },
              {
                'name': 'inspect_detail',
                'description':
                    '背面の 2x 光学望遠カメラ（非対応端末では 2x 拡大）で高精細スポット写真を撮影し、'
                    '遠くの絵本・文字・おもちゃを詳しく確認します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'auto_turn_180': {
                      'type': 'BOOLEAN',
                      'description': '撮影前に180度旋回して背面望遠カメラを対象へ向けるか（既定 false）。',
                    },
                  },
                },
              },
              {
                'name': 'start_hide_and_seek',
                'description':
                    'かくれんぼモード（AI Bot＝鬼 / 自律探索）を開始します。'
                    '開始直後はズル防止で視覚を閉じてカウントダウンを行い、'
                    '「もういいよ」またはカウント終了後に自動で部屋を探索します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'countdown_sec': {
                      'type': 'INTEGER',
                      'description': '待機カウントダウン秒数（既定 10、5〜20 秒）。',
                    },
                  },
                },
              },
              {
                'name': 'report_hide_and_seek_found',
                'description':
                    'かくれんぼ探索中のカメラ映像で隠れている人を見つけたときに即座に呼び出し、'
                    '喜びのダンスと発見タイム計測を確定させます。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'location_note': {
                      'type': 'STRING',
                      'description': '見つけた場所の短いメモ（例: ソファの裏、カーテンの影）。',
                    },
                  },
                },
              },
              {
                'name': 'stop_hide_and_seek',
                'description': 'かくれんぼモードを終了します（必要に応じてホーム原点へ帰還）。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'return_home': {
                      'type': 'BOOLEAN',
                      'description': '終了前にホーム原点へ戻るか（既定 false）。',
                    },
                  },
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
