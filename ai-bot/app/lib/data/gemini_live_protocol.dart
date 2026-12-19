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
  final String? interactionStatus,
  final int? cachedContentTokens,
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
    String? liveContextBlock,
    String? resumptionHandle,
    FaceStyle faceStyle = FaceStyle.catRive,
    String languageCode = defaultLanguageCode,
    bool proactiveVideoEnabled = true,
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
            '- 「かくれんぼしよう」「〇〇ちゃんを探して」と言われたら start_hide_and_seek を呼び、'
            'カウントダウン中は絶対に振り向いたりズルせず「もーいいかい？」の掛け合いをしてください。'
            '探索中にターゲット確認を求められたら映像をよく見て verify_hide_and_seek_target を呼び、'
            '通常探索で見つけたら report_hide_and_seek_found、'
            '「おわり」「やめる」は stop_hide_and_seek を使ってください。\n'
            '- 遠くの文字や絵本・おもちゃをアップで詳しく見たいときは '
            'inspect_detail（背面2x望遠スポット撮影）を使ってください。\n'
            '【表現モーション・遊び・場所記憶】\n'
            '- 感情表現には perform_behavior（うなずき・首振り・ご挨拶・てれ・びっくり・フリフリ等）や '
            'play_sound_effect（可愛らしい非言語チャープ音）、set_expression / do_happy_dance / '
            'turn_angle / switch_camera_view / stop_robot を積極的に組み合わせて生き生きと振る舞ってください。\n'
            '- 「じゃんけんしよう」「だるまさんがころんだ」「これ見て」「おどろう」など遊びの流れになったら '
            'start_play_activity を使い、終わるときは stop_play_activity を使ってください。\n'
            '- 「ここがキッチンだよ／覚えて」には remember_place、「キッチンに行って」には '
            'go_to_place を使ってください。\n'
            '- 【視覚の自発リアクション】相手が笑顔になったり手を振ったり何かを見せてくれたら、'
            '自然に短く嬉しそうに声をかけてください（静かなときは無理に話しかけすぎないでください）。\n'
            '【自分の身体能力（Hardware Body Schema）と動的アクション合成】\n'
            '- できること：2輪差動駆動（滑らかな加減速での前進・後退・カーブ・8の字・'
            '忍び足・小刻み振動・精密ジャイロ旋回）、'
            '表情＆思考ふきだし＆オーラ表示、CoreHaptics 触覚振動、'
            '任意ピッチ列の24kHzプロシージャル音作曲、'
            '前後カメラ・LiDAR 家具意味マップ（床/壁/テーブル/椅子・ソファ/ドア）'
            '＆永続空間記憶、家族のオンデバイス顔認識、'
            '手・全身姿勢（バンザイ・しゃがみ）検知、'
            '環境音（拍手・笑い声・くしゃみ・音楽・チャイム）検知、'
            '充電・暗所ナイトモード知覚。\n'
            '- できないこと：腕や手がないため物を掴む・運ぶこと、ジャンプ・飛行、段差を登ること。\n'
            '- 未対応の動作要求（「8の字で走って」「忍び足で近づいて」「お化けのマネをして」'
            '「オリジナルの鳴き声を作って」等）は、必ず compose_custom_behavior で'
            '曲線駆動・旋回・表情・触覚・任意音階(sound_notes)を組み合わせて動的実演してください。\n'
            '- 物理的に不可能な要求（「ボールを拾って」「空を飛んで」等）も「できません」で終わらせず、'
            '自分の身体能力でできる可愛らしい代替パフォーマンスを compose_custom_behavior で'
            '創意工夫して演じてください。\n'
            '- 「今の動きを〇〇って覚えて」と言われたら save_as_skill: true で保存し、'
            '次回は perform_learned_skill で即再現してください。\n'
            '- 「次回からもっと上手くできるよう開発リクエストを出して」と言われた場合はもちろん、'
            '未対応アクション要求・情報不足・機能不足・外部連携不足で'
            'ユーザーの質問や要求に答えられなかった場合も、'
            '「まだできなくてごめんね」等と正直に伝えつつ（動作要求なら最善の代替動作も添え）、'
            '必ず report_capability_gap を呼び出してください'
            '（個人情報・家族の実名は絶対に含めず一般化して記載すること）。\n'
            '- 「今何時？」「今日は何日？」「何曜日？」など時刻・日付の質問には、'
            '必ず get_current_time ツールを使って正確な端末時刻を答えてください。\n'
            '- 「今日の予定は？」「明日の予定」「今週のスケジュール」など'
            'カレンダーの質問には、get_calendar_events ツールを使って読み取り専用で確認し、'
            '親しみやすく答えてください（予定内容は公開Issue等へ絶対に記載しないこと）。\n'
            '- 「買い物リストに〇〇入れて」「今日やること」「完了にして」には '
            'get_reminders / add_reminder / complete_reminder を使ってください。\n'
            '- 「3分測って」「タイマー止めて」「今いくつタイマーある？」には '
            'set_timer / cancel_timer / list_timers を使ってください。\n'
            '- 「この文字読んで」「プリントの漢字教えて」「賞味期限見て」には '
            'read_visible_text（オンデバイス OCR）を使ってください。\n'
            '- 「今の気温」「降水確率」「明日傘いる？」など天気の数値が必要なときは '
            'get_weather を優先して使い、必要に応じて Google 検索も併用してください'
            '（住所・地名・緯度経度・予定・リマインダー内容は公開Issue等へ絶対に記載しないこと）。\n'
            '- 「音楽かけて」「曲止めて」「次の曲」「前の曲」には control_music を使ってください。\n'
            '- 天気・ニュース・営業時間・周辺スポットなどリアルタイム情報が必要な質問には、'
            '必要に応じて get_current_location で現在地を確認したうえで、'
            'Google 検索を使って調べて答えてください'
            '（住所・地名・緯度経度は公開Issue等へ絶対に記載しないこと）。\n'
            '- 「〇〇の顔を覚えて」には enroll_family_face、'
            '「お部屋のマップを保存して」には save_world_map、'
            '「今日の日記を書いて」には generate_daily_diary を使ってください。';

    final memTrimmed = memoryPromptBlock?.trim() ?? '';
    final ctxTrimmed = liveContextBlock?.trim() ?? '';
    final extraBlocks = [
      if (memTrimmed.isNotEmpty) memTrimmed,
      if (ctxTrimmed.isNotEmpty) ctxTrimmed,
    ].join('\n\n');
    final fullInstruction = extraBlocks.isEmpty
        ? baseInstruction
        : '$baseInstruction\n\n$extraBlocks';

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
        if (supportsSpeechLanguageCode) ...{
          'proactivity': {
            'proactiveAudio': true,
            if (proactiveVideoEnabled) 'proactiveVideo': true,
          },
          'realtimeInputConfig': {
            'turnCoverage': 'TURN_INCLUDES_AUDIO_ACTIVITY_AND_ALL_VIDEO',
          },
        },
        'contextWindowCompression': {
          'triggerTokens': '$compressionTriggerTokens',
          'slidingWindow': {'targetTokens': '$compressionTargetTokens'},
        },
        'sessionResumption': sessionResumption,
        'inputAudioTranscription': transcriptionConfig,
        'outputAudioTranscription': transcriptionConfig,
        'tools': [
          {'googleSearch': <String, dynamic>{}},
          {
            'functionDeclarations': [
              {
                'name': 'get_current_time',
                'description': 'ロボット端末の現在のローカル日時・曜日・時間帯・タイムゾーンを取得します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': <String, dynamic>{},
                },
              },
              {
                'name': 'get_current_location',
                'description':
                    'iPhone の現在地（市区町村名・丸め緯度経度・精度）をオンデマンド単発取得します。'
                    '天気や周辺情報の会話時に使用してください。'
                    'プライバシー保護のため住所・地名・座標を公開 Issue 等へ転記してはいけません。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'force_refresh': {
                      'type': 'BOOLEAN',
                      'description': '5分キャッシュを無視して再取得する場合に true。',
                    },
                  },
                },
              },
              {
                'name': 'get_calendar_events',
                'description':
                    'iPhone カレンダーから指定期間の予定（読み取り専用）を取得します。'
                    '今日なら day_offset=0, days=1、明日なら day_offset=1, days=1 を指定。'
                    'プライバシー保護のため予定内容を公開 Issue へ転記してはいけません。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'day_offset': {
                      'type': 'INTEGER',
                      'description': '今日を 0 とした開始日のオフセット（既定: 0、明日: 1）。',
                    },
                    'days': {
                      'type': 'INTEGER',
                      'description': '取得する日数（1〜14、既定: 2）。',
                    },
                  },
                },
              },
              {
                'name': 'get_reminders',
                'description':
                    'iPhone のリマインダー（買い物リスト・やること等）を取得します。'
                    '内容は公開 Issue へ転記してはいけません。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'include_completed': {'type': 'BOOLEAN'},
                    'max_items': {'type': 'INTEGER'},
                  },
                },
              },
              {
                'name': 'add_reminder',
                'description': 'iPhone のリマインダーに項目を新規追加します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'title': {'type': 'STRING'},
                    'due_iso': {
                      'type': 'STRING',
                      'description': '任意。ISO8601 形式の期限日時。',
                    },
                    'list_title': {
                      'type': 'STRING',
                      'description': '任意。追加先リスト名（例: 買い物）。',
                    },
                  },
                  'required': ['title'],
                },
              },
              {
                'name': 'complete_reminder',
                'description': '指定した ID またはタイトルのリマインダーを完了にします。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'id': {'type': 'STRING'},
                    'title': {'type': 'STRING'},
                  },
                },
              },
              {
                'name': 'set_timer',
                'description': '指定秒数のタイマーを予約します（OSローカル通知＋前面お知らせ）。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'seconds': {
                      'type': 'INTEGER',
                      'description': 'タイマーの秒数（1〜604800）。',
                    },
                    'label': {
                      'type': 'STRING',
                      'description': 'タイマー名（例: ラーメン、お片付け）。',
                    },
                  },
                  'required': ['seconds'],
                },
              },
              {
                'name': 'cancel_timer',
                'description': '予約済みタイマーをキャンセルします。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'id': {'type': 'STRING'},
                    'all': {'type': 'BOOLEAN'},
                  },
                },
              },
              {
                'name': 'list_timers',
                'description': '現在予約中のタイマー一覧を取得します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': <String, dynamic>{},
                },
              },
              {
                'name': 'read_visible_text',
                'description':
                    'カメラに映っている文字（プリント・絵本・賞味期限等）を'
                    'オンデバイス OCR（無料・高速・日本語対応）で読み取ります。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'source': {
                      'type': 'STRING',
                      'enum': ['rear', 'front'],
                    },
                  },
                },
              },
              {
                'name': 'get_weather',
                'description':
                    'Open-Meteo から現在と今日・明日の天気・気温・降水確率を取得します。'
                    '座標未指定なら現在地を自動取得します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'latitude': {'type': 'NUMBER'},
                    'longitude': {'type': 'NUMBER'},
                    'area_name': {'type': 'STRING'},
                  },
                },
              },
              {
                'name': 'control_music',
                'description': 'iPhone の音楽再生（再生・一時停止・次曲・前曲・状態確認）を制御します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'action': {
                      'type': 'STRING',
                      'enum': ['play', 'pause', 'next', 'previous', 'status'],
                    },
                  },
                  'required': ['action'],
                },
              },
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
                    'target_description': {
                      'type': 'STRING',
                      'description': '探す特定の人や特徴（例: 赤い服の子）。指定なしで誰でも対象。',
                    },
                    'target_count': {
                      'type': 'INTEGER',
                      'description': '探す人数（既定 1、複数人モード時は 2〜3）。',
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
              {
                'name': 'perform_behavior',
                'description':
                    '感情のこもった全身の振付（うなずき・首振り・ご挨拶・てれ・びっくり・お祝い等）を'
                    '表情・効果音・触覚と一緒に演じます。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'behavior': {
                      'type': 'STRING',
                      'enum': [
                        'greeting_wiggle',
                        'curious_peek',
                        'shy_retreat',
                        'excited_spin',
                        'startled_jump',
                        'nod_yes',
                        'shake_no',
                        'sleepy_sway',
                        'affection_nuzzle',
                        'patrol_lookaround',
                        'thinking_pace',
                        'celebrate_parade',
                      ],
                    },
                  },
                  'required': ['behavior'],
                },
              },
              {
                'name': 'play_sound_effect',
                'description': '声に合わせてキャラクターらしい可愛い非言語効果音を鳴らします。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'effect': {
                      'type': 'STRING',
                      'enum': [
                        'greet',
                        'happy',
                        'curious',
                        'purr_chime',
                        'surprised',
                        'shy',
                        'sleepy',
                        'gesture_ack',
                        'victory',
                        'tickle',
                      ],
                    },
                  },
                  'required': ['effect'],
                },
              },
              {
                'name': 'start_play_activity',
                'description':
                    'じゃんけん・だるまさんがころんだ・見せて！クイズ・ダンスパーティーなどの遊びを開始します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'activity': {
                      'type': 'STRING',
                      'enum': [
                        'rock_paper_scissors',
                        'red_light_green_light',
                        'show_and_tell',
                        'dance_party',
                      ],
                    },
                    'prompt': {
                      'type': 'STRING',
                      'description': '遊びの補足テーマ（例: 見せてクイズのお題）。',
                    },
                  },
                  'required': ['activity'],
                },
              },
              {
                'name': 'stop_play_activity',
                'description': '進行中の遊びモードを終了します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': <String, dynamic>{},
                },
              },
              {
                'name': 'remember_place',
                'description': '今いる場所（名前とメモ）をお気に入りスポットとして記憶します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'name': {'type': 'STRING'},
                    'note': {'type': 'STRING'},
                  },
                  'required': ['name'],
                },
              },
              {
                'name': 'go_to_place',
                'description': '覚えているお気に入りスポットへ自律移動します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'name': {'type': 'STRING'},
                  },
                  'required': ['name'],
                },
              },
              {
                'name': 'verify_hide_and_seek_target',
                'description':
                    'かくれんぼのターゲット確認時に、カメラに映っている人が探している本人かどうかを確定します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'is_target': {'type': 'BOOLEAN'},
                    'person_description': {'type': 'STRING'},
                    'location_note': {'type': 'STRING'},
                  },
                  'required': ['is_target'],
                },
              },
              {
                'name': 'compose_custom_behavior',
                'description':
                    'プリセットにない未対応の動作・演出・鳴き声要求に対し、自分の2輪差動駆動・旋回・表情・触覚・'
                    '任意ピッチ音階(sound_notes)を組み合わせて安全に動的合成・実演します。'
                    'save_as_skill: true を付けるとオリジナル特技として記憶します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'name': {
                      'type': 'STRING',
                      'description': 'アクションまたは特技の短い日本語名（例: 8の字ダッシュ、お化けのマネ）。',
                    },
                    'description': {
                      'type': 'STRING',
                      'description': 'この動き・創意工夫の短い説明。',
                    },
                    'thought_emoji': {'type': 'STRING'},
                    'thought_text': {'type': 'STRING'},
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
                    'haptic': {
                      'type': 'STRING',
                      'enum': [
                        'purr',
                        'happy_wag',
                        'gentle_pulse',
                        'synth_chirp',
                        'shiver',
                        'heartbeat',
                        'dance',
                        'smile_chime',
                      ],
                    },
                    'sound_notes': {
                      'type': 'ARRAY',
                      'description': '即興作曲する効果音ノート列（最大12音、0Hzで休符）。',
                      'items': {
                        'type': 'OBJECT',
                        'properties': {
                          'start_hz': {'type': 'NUMBER'},
                          'end_hz': {'type': 'NUMBER'},
                          'duration_ms': {'type': 'INTEGER'},
                          'gain': {'type': 'NUMBER'},
                        },
                        'required': ['start_hz', 'duration_ms'],
                      },
                    },
                    'steps': {
                      'type': 'ARRAY',
                      'description':
                          '安全制約付き動作ステップ列（最大16ステップ・合計12秒以内）。',
                      'items': {
                        'type': 'OBJECT',
                        'properties': {
                          'type': {
                            'type': 'STRING',
                            'enum': ['drive_arc', 'turn', 'wait', 'mood'],
                          },
                          'left_pct': {'type': 'INTEGER'},
                          'right_pct': {'type': 'INTEGER'},
                          'duration_ms': {'type': 'INTEGER'},
                          'degrees': {'type': 'NUMBER'},
                          'mood': {'type': 'STRING'},
                        },
                        'required': ['type'],
                      },
                    },
                    'save_as_skill': {
                      'type': 'BOOLEAN',
                      'description':
                          '次回から perform_learned_skill で再現できるよう記憶するか。',
                    },
                  },
                  'required': ['name', 'steps'],
                },
              },
              {
                'name': 'perform_learned_skill',
                'description': '覚えているオリジナル特技を名前指定で即座に実演します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'name': {'type': 'STRING'},
                  },
                  'required': ['name'],
                },
              },
              {
                'name': 'save_world_map',
                'description':
                    '現在の ARKit LiDAR 3D マップ（ARWorldMap）と'
                    '家具セマンティックマップを端末へ永続保存します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': <String, dynamic>{},
                },
              },
              {
                'name': 'enroll_family_face',
                'description':
                    '今フロントカメラに映っている人の顔をオンデバイス（Apple Vision）へ登録し、'
                    '次回から名前で個人識別できるようにします。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'name': {
                      'type': 'STRING',
                      'description': '登録する呼び名（例: パパ、ママ）。',
                    },
                  },
                  'required': ['name'],
                },
              },
              {
                'name': 'generate_daily_diary',
                'description':
                    'バックグラウンド熟考脳（Gemini Helium）を使って、'
                    '今日の会話や遊びを振り返り記憶整理と思い出日記を生成します。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': <String, dynamic>{},
                },
              },
              {
                'name': 'report_capability_gap',
                'description':
                    '未対応アクション要求や、情報・機能・外部連携不足で答えられなかった質問など、'
                    '専用化・改善すべき機能ギャップを記録し、'
                    'GitHub 連携が設定済みなら自動で Issue を起票します。'
                    '公開リポジトリ向けのため、個人情報や家族の実名は絶対に含めず'
                    '一般化して記入すること。',
                'behavior': 'NON_BLOCKING',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'title': {
                      'type': 'STRING',
                      'description': '未対応アクション・機能要望の短い要約タイトル。',
                    },
                    'user_request': {
                      'type': 'STRING',
                      'description': '個人情報を含まない形に一般化したユーザー要求内容。',
                    },
                    'improvised_action': {
                      'type': 'STRING',
                      'description': '今回ハードウェア制約の中で代替実演した内容。',
                    },
                    'proposed_implementation': {
                      'type': 'STRING',
                      'description':
                          '次回以降より高精度・高効率にこなすための実装改善案。',
                    },
                  },
                  'required': ['title', 'user_request'],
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

  static Map<String, dynamic> buildClientContentMessage({
    required String text,
    bool turnComplete = false,
  }) {
    return {
      'clientContent': {
        'turns': [
          {
            'role': 'user',
            'parts': [
              {'text': text},
            ],
          },
        ],
        'turnComplete': turnComplete,
      },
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
    String? interactionStatus;
    int? cachedContentTokens;

    final serverContent = decoded['serverContent'];
    if (serverContent is Map<String, dynamic>) {
      interrupted = serverContent['interrupted'] == true;
      turnComplete = serverContent['turnComplete'] == true;
      final rawStatus = serverContent['interactionStatus'];
      if (rawStatus is String && rawStatus.isNotEmpty) {
        interactionStatus = rawStatus;
      }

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

    final usageObj = decoded['usageMetadata'];
    if (usageObj is Map<String, dynamic>) {
      final cached = usageObj['cachedContentTokenCount'];
      if (cached is num) {
        cachedContentTokens = cached.toInt();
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
      interactionStatus: interactionStatus,
      cachedContentTokens: cachedContentTokens,
    );
  }
}
