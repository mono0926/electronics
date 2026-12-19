import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/arkit_spatial_service.dart';
import 'package:ai_bot_app/data/calendar_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/haptics_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/data/pigeon_stream_helper.dart';
import 'package:ai_bot_app/data/thermal_monitor_service.dart';
import 'package:ai_bot_app/data/wake_word_service.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _SingleSubLiveAudioHostApi() extends LiveAudioHostApi {
  final List<StreamController<Uint8List>> createdControllers = [];
  int cancelCount = 0;

  @override
  Future<bool> startCapture() async => true;

  @override
  Future<void> stopCapture() async {}

  @override
  Future<void> playPcm24k(Uint8List pcmBytes) async {}

  @override
  Future<void> clearPlayback() async {}

  @override
  Future<void> playSoundEffect(String effect, String persona) async {}

  @override
  Future<void> playCustomMelody(
    List<CustomToneNoteDto> notes,
    String persona,
  ) async {}

  @override
  Stream<Uint8List> audioInputEvents() {
    // Pigeon 31 の _pigeonChannelStream と同様に単一購読 Stream を毎回生成する
    late final StreamController<Uint8List> ctrl;
    ctrl = StreamController<Uint8List>(
      onCancel: () {
        cancelCount++;
      },
    );
    createdControllers.add(ctrl);
    return ctrl.stream;
  }

  @override
  Stream<double> audioOutputLevelEvents() {
    return StreamController<double>().stream;
  }

  Future<void> dispose() async {
    for (final ctrl in createdControllers) {
      if (!ctrl.isClosed) {
        await ctrl.close();
      }
    }
  }
}

class _FakeCalendarAuthHostApi({final bool authorized = false})
    extends CalendarHostApi {
  @override
  Future<bool> isEventsAuthorized() async => authorized;

  @override
  Future<CalendarEventsResponseDto> getEvents(
    int startMs,
    int endMs,
    int maxEvents,
  ) async => CalendarEventsResponseDto(
    authorized: authorized,
    events: const [],
  );

  @override
  Future<RemindersResponseDto> getReminders(
    bool includeCompleted,
    int maxItems,
  ) async => RemindersResponseDto(
    authorized: authorized,
    reminders: const [],
  );

  @override
  Future<ReminderMutationResponseDto> addReminder(
    String title,
    int? dueMs,
    String? listTitle,
  ) async => ReminderMutationResponseDto(
    authorized: authorized,
    succeeded: false,
  );

  @override
  Future<ReminderMutationResponseDto> completeReminder(
    String? id,
    String? title,
  ) async => ReminderMutationResponseDto(
    authorized: authorized,
    succeeded: false,
  );
}

class _NoopHapticsService() extends HapticsService {
  @override
  Future<bool> play(PetHapticPattern pattern) async => false;
}

class _NoopThermalMonitorService() extends ThermalMonitorService {
  final _ctrl = StreamController<DeviceThermalLevel>.broadcast();

  @override
  Stream<DeviceThermalLevel> get thermalStream => _ctrl.stream;

  @override
  Future<DeviceThermalLevel> currentLevel() async => DeviceThermalLevel.nominal;

  Future<void> dispose() => _ctrl.close();
}

class _NoopDualCameraService() extends DualCameraService {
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

class _NoopArkitSpatialService() extends ArkitSpatialService {
  final _ctrl = StreamController<ArkitSpatialUpdate>.broadcast();

  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _ctrl.stream;

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<void> stop() async {}

  Future<void> dispose() => _ctrl.close();
}

class _NoopWakeWordService() extends WakeWordService {
  final _ctrl = StreamController<WakeWordHit>.broadcast();
  final _stateCtrl = StreamController<bool>.broadcast();

  @override
  Stream<WakeWordHit> get events => _ctrl.stream;

  @override
  Stream<bool> get listeningStateStream => _stateCtrl.stream;

  @override
  Future<bool> startListening({
    required List<String> keywords,
    String locale = 'ja-JP',
  }) async => false;

  @override
  Future<void> stopListening({bool deactivateSession = true}) async {}

  @override
  Future<void> dispose() async {
    await _ctrl.close();
    await _stateCtrl.close();
  }
}

class _CapturingGeminiLiveService() extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _eventsCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final List<Uint8List> sentAudioChunks = [];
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
  void sendAudioPcm16k(Uint8List pcmBytes) {
    sentAudioChunks.add(pcmBytes);
  }

  @override
  Future<void> dispose() async {
    await _connCtrl.close();
    await _eventsCtrl.close();
    await _errCtrl.close();
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('createReusablePigeonBroadcastStream', () {
    test(
      'supports listen, cancel, and re-listen on single-sub sources',
      () async {
      final created = <StreamController<int>>[];
      var cancelCount = 0;

      final stream = createReusablePigeonBroadcastStream<int>(() {
        final ctrl = StreamController<int>(
          onCancel: () => cancelCount++,
        );
        created.add(ctrl);
        return ctrl.stream;
      });

      for (var round = 0; round < 3; round++) {
        final received = <int>[];
        final sub = stream.listen(received.add);
        expect(created, hasLength(round + 1));

        created[round].add(round * 10 + 1);
        created[round].add(round * 10 + 2);
        await Future<void>.delayed(Duration.zero);
        expect(received, [round * 10 + 1, round * 10 + 2]);

        await sub.cancel();
        expect(cancelCount, round + 1);
      }

      for (final ctrl in created) {
        await ctrl.close();
      }
    });

    test(
      'shares single source subscription among concurrent listeners',
      () async {
      final created = <StreamController<String>>[];
      var cancelCount = 0;

      final stream = createReusablePigeonBroadcastStream<String>(() {
        final ctrl = StreamController<String>(
          onCancel: () => cancelCount++,
        );
        created.add(ctrl);
        return ctrl.stream;
      });

      final a = <String>[];
      final b = <String>[];
      final subA = stream.listen(a.add);
      final subB = stream.listen(b.add);
      expect(created, hasLength(1));

      created.first.add('hello');
      await Future<void>.delayed(Duration.zero);
      expect(a, ['hello']);
      expect(b, ['hello']);

      await subA.cancel();
      expect(cancelCount, 0);

      created.first.add('world');
      await Future<void>.delayed(Duration.zero);
      expect(a, ['hello']);
      expect(b, ['hello', 'world']);

      await subB.cancel();
      expect(cancelCount, 1);

      for (final ctrl in created) {
        await ctrl.close();
      }
    });

    test(
      'absorbs source errors via onSourceError and stays re-subscribable',
      () async {
      final created = <StreamController<int>>[];
      final errors = <Object>[];

      final stream = createReusablePigeonBroadcastStream<int>(
        () {
          final ctrl = StreamController<int>();
          created.add(ctrl);
          return ctrl.stream;
        },
        onSourceError: (err, _) => errors.add(err),
      );

      final first = <int>[];
      final sub1 = stream.listen(first.add);
      created.first.addError(StateError('boom'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(1));
      await sub1.cancel();

      final second = <int>[];
      final sub2 = stream.listen(second.add);
      expect(created, hasLength(2));
      created[1].add(42);
      await Future<void>.delayed(Duration.zero);
      expect(second, [42]);
      await sub2.cancel();

      for (final ctrl in created) {
        await ctrl.close();
      }
    });
  });

  group('LiveAudioService.micStream reusability', () {
    test(
      're-subscribes across sessions and filters empty PCM chunks',
      () async {
      final api = _SingleSubLiveAudioHostApi();
      addTearDown(api.dispose);
      final svc = LiveAudioService(api: api);

      final first = <Uint8List>[];
      final sub1 = svc.micStream.listen(first.add);
      api.createdControllers[0].add(Uint8List(0));
      api.createdControllers[0].add(Uint8List.fromList([1, 2, 3]));
      await Future<void>.delayed(Duration.zero);
      expect(first, hasLength(1));
      expect(first.first, [1, 2, 3]);
      await sub1.cancel();
      expect(api.cancelCount, 1);

      final second = <Uint8List>[];
      final sub2 = svc.micStream.listen(second.add);
      expect(api.createdControllers, hasLength(2));
      api.createdControllers[1].add(Uint8List(0));
      api.createdControllers[1].add(Uint8List.fromList([4, 5]));
      await Future<void>.delayed(Duration.zero);
      expect(second, hasLength(1));
      expect(second.first, [4, 5]);
      await sub2.cancel();
      expect(api.cancelCount, 2);
    });
  });

  group('RobotController Live mic restart regression', () {
    test('sends mic PCM on both first and second Live sessions', () async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      const permCh = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      const sensorsCh = MethodChannel(
        'dev.fluttercommunity.plus/sensors/method',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(permCh, (
        call,
      ) async {
        if (call.method == 'checkPermissionStatus') {
          return 1;
        }
        if (call.method == 'requestPermissions' && call.arguments is List) {
          return <int, int>{
            for (final id in call.arguments as List<dynamic>) (id as int): 1,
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

      final audioApi = _SingleSubLiveAudioHostApi();
      final audioService = LiveAudioService(api: audioApi);
      final fakeLive = _CapturingGeminiLiveService();
      final fakeHaptics = _NoopHapticsService();
      final fakeThermal = _NoopThermalMonitorService();
      final fakeCam = _NoopDualCameraService();
      final fakeSpatial = _NoopArkitSpatialService();
      final fakeWake = _NoopWakeWordService();
      final memRepo = MemoryRepository(InMemoryKeyValueStore());

      final container = ProviderContainer(
        overrides: [
          hapticsServiceProvider.overrideWithValue(fakeHaptics),
          thermalMonitorServiceProvider.overrideWithValue(fakeThermal),
          dualCameraServiceProvider.overrideWithValue(fakeCam),
          arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
          liveAudioServiceProvider.overrideWithValue(audioService),
          geminiLiveServiceProvider.overrideWithValue(fakeLive),
          wakeWordServiceProvider.overrideWithValue(fakeWake),
          memoryRepositoryProvider.overrideWithValue(memRepo),
        ],
      );
      addTearDown(() async {
        await audioApi.dispose();
        await fakeThermal.dispose();
        await fakeCam.dispose();
        await fakeSpatial.dispose();
        await fakeLive.dispose();
        await fakeWake.dispose();
        container.dispose();
      });

      container.read(robotControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final ctrl = container.read(robotControllerProvider.notifier);

      await ctrl.updateSettings(
        container
            .read(robotControllerProvider)
            .settings
            .copyWith(apiKey: 'dummy'),
      );

      // 1st Live session
      expect(await ctrl.startLiveSession(), isTrue);
      expect(audioApi.createdControllers, hasLength(1));
      audioApi.createdControllers[0].add(Uint8List.fromList([10, 20]));
      await Future<void>.delayed(Duration.zero);
      expect(fakeLive.sentAudioChunks, hasLength(1));
      expect(fakeLive.sentAudioChunks.first, [10, 20]);

      await ctrl.stopLiveSession();
      expect(audioApi.cancelCount, 1);

      // 2nd Live session
      // (previously threw Bad state: Stream has already been listened to.)
      expect(await ctrl.startLiveSession(), isTrue);
      expect(audioApi.createdControllers, hasLength(2));
      audioApi.createdControllers[1].add(Uint8List.fromList([30, 40]));
      await Future<void>.delayed(Duration.zero);
      expect(fakeLive.sentAudioChunks, hasLength(2));
      expect(fakeLive.sentAudioChunks[1], [30, 40]);

      await ctrl.stopLiveSession();
      expect(audioApi.cancelCount, 2);
    });
  });

  group('CalendarService.isEventsAuthorized', () {
    setUp(TestWidgetsFlutterBinding.ensureInitialized);

    test('returns false on unregistered channel and denied fake API', () async {
      final missingSvc = CalendarService();
      expect(await missingSvc.isEventsAuthorized(), isFalse);

      final deniedSvc = CalendarService(
        api: _FakeCalendarAuthHostApi(),
      );
      expect(await deniedSvc.isEventsAuthorized(), isFalse);

      final grantedSvc = CalendarService(
        api: _FakeCalendarAuthHostApi(authorized: true),
      );
      expect(await grantedSvc.isEventsAuthorized(), isTrue);
    });
  });
}
