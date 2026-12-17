import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/arkit_spatial_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/haptics_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/data/thermal_monitor_service.dart';
import 'package:ai_bot_app/data/wake_word_service.dart';
import 'package:ai_bot_app/domain/character_profile.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('WakeWordMatcher', () {
    test('normalizes katakana, small vowels, and punctuation in Japanese', () {
      expect(WakeWordMatcher.normalizeJa('ミィちゃん！'), 'みいちゃん');
      expect(WakeWordMatcher.normalizeJa('  ここね、お姉さん♪ '), 'ここねお姉さん');
      expect(WakeWordMatcher.normalizeJa('ラブ・さん'), 'らぶさん');
    });

    test('matches keywords and extracts clean trailingText', () {
      final hit1 = WakeWordMatcher.match(
        'ミミチャン、こっち来て！',
        CharacterProfile.cat.wakeWords,
      );
      expect(hit1, isNotNull);
      expect(hit1!.keyword, 'みみちゃん');
      expect(hit1.trailingText, 'こっち来て');

      final hit2 = WakeWordMatcher.match(
        'みみちゃん',
        CharacterProfile.cat.wakeWords,
      );
      expect(hit2, isNotNull);
      expect(hit2!.trailingText, isEmpty);

      final hitKanji = WakeWordMatcher.match(
        '耳ちゃん、おどって',
        CharacterProfile.cat.wakeWords,
      );
      expect(hitKanji, isNotNull);
      expect(hitKanji!.keyword, '耳ちゃん');
      expect(hitKanji.trailingText, 'おどって');

      final hitDog = WakeWordMatcher.match(
        'ラブさん、こっち来て！',
        CharacterProfile.dog.wakeWords,
      );
      expect(hitDog, isNotNull);
      expect(hitDog!.keyword, 'ラブさん');
      expect(hitDog.trailingText, 'こっち来て');

      final miss = WakeWordMatcher.match(
        '今日はいい天気だね',
        CharacterProfile.cat.wakeWords,
      );
      expect(miss, isNull);
    });
  });

  group('WakeWordService channels', () {
    test(
      'handles MethodChannel, EventChannel, and MissingPluginException',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        const methodCh = MethodChannel('ai_bot/wake_word');
        const eventChName = 'ai_bot/wake_word_events';
        const codec = StandardMethodCodec();
        final calls = <MethodCall>[];

        binding.defaultBinaryMessenger.setMockMethodCallHandler(methodCh, (
          call,
        ) async {
          calls.add(call);
          if (call.method == 'isSupported') {
            return true;
          }
          if (call.method == 'startListening') {
            return true;
          }
          return null;
        });
        binding.defaultBinaryMessenger.setMockMessageHandler(eventChName, (
          msg,
        ) async {
          final call = codec.decodeMethodCall(msg);
          if (call.method == 'listen' || call.method == 'cancel') {
            return codec.encodeSuccessEnvelope(null);
          }
          return null;
        });
        addTearDown(() {
          binding.defaultBinaryMessenger.setMockMethodCallHandler(
            methodCh,
            null,
          );
          binding.defaultBinaryMessenger.setMockMessageHandler(
            eventChName,
            null,
          );
        });

        final svc = WakeWordService();
        expect(await svc.isSupported(), isTrue);
        expect(
          await svc.startListening(keywords: CharacterProfile.cat.wakeWords),
          isTrue,
        );
        expect(svc.isListening, isTrue);

        final hits = <WakeWordHit>[];
        final sub = svc.events.listen(hits.add);
        await Future<void>.delayed(Duration.zero);
        await binding.defaultBinaryMessenger.handlePlatformMessage(
          eventChName,
          codec.encodeSuccessEnvelope({
            'keyword': 'みみちゃん',
            'transcript': 'みみちゃん、おどって',
            'trailingText': 'おどって',
          }),
          (_) {},
        );
        await Future<void>.delayed(Duration.zero);
        expect(hits.single.keyword, 'みみちゃん');
        expect(hits.single.trailingText, 'おどって');

        await svc.stopListening();
        expect(svc.isListening, isFalse);
        expect(calls.last.method, 'stopListening');
        await sub.cancel();

        // MissingPluginException 時も安全にフォールバックする
        binding.defaultBinaryMessenger.setMockMethodCallHandler(methodCh, null);
        expect(await svc.isSupported(), isFalse);
        expect(await svc.startListening(keywords: ['みみちゃん']), isFalse);
        await svc.stopListening();
      },
    );
  });

  group('RobotController wake word integration', () {
    void installChannelMocks(TestWidgetsFlutterBinding binding) {
      const permCh = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      const sensorsCh = MethodChannel(
        'dev.fluttercommunity.plus/sensors/method',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(permCh, (
        c,
      ) async {
        if (c.method == 'checkPermissionStatus') {
          return 1;
        }
        if (c.method == 'requestPermissions' && c.arguments is List) {
          return <int, int>{
            for (final id in c.arguments as List<dynamic>) (id as int): 1,
          };
        }
        return null;
      });
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        sensorsCh,
        (_) async => null,
      );
      addTearDown(() {
        binding.defaultBinaryMessenger.setMockMethodCallHandler(permCh, null);
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          sensorsCh,
          null,
        );
      });
    }

    test(
      'starts on-device wake listening, triggers Live without mic conflict, '
      'and resumes after disconnect',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        final timeline = <String>[];
        final fakeHaptics = _FakeHapticsService();
        final fakeThermal = _FakeThermalMonitorService();
        final fakeCam = _FakeDualCameraService();
        final fakeSpatial = _FakeArkitSpatialService();
        final fakeAudio = _FakeLiveAudioService(timeline);
        final fakeLive = _FakeGeminiLiveService(timeline);
        final fakeWake = _FakeWakeWordService(timeline);
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            hapticsServiceProvider.overrideWithValue(fakeHaptics),
            thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
            dualCameraServiceProvider.overrideWithValue(fakeCam),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            wakeWordServiceProvider.overrideWithValue(fakeWake),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          await fakeThermal.dispose();
          await fakeCam.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          await fakeLive.dispose();
          await fakeWake.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final ctrl = container.read(robotControllerProvider.notifier);

        // API キー未設定時はウェイクワード待機しない
        expect(
          container.read(robotControllerProvider).wakeWordListening,
          isFalse,
        );

        // API キー設定で自動待機開始（既定キャラ=みみちゃん）
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(apiKey: 'dummy'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          container.read(robotControllerProvider).wakeWordListening,
          isTrue,
        );
        expect(fakeWake.lastKeywords, CharacterProfile.cat.wakeWords);

        // キャラ切替でキーワード更新（ここねお姉さん）
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(faceStyle: FaceStyle.oneesanRive),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(fakeWake.lastKeywords, CharacterProfile.oneesan.wakeWords);

        // ウェイクワード単独検知 -> 先に stopListening してから Live 開始し wakeLiveCue 送信
        timeline.clear();
        fakeWake.emitHit(
          const WakeWordHit(keyword: 'ここね', transcript: 'ここね'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final liveState = container.read(robotControllerProvider);
        expect(liveState.liveConnected, isTrue);
        expect(liveState.wakeWordListening, isFalse);
        expect(fakeHaptics.played, contains(PetHapticPattern.smileChime));
        expect(fakeLive.sentTexts.last, CharacterProfile.oneesan.wakeLiveCue);
        expect(
          timeline.indexOf('stopWake'),
          lessThan(timeline.indexOf('startAudio')),
        );

        // Live 切断で自動的にウェイクワード待機へ復帰
        await ctrl.stopLiveSession();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(
          container.read(robotControllerProvider).wakeWordListening,
          isTrue,
        );

        // 発熱 critical で一時停止し、nominal 復帰で再開
        fakeThermal.emit(DeviceThermalLevel.critical);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          container.read(robotControllerProvider).wakeWordListening,
          isFalse,
        );
        fakeThermal.emit(DeviceThermalLevel.nominal);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          container.read(robotControllerProvider).wakeWordListening,
          isTrue,
        );

        // クールダウン後に後続発話つき検知 -> 発話全体を Live へ渡す
        await Future<void>.delayed(
          const Duration(seconds: 2, milliseconds: 50),
        );
        fakeWake.emitHit(
          const WakeWordHit(
            keyword: 'ここね',
            transcript: 'ここね、こっち来て',
            trailingText: 'こっち来て',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(fakeLive.sentTexts.last, 'ここね、こっち来て');

        // 設定で OFF にしたまま切断すると再開しない
        await ctrl.stopLiveSession();
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(wakeWordEnabled: false),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          container.read(robotControllerProvider).wakeWordListening,
          isFalse,
        );

        // SettingsRepository の永続化も復元できる
        final repo = SettingsRepository();
        await repo.save(
          const RobotSettings(apiKey: 'k', wakeWordEnabled: false),
        );
        final loaded = await repo.load();
        expect(loaded.wakeWordEnabled, isFalse);
      },
    );
  });
}

class _FakeHapticsService() extends HapticsService {
  final List<PetHapticPattern> played = <PetHapticPattern>[];

  @override
  Future<void> play(PetHapticPattern pattern) async {
    played.add(pattern);
  }
}

class _FakeThermalMonitorService() extends ThermalMonitorService {
  final _ctrl = StreamController<DeviceThermalLevel>.broadcast();

  @override
  Future<DeviceThermalLevel> currentLevel() async => DeviceThermalLevel.nominal;

  @override
  Stream<DeviceThermalLevel> get thermalStream => _ctrl.stream;

  void emit(DeviceThermalLevel level) => _ctrl.add(level);

  Future<void> dispose() => _ctrl.close();
}

class _FakeDualCameraService() extends DualCameraService {
  final _ctrl = StreamController<FaceDetectionResult>.broadcast();

  @override
  Stream<FaceDetectionResult> get visionStream => _ctrl.stream;

  @override
  Future<({String activeCamera, bool dualActive, bool lidarActive})> start({
    required bool dualCamera,
    String preferredCamera = 'front',
  }) async => (activeCamera: 'front', dualActive: false, lidarActive: false);

  @override
  Future<void> stop() async {}

  Future<void> dispose() => _ctrl.close();
}

class _FakeArkitSpatialService() extends ArkitSpatialService {
  final _ctrl = StreamController<ArkitSpatialUpdate>.broadcast();

  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _ctrl.stream;

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<void> stop() async {}

  Future<void> dispose() => _ctrl.close();
}

class _FakeLiveAudioService(final List<String> timeline)
    extends LiveAudioService {
  final _levelCtrl = StreamController<double>.broadcast();

  @override
  Stream<double> get outputLevelStream => _levelCtrl.stream;

  @override
  Stream<Uint8List> get micStream => const Stream.empty();

  @override
  Future<bool> startCapture() async {
    timeline.add('startAudio');
    return true;
  }

  @override
  Future<void> stopCapture() async {}

  @override
  Future<void> clearPlayback() async {}

  Future<void> dispose() => _levelCtrl.close();
}

class _FakeGeminiLiveService(final List<String> timeline)
    extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _eventsCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final List<String> sentTexts = <String>[];
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Stream<bool> get connectionStream => _connCtrl.stream;

  @override
  Stream<GeminiLiveServerEvent> get events => _eventsCtrl.stream;

  @override
  Stream<String> get errorStream => _errCtrl.stream;

  @override
  Future<bool> connect({
    String apiKey = '',
    String ephemeralToken = '',
    String modelName = 'gemini-4-live',
    String? memoryPromptBlock,
    String? resumptionHandle,
    FaceStyle faceStyle = FaceStyle.catRive,
  }) async {
    timeline.add('connectLive');
    _connected = true;
    _connCtrl.add(true);
    return true;
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    _connCtrl.add(false);
  }

  @override
  void sendText(String text) {
    sentTexts.add(text);
  }

  @override
  Future<void> dispose() async {
    await _connCtrl.close();
    await _eventsCtrl.close();
    await _errCtrl.close();
  }
}

class _FakeWakeWordService(final List<String> timeline)
    extends WakeWordService {
  final _ctrl = StreamController<WakeWordHit>.broadcast();
  List<String> lastKeywords = const [];
  bool _listening = false;

  @override
  bool get isListening => _listening;

  @override
  Stream<WakeWordHit> get events => _ctrl.stream;

  void emitHit(WakeWordHit hit) => _ctrl.add(hit);

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<bool> startListening({
    required List<String> keywords,
    String locale = 'ja-JP',
  }) async {
    timeline.add('startWake');
    lastKeywords = List<String>.from(keywords);
    _listening = true;
    return true;
  }

  @override
  Future<void> stopListening({bool deactivateSession = true}) async {
    timeline.add('stopWake');
    _listening = false;
  }

  @override
  Future<void> dispose() async {
    await _ctrl.close();
  }
}
