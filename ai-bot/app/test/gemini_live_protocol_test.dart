import 'dart:async';
import 'dart:convert';

import 'package:ai_bot_app/data/calendar_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/location_service.dart';
import 'package:ai_bot_app/data/music_service.dart';
import 'package:ai_bot_app/data/notification_service.dart';
import 'package:ai_bot_app/data/weather_service.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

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
      'builds setup message with memory, compression, googleSearch, '
      'and 43 tools',
      () {
        final setupMsg = GeminiLiveProtocol.buildSetupMessage(
          memoryPromptBlock: '【これまでの記憶】\n- [profile] 犬が大好き',
          liveContextBlock: '【現在のコンテキスト】時間帯:ひる / 元気:85%',
          resumptionHandle: 'resume_tok_999',
        );
        final setup = setupMsg['setup'] as Map<String, dynamic>;
        expect(setup['model'], 'models/gemini-4-live');

        final genConfig = setup['generationConfig'] as Map<String, dynamic>;
        expect(genConfig['responseModalities'], ['AUDIO']);
        final speechConfig = genConfig['speechConfig'] as Map<String, dynamic>;
        expect(speechConfig['languageCode'], 'ja-JP');
        expect(
          ((speechConfig['voiceConfig']
                  as Map<String, dynamic>)['prebuiltVoiceConfig']
              as Map<String, dynamic>)['voiceName'],
          'Leda',
        );
        expect(setup['inputAudioTranscription'], {
          'languageCodes': ['ja-JP'],
        });
        expect(setup['outputAudioTranscription'], {
          'languageCodes': ['ja-JP'],
        });

        final sysParts =
            (setup['systemInstruction'] as Map<String, dynamic>)['parts']
                as List<dynamic>;
        final sysText =
            (sysParts.first as Map<String, dynamic>)['text'] as String;
        expect(sysText, contains('みみちゃん'));
        expect(sysText, contains('言語厳守'));
        expect(sysText, contains('音声発話ルール'));
        expect(sysText, contains('Hardware Body Schema'));
        expect(sysText, contains('compose_custom_behavior'));
        expect(sysText, contains('report_capability_gap'));
        expect(sysText, contains('犬が大好き'));
        expect(sysText, contains('時間帯:ひる'));
        expect(setup['proactivity'], {
          'proactiveAudio': true,
          'proactiveVideo': true,
        });
        expect(setup['realtimeInputConfig'], {
          'turnCoverage': 'TURN_INCLUDES_AUDIO_ACTIVITY_AND_ALL_VIDEO',
        });

        // 旧モデル指定時は speechConfig.languageCode / proactivity を省略する後方互換を確認
        final legacySetup =
            GeminiLiveProtocol.buildSetupMessage(
                  modelName: 'gemini-3.8-live',
                )['setup']
                as Map<String, dynamic>;
        final legacySpeech =
            (legacySetup['generationConfig']
                    as Map<String, dynamic>)['speechConfig']
                as Map<String, dynamic>;
        expect(legacySpeech.containsKey('languageCode'), isFalse);
        expect(legacySetup.containsKey('proactivity'), isFalse);

        // proactiveVideoEnabled: false の場合は proactiveVideo キーを省略する
        final quietVideoSetup =
            GeminiLiveProtocol.buildSetupMessage(
                  proactiveVideoEnabled: false,
                )['setup']
                as Map<String, dynamic>;
        expect(quietVideoSetup['proactivity'], {'proactiveAudio': true});

        final expectedByStyle = <FaceStyle, (String voice, String keyword)>{
          FaceStyle.catRive: ('Leda', 'みみちゃん'),
          FaceStyle.catIllust: ('Leda', '〜にゃん'),
          FaceStyle.oneesanRive: ('Achernar', 'ここねお姉さん'),
          FaceStyle.oneesanIllust: ('Achernar', 'ここねお姉さん'),
          FaceStyle.dogRive: ('Puck', 'ラブさん'),
          FaceStyle.dogIllust: ('Puck', '〜だワン'),
          FaceStyle.kaomojiRive: ('Zephyr', 'カオモジボット'),
        };
        for (final entry in expectedByStyle.entries) {
          final styleSetup =
              GeminiLiveProtocol.buildSetupMessage(
                    faceStyle: entry.key,
                  )['setup']
                  as Map<String, dynamic>;
          final styleGen =
              styleSetup['generationConfig'] as Map<String, dynamic>;
          final styleSpeech = styleGen['speechConfig'] as Map<String, dynamic>;
          expect(styleSpeech['languageCode'], 'ja-JP');
          expect(
            ((styleSpeech['voiceConfig']
                    as Map<String, dynamic>)['prebuiltVoiceConfig']
                as Map<String, dynamic>)['voiceName'],
            entry.value.$1,
          );
          final parts =
              (styleSetup['systemInstruction'] as Map<String, dynamic>)['parts']
                  as List<dynamic>;
          final instr = (parts.first as Map<String, dynamic>)['text'] as String;
          expect(instr, contains(entry.value.$2));
          expect(instr, contains('start_spatial_exploration'));
          expect(instr, contains('navigate_to_waypoint'));
          expect(instr, contains('return_home'));
          expect(instr, contains('start_hide_and_seek'));
          expect(instr, contains('report_hide_and_seek_found'));
          expect(instr, contains('stop_hide_and_seek'));
        }

        expect(setup['contextWindowCompression'], {
          'triggerTokens': '25000',
          'slidingWindow': {'targetTokens': '8000'},
        });
        final customSetup =
            GeminiLiveProtocol.buildSetupMessage(
                  compressionTriggerTokens: 16000,
                  compressionTargetTokens: 6000,
                )['setup']
                as Map<String, dynamic>;
        expect(customSetup['contextWindowCompression'], {
          'triggerTokens': '16000',
          'slidingWindow': {'targetTokens': '6000'},
        });
        expect(
          (setup['sessionResumption'] as Map<String, dynamic>)['handle'],
          'resume_tok_999',
        );

        final tools = setup['tools'] as List<dynamic>;
        expect(
          tools.any(
            (t) => (t as Map<String, dynamic>).containsKey('googleSearch'),
          ),
          isTrue,
        );
        final fnTool = tools
            .cast<Map<String, dynamic>>()
            .firstWhere((t) => t.containsKey('functionDeclarations'));
        final decls = fnTool['functionDeclarations'] as List<dynamic>;
        expect(decls.length, 43);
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
            'start_spatial_exploration',
            'stop_spatial_exploration',
            'navigate_to_waypoint',
            'return_home',
            'inspect_detail',
            'start_hide_and_seek',
            'report_hide_and_seek_found',
            'stop_hide_and_seek',
            'perform_behavior',
            'play_sound_effect',
            'start_play_activity',
            'stop_play_activity',
            'remember_place',
            'go_to_place',
            'verify_hide_and_seek_target',
            'compose_custom_behavior',
            'perform_learned_skill',
            'save_world_map',
            'enroll_family_face',
            'generate_daily_diary',
            'report_capability_gap',
            'get_current_time',
            'get_current_location',
            'get_calendar_events',
            'get_reminders',
            'add_reminder',
            'complete_reminder',
            'set_timer',
            'cancel_timer',
            'list_timers',
            'read_visible_text',
            'get_weather',
            'control_music',
          ]),
        );
      },
    );

    test(
      'parses interactionStatus, cachedContentTokens, and builds '
      'clientContent',
      () {
        final msg = GeminiLiveProtocol.buildClientContentMessage(
          text: '周囲状況メモ: 笑顔',
        );
        expect(
          (msg['clientContent'] as Map<String, dynamic>)['turnComplete'],
          isFalse,
        );
        final parsed = GeminiLiveProtocol.parseServerMessage(
          jsonEncode({
            'serverContent': {
              'interactionStatus': 'IDLE',
              'turnComplete': true,
            },
            'usageMetadata': {'cachedContentTokenCount': 4096},
          }),
        );
        expect(parsed.interactionStatus, 'IDLE');
        expect(parsed.cachedContentTokens, 4096);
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

  group('GeminiLiveService', () {
    test('safely ignores sends when disconnected without throwing', () {
      final svc = GeminiLiveService();
      addTearDown(svc.dispose);

      expect(() {
        svc
          ..sendText('hello')
          ..sendAudioPcm16k(Uint8List.fromList([1, 2, 3, 4]))
          ..sendVideoFrameJpeg(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]))
          ..sendToolResponse(
            id: 'id1',
            name: 'stop_robot',
            result: {'stopped': true},
          );
      }, returnsNormally);
    });

    test('reports unexpected non-1000 close code and reason', () async {
      final fakeSink = _FakeWebSocketSink();
      final incoming = StreamController<dynamic>.broadcast();
      final fakeChannel = _FakeWebSocketChannel(
        stream: incoming.stream,
        sink: fakeSink,
      );
      final svc = GeminiLiveService(channelFactory: (_) => fakeChannel);
      final errors = <String>[];
      final errSub = svc.errorStream.listen(errors.add);
      addTearDown(() async {
        await errSub.cancel();
        await incoming.close();
        await fakeSink.close();
        await svc.dispose();
      });

      final connectFuture = svc.connect(apiKey: 'test-key');
      await Future<void>.delayed(Duration.zero);
      incoming.add(jsonEncode({'setupComplete': <String, dynamic>{}}));
      expect(await connectFuture, isTrue);

      fakeChannel
        ..closeCode = 1008
        ..closeReason = 'policy error';
      await incoming.close();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(svc.isConnected, isFalse);
      expect(
        errors.any(
          (e) => e.contains('code=1008') && e.contains('policy error'),
        ),
        isTrue,
      );
    });

    test(
      'configureSessionOptions updates setup frame and sendContextNote sends '
      'turnComplete=false clientContent',
      () async {
        final fakeSink = _FakeWebSocketSink();
        final incoming = StreamController<dynamic>.broadcast();
        final fakeChannel = _FakeWebSocketChannel(
          stream: incoming.stream,
          sink: fakeSink,
        );
        final svc = GeminiLiveService(channelFactory: (_) => fakeChannel);
        addTearDown(() async {
          await incoming.close();
          await fakeSink.close();
          await svc.dispose();
        });

        svc.configureSessionOptions(
          proactiveVideoEnabled: false,
          liveContextBlock: '【テストコンテキスト】ナイトモード中',
        );
        final connectFuture = svc.connect(apiKey: 'test-key');
        await Future<void>.delayed(Duration.zero);
        incoming.add(jsonEncode({'setupComplete': <String, dynamic>{}}));
        expect(await connectFuture, isTrue);

        final setupPayload =
            jsonDecode(fakeSink.added.first as String) as Map<String, dynamic>;
        final setup = setupPayload['setup'] as Map<String, dynamic>;
        expect(setup['proactivity'], {'proactiveAudio': true});
        final sysText =
            (((setup['systemInstruction'] as Map<String, dynamic>)['parts']
                        as List<dynamic>)
                    .first
                as Map<String, dynamic>)['text'] as String;
        expect(sysText, contains('ナイトモード中'));

        svc.sendContextNote('[環境] 暗くなったよ');
        final notePayload =
            jsonDecode(fakeSink.added.last as String) as Map<String, dynamic>;
        final clientContent =
            notePayload['clientContent'] as Map<String, dynamic>;
        expect(clientContent['turnComplete'], isFalse);
        final turnParts =
            ((clientContent['turns'] as List<dynamic>).first
                    as Map<String, dynamic>)['parts']
                as List<dynamic>;
        expect(
          (turnParts.first as Map<String, dynamic>)['text'],
          '[環境] 暗くなったよ',
        );
      },
    );
  });

  group('CalendarService Pigeon contract', () {
    setUp(TestWidgetsFlutterBinding.ensureInitialized);

    test('parses authorized events and handles denied / missing', () async {
      final start = DateTime(2026, 12, 19);
      final end = DateTime(2026, 12, 21);

      final okApi = _FakeCalendarHostApi(
        eventsResponse: CalendarEventsResponseDto(
          authorized: true,
          events: [
            CalendarEventDto(
              id: 'ev1',
              title: 'ミーティング',
              startIso: '2026-12-20T01:00:00Z',
              endIso: '2026-12-20T02:00:00Z',
              isAllDay: false,
              calendarTitle: '仕事',
              location: 'オンライン',
            ),
          ],
        ),
      );
      final svc = CalendarService(api: okApi);
      final ok = await svc.getEvents(start: start, end: end);
      expect(ok.authorized, isTrue);
      expect(ok.events, hasLength(1));
      expect(ok.events.first.title, 'ミーティング');
      expect(ok.events.first.toToolJson()['calendar'], '仕事');
      expect(ok.events.first.toToolJson()['location'], 'オンライン');

      final deniedSvc = CalendarService(
        api: _FakeCalendarHostApi(
          eventsResponse: CalendarEventsResponseDto(
            authorized: false,
            status: 'denied',
            events: const [],
          ),
        ),
      );
      final denied = await deniedSvc.getEvents(start: start, end: end);
      expect(denied.authorized, isFalse);
      expect(denied.status, 'denied');
      expect(denied.events, isEmpty);

      final missingSvc = CalendarService();
      final missing = await missingSvc.getEvents(start: start, end: end);
      expect(missing.authorized, isFalse);
      expect(missing.status, 'unavailable');
    });
  });

  group('LocationService Pigeon contract', () {
    setUp(TestWidgetsFlutterBinding.ensureInitialized);

    test('parses location response and handles denied / missing', () async {
      final okApi = _FakeLocationHostApi(
        LocationResponseDto(
          authorized: true,
          latitude: 35.6812,
          longitude: 139.7671,
          accuracyM: 100,
          areaName: '東京都千代田区',
          country: '日本',
        ),
      );
      final svc = LocationService(api: okApi);
      final ok = await svc.getCurrentLocation(forceRefresh: true);
      expect(okApi.lastForceRefresh, isTrue);
      expect(ok.authorized, isTrue);
      expect(ok.hasCoordinates, isTrue);
      expect(ok.areaName, '東京都千代田区');
      expect(ok.toToolJson()['area_name'], '東京都千代田区');
      expect(ok.toToolJson()['accuracy_m'], 100.0);

      final deniedSvc = LocationService(
        api: _FakeLocationHostApi(
          LocationResponseDto(authorized: false, status: 'denied'),
        ),
      );
      final denied = await deniedSvc.getCurrentLocation();
      expect(denied.authorized, isFalse);
      expect(denied.hasCoordinates, isFalse);
      expect(denied.status, 'denied');

      final missingSvc = LocationService();
      final missing = await missingSvc.getCurrentLocation();
      expect(missing.authorized, isFalse);
      expect(missing.status, 'unavailable');
    });
  });

  group('Lifestyle services & memory prompt priority', () {
    setUp(TestWidgetsFlutterBinding.ensureInitialized);

    test('WeatherService parses Open-Meteo response and WMO codes', () async {
      final svc = WeatherService(
        getJson: (uri) async {
          expect(uri.host, 'api.open-meteo.com');
          return jsonEncode({
            'current': {
              'temperature_2m': 14.5,
              'apparent_temperature': 13.0,
              'weather_code': 1,
              'wind_speed_10m': 8.2,
            },
            'daily': {
              'weather_code': [1, 61],
              'temperature_2m_max': [17.0, 12.0],
              'temperature_2m_min': [7.0, 6.0],
              'precipitation_probability_max': [10, 80],
            },
          });
        },
      );
      final res = await svc.fetchWeather(
        latitude: 35.6812,
        longitude: 139.7671,
        areaName: '東京都千代田区',
      );
      expect(res['ok'], isTrue);
      expect(res['current_weather'], '晴れ');
      expect(res['tomorrow_weather'], '雨');
      expect(res['tomorrow_precip_prob_pct'], 80);
    });

    test(
      'NotificationService, MusicService, OCR & Reminders contracts',
      () async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const camCh = MethodChannel('ai_bot/camera');
        addTearDown(() => messenger.setMockMethodCallHandler(camCh, null));
        messenger.setMockMethodCallHandler(
          camCh,
          (call) async => {
            'ok': true,
            'source': 'rear',
            'text': '牛乳 2026-12-25',
            'lines': ['牛乳 2026-12-25'],
          },
        );

        final notif = NotificationService(api: _FakeNotificationHostApi());
        expect(
          (await notif.scheduleTimer(id: 't1', label: 'ラーメン', seconds: 180))[
            'scheduled'
          ],
          isTrue,
        );
        expect(await notif.listTimers(), hasLength(1));
        expect((await notif.cancelTimer(id: 't1'))['cancelled'], isTrue);

        final music = MusicService(api: _FakeMusicHostApi());
        expect((await music.control('play'))['isPlaying'], isTrue);

        final cam = DualCameraService();
        expect((await cam.recognizeText())['text'], '牛乳 2026-12-25');

        final cal = CalendarService(
          api: _FakeCalendarHostApi(
            remindersResponse: RemindersResponseDto(
              authorized: true,
              reminders: [
                ReminderDto(
                  id: 'r1',
                  title: '牛乳を買う',
                  completed: false,
                  listTitle: '買い物',
                ),
              ],
            ),
          ),
        );
        final rems = await cal.getReminders();
        expect(rems.authorized, isTrue);
        expect(rems.reminders.first.title, '牛乳を買う');
        expect((await cal.addReminder(title: '卵を買う'))['added'], isTrue);
        expect((await cal.completeReminder(id: 'r1'))['completed'], isTrue);
      },
    );

    test('buildPromptMemoryBlock prioritizes recent turns and 3 diaries', () {
      var snap = BotMemorySnapshot.empty;
      for (var i = 0; i < 4; i++) {
        snap = snap.addDiaryEntry(
          DiaryEntry(
            id: 'd$i',
            dateKey: '2026-12-1${5 + i}',
            title: '日記$i',
            summary: 'まとめ$i',
            createdAt: DateTime(2026, 12, 15 + i),
          ),
        );
      }
      for (var i = 0; i < 35; i++) {
        snap = snap.addFact(
          category: 'episode',
          content: 'とても長い記憶テキスト_${i}_${'あ' * 120}',
        );
      }
      snap = snap.appendTurn(role: 'user', text: '直近の会話ターン');

      final block = snap.buildPromptMemoryBlock(assistantName: 'みみ');
      expect(block, contains('直近の会話ターン'));
      expect(block, contains('日記3'));
      expect(block, contains('日記2'));
      expect(block, contains('日記1'));
      expect(block, isNot(contains('日記0')));
    });
  });
}

class _FakeWebSocketSink() implements WebSocketSink {
  final List<dynamic> added = <dynamic>[];
  final Completer<void> _done = Completer<void>();

  @override
  void add(dynamic data) => added.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.drain<void>();

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    if (!_done.isCompleted) {
      _done.complete();
    }
  }

  @override
  Future<void> get done => _done.future;
}

class _FakeWebSocketChannel({
  required Stream<dynamic> stream,
  required WebSocketSink sink,
}) implements WebSocketChannel {
  final Stream<dynamic> _stream = stream;
  final WebSocketSink _sink = sink;

  @override
  Stream<dynamic> get stream => _stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  int? closeCode;

  @override
  String? closeReason;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  String? get protocol => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCalendarHostApi({
  final CalendarEventsResponseDto? eventsResponse,
  final RemindersResponseDto? remindersResponse,
}) extends CalendarHostApi {
  @override
  Future<CalendarEventsResponseDto> getEvents(
    int startMs,
    int endMs,
    int maxEvents,
  ) async =>
      eventsResponse ??
      CalendarEventsResponseDto(authorized: true, events: const []);

  @override
  Future<RemindersResponseDto> getReminders(
    bool includeCompleted,
    int maxItems,
  ) async =>
      remindersResponse ??
      RemindersResponseDto(authorized: true, reminders: const []);

  @override
  Future<ReminderMutationResponseDto> addReminder(
    String title,
    int? dueMs,
    String? listTitle,
  ) async => ReminderMutationResponseDto(
    authorized: true,
    succeeded: true,
    id: 'r2',
    title: title,
    listTitle: listTitle,
  );

  @override
  Future<ReminderMutationResponseDto> completeReminder(
    String? id,
    String? title,
  ) async => ReminderMutationResponseDto(
    authorized: true,
    succeeded: true,
    id: id,
    title: title,
  );
}

class _FakeLocationHostApi(final LocationResponseDto response)
    extends LocationHostApi {
  bool? lastForceRefresh;

  @override
  Future<LocationResponseDto> getCurrentLocation(bool forceRefresh) async {
    lastForceRefresh = forceRefresh;
    return response;
  }
}

class _FakeNotificationHostApi() extends NotificationHostApi {
  @override
  Future<TimerScheduleResponseDto> scheduleTimer(
    String id,
    String label,
    int seconds,
  ) async => TimerScheduleResponseDto(
    scheduled: true,
    authorized: true,
    id: id,
    label: label,
    seconds: seconds,
  );

  @override
  Future<TimerCancelResponseDto> cancelTimer(
    String? id,
    bool cancelAll,
  ) async => TimerCancelResponseDto(cancelled: true, count: 1);

  @override
  Future<List<ScheduledTimerDto>> listTimers() async => [
    ScheduledTimerDto(id: 't1', label: 'ラーメン'),
  ];
}

class _FakeMusicHostApi() extends MusicHostApi {
  @override
  Future<MusicResponseDto> control(String action) async => MusicResponseDto(
    ok: true,
    authorized: true,
    isPlaying: action == 'play',
    playbackState: action == 'play' ? 'playing' : 'paused',
  );
}
