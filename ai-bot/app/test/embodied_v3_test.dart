import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/ambient_sound_service.dart';
import 'package:ai_bot_app/data/arkit_spatial_service.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/data/capability_gap_service.dart';
import 'package:ai_bot_app/data/device_env_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/data/reflection_brain_service.dart';
import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/custom_behavior.dart';
import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/path_planner.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('V3 domain: AmbientSenses, CustomBehavior, SmoothMotion & SemanticMap',
      () {
    test('parses Apple SoundAnalysis identifiers & BodyPose actions', () {
      expect(
        AmbientSoundCategory.parse('applause'),
        AmbientSoundCategory.applause,
      );
      expect(
        AmbientSoundCategory.parse('clapping'),
        AmbientSoundCategory.applause,
      );
      expect(
        AmbientSoundCategory.parse('chuckle_chortle'),
        AmbientSoundCategory.laughter,
      );
      expect(
        AmbientSoundCategory.parse('baby_crying'),
        AmbientSoundCategory.crying,
      );
      expect(
        AmbientSoundCategory.parse('sneeze'),
        AmbientSoundCategory.sneeze,
      );
      expect(
        AmbientSoundCategory.parse('ding_dong'),
        AmbientSoundCategory.doorbell,
      );
      expect(
        AmbientSoundCategory.parse('finger_snapping'),
        AmbientSoundCategory.snap,
      );
      expect(
        AmbientSoundCategory.parse('acoustic_guitar'),
        AmbientSoundCategory.music,
      );

      expect(BodyPoseAction.parse('arms_raised'), BodyPoseAction.armsRaised);
      expect(BodyPoseAction.parse('crouch'), BodyPoseAction.crouch);
      expect(BodyPoseAction.parse('left_hand_up'), BodyPoseAction.leftHandUp);
      expect(BodyPoseAction.parse('right_hand_up'), BodyPoseAction.rightHandUp);
    });

    test('enforces strict safety envelope on CustomBehaviorPlan', () {
      final rawSteps = List.generate(
        25,
        (_) => <String, dynamic>{
          'type': 'drive_arc',
          'left_pct': 999,
          'right_pct': -999,
          'duration_ms': 99999,
        },
      );
      final rawNotes = List.generate(
        20,
        (_) => <String, dynamic>{
          'start_hz': 99999,
          'end_hz': 10,
          'duration_ms': 5000,
          'gain': 5.0,
        },
      );
      final plan = CustomBehaviorPlan.fromMap({
        'name': '8の字ダッシュ',
        'mood': 'happy',
        'haptic': 'dance',
        'sound_notes': rawNotes,
        'steps': rawSteps,
        'save_as_skill': true,
      });

      expect(plan.steps.length, lessThanOrEqualTo(CustomBehaviorPlan.maxSteps));
      expect(
        plan.estimatedTotalDurationMs,
        lessThanOrEqualTo(CustomBehaviorPlan.maxTotalDurationMs),
      );
      expect(plan.soundNotes.length, CustomBehaviorPlan.maxToneNotes);
      final firstStep = plan.steps.first as CustomDriveArcStep;
      expect(firstStep.leftPct, 100);
      expect(firstStep.rightPct, -100);
      expect(firstStep.durationMs, 2400);
      expect(plan.soundNotes.first.startHz, 2400.0);
      expect(plan.soundNotes.first.endHz, 120.0);
      expect(plan.soundNotes.first.durationMs, 1000);
      expect(plan.soundNotes.first.gain, 1.0);
      expect(plan.saveAsSkill, isTrue);
    });

    test(
      'SmoothVelocityRamper glides gradually & cuts to zero on emergencyStop',
      () {
        final ramper = SmoothVelocityRamper();
        final s1 = ramper.step(const MotorCommand(60, 60), dtSec: 0.05);
        expect(s1.leftPct, greaterThan(0));
        expect(s1.leftPct, lessThan(60));
        final s2 = ramper.step(const MotorCommand(60, 60), dtSec: 0.05);
        expect(s2.leftPct, greaterThan(s1.leftPct));

        final stopped = ramper.emergencyStop();
        expect(stopped, MotorCommand.stop);
        expect(ramper.current, MotorCommand.stop);
      },
    );

    test(
      'PathPlanner.computePurePursuitCommand curves smoothly toward lookahead',
      () {
        const pose = SpatialPose(
          frontYawRad: math.pi,
          trackingState: SpatialTrackingState.normal,
        );
        const path = [
          SpatialPoint(0.2, -0.4),
          SpatialPoint(0.5, -0.9),
          SpatialPoint(0.8, -1.3),
        ];
        final res = PathPlanner.computePurePursuitCommand(
          pose: pose,
          path: path,
          maxSpeedPct: 65,
          leadingSensorHealthy: true,
        );
        expect(res.arrived, isFalse);
        expect(res.command.leftPct, lessThan(0));
        expect(res.command.rightPct, lessThan(0));
        // 右カーブ方向 (+X, -Z) なので左輪と右輪に曲率差がつく
        expect(res.command.leftPct, isNot(equals(res.command.rightPct)));

        // 障害物近接時は fail-closed 停止
        final blocked = PathPlanner.computePurePursuitCommand(
          pose: pose,
          path: path,
          maxSpeedPct: 65,
          rearDistanceMm: 150,
          leadingSensorHealthy: true,
        );
        expect(blocked.command, MotorCommand.stop);
      },
    );

    test('OccupancyGrid extracts semantic furniture landmarks', () {
      final demo = OccupancyGrid.demoLivingRoom();
      final landmarks = demo.extractLandmarks();
      final types = {for (final l in landmarks) l.type};
      expect(types, contains(SemanticCellType.table));
      expect(types, contains(SemanticCellType.seat));
    });

    test(
      'BotMemorySnapshot roundtrips skills, diaryEntries, capabilityGaps',
      () {
        final plan = CustomBehaviorPlan.fromMap({
          'name': 'お化けのマネ',
          'description': 'ゆらゆら怖がらせる',
          'steps': [
            {'type': 'turn', 'degrees': 25},
            {'type': 'turn', 'degrees': -25},
          ],
          'save_as_skill': true,
        });
        final snap = BotMemorySnapshot.empty
            .saveSkill(plan)
            .addDiaryEntry(
              DiaryEntry(
                id: 'd1',
                dateKey: '2026-12-19',
                title: 'たのしい1日',
                summary: 'みんなでじゃんけんしたよ！',
                createdAt: DateTime(2026, 12, 19, 20),
              ),
            )
            .recordCapabilityGap(
              title: 'お絵かき判定',
              userRequest: '絵を採点して',
              improvisedAction: 'ほめてお祝いダンス',
              proposedImplementation: '専用ツール追加',
            );
        final restored = BotMemorySnapshot.fromJsonString(snap.toJsonString());
        expect(restored.skills.length, 1);
        expect(restored.findSkillByName('お化け')?.name, 'お化けのマネ');
        expect(restored.diaryEntries.length, 1);
        expect(restored.diaryEntries.first.title, 'たのしい1日');
        expect(restored.capabilityGaps.length, 1);
        expect(restored.capabilityGaps.first.isFiled, isFalse);

        final block = restored.buildPromptMemoryBlock();
        expect(block, contains('お化けのマネ'));
        expect(block, contains('たのしい1日'));
      },
    );
  });

  group('V3 Layer 3 ReflectionBrain & GitHub CapabilityGapService', () {
    test(
      'ReflectionBrain builds Gemini 4 Hydrogen payload without deprecated '
      'params and supports offline fallback',
      () async {
        final body = ReflectionBrainService.buildRequestBody(
          systemPrompt: 'sys',
          userPrompt: 'usr',
        );
        expect(body.keys.first, 'system_instruction');
        final gen = body['generationConfig'] as Map<String, dynamic>;
        expect(gen.containsKey('temperature'), isFalse);
        expect(gen.containsKey('top_p'), isFalse);
        expect(gen.containsKey('top_k'), isFalse);
        expect(gen['responseMimeType'], 'application/json');
        expect(
          (gen['thinkingConfig'] as Map<String, dynamic>)['thinkingLevel'],
          'LOW',
        );

        // API キー未設定時はローカルフォールバックで確実に日記生成
        final offlineSvc = ReflectionBrainService();
        final offlineRes = await offlineSvc.reflectAndCreateDiary(
          apiKey: '',
          assistantName: 'みみちゃん',
          memory: BotMemorySnapshot.empty.recordInteraction(
            xpDelta: 20,
            petDelta: 3,
            playDelta: 2,
          ),
        );
        expect(offlineRes.usedCloudModel, isFalse);
        expect(offlineRes.diary.summary, isNotEmpty);

        // モック HTTP で Gemini 4 Hydrogen クラウド応答を検証
        Uri? capturedUri;
        final cloudSvc = ReflectionBrainService(
          postJson: (uri, headers, payload) async {
            capturedUri = uri;
            expect(headers['x-goog-api-key'], 'dummy-key');
            return jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'diary_title': 'みんなで大爆笑の日',
                          'diary_summary': 'たくさんなでなでしてもらえて嬉しかったにゃん！',
                          'highlight_mood': 'happy',
                          'extracted_facts': [
                            {
                              'category': 'preference',
                              'content': 'だるまさんがころんだが好き',
                            },
                          ],
                          'family_notes': ['パパと遊んだ'],
                        }),
                      },
                    ],
                  },
                },
              ],
            });
          },
        );
        final cloudRes = await cloudSvc.reflectAndCreateDiary(
          apiKey: 'dummy-key',
          assistantName: 'みみちゃん',
          memory: BotMemorySnapshot.empty,
        );
        expect(
          capturedUri.toString(),
          contains('models/gemini-4-hydrogen:generateContent'),
        );
        expect(cloudRes.usedCloudModel, isTrue);
        expect(cloudRes.diary.title, 'みんなで大爆笑の日');
        expect(cloudRes.extractedFacts.length, 1);
      },
    );

    test(
      'CapabilityGapService sanitizes private names & secrets and files issue',
      () async {
        final sanitized = CapabilityGapService.sanitizeForPublicIssue(
          'ケンタくんが token ghp_secret1234567890 でテストした',
          privateNames: const ['ケンタ'],
        );
        expect(sanitized, isNot(contains('ケンタ')));
        expect(sanitized, isNot(contains('ghp_secret')));
        expect(sanitized, contains('[家族]'));
        expect(sanitized, contains('[REDACTED_TOKEN]'));

        String? postedBody;
        final svc = CapabilityGapService(
          postJson: (uri, headers, body) async {
            postedBody = body;
            expect(uri.path, '/repos/mono0926/electronics/issues');
            expect(headers['Authorization'], 'Bearer tok_test');
            return (
              statusCode: 201,
              body: jsonEncode({
                'number': 99,
                'html_url': 'https://github.com/mono0926/electronics/issues/99',
              }),
            );
          },
        );
        final res = await svc.fileCapabilityGap(
          token: 'tok_test',
          repo: 'mono0926/electronics',
          gap: CapabilityGapRecord(
            id: 'g1',
            title: '8の字ダッシュ専用化',
            userRequest: '太郎の前で8の字で走って',
            improvisedAction: 'compose_custom_behavior で曲線実行',
            proposedImplementation: '組み込みプリセット追加',
            createdAt: DateTime(2026, 12, 19),
          ),
          characterName: 'みみちゃん',
          privateNames: const ['太郎'],
        );
        expect(res.filed, isTrue);
        expect(res.issueNumber, 99);
        expect(postedBody, isNot(contains('太郎')));
        expect(postedBody, contains('[家族]'));
      },
    );
  });

  group('RobotController V3 integration tests', () {
    late _FakeV3Ble ble;
    late _FakeV3Camera camera;
    late _FakeV3Spatial spatial;
    late _FakeV3Audio audio;
    late _FakeV3Live live;
    late _FakeAmbientSound ambientSound;
    late _FakeDeviceEnv deviceEnv;
    late StreamController<AccelerometerEvent> accelCtrl;
    late ProviderContainer container;

    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/sensors/method'),
          (call) async => null,
        )
        ..setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          (call) async => <int, int>{7: 1},
        );

      ble = _FakeV3Ble();
      camera = _FakeV3Camera();
      spatial = _FakeV3Spatial();
      audio = _FakeV3Audio();
      live = _FakeV3Live();
      ambientSound = _FakeAmbientSound();
      deviceEnv = _FakeDeviceEnv();
      accelCtrl = StreamController<AccelerometerEvent>.broadcast();

      container = ProviderContainer(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          dualCameraServiceProvider.overrideWithValue(camera),
          arkitSpatialServiceProvider.overrideWithValue(spatial),
          liveAudioServiceProvider.overrideWithValue(audio),
          geminiLiveServiceProvider.overrideWithValue(live),
          ambientSoundServiceProvider.overrideWithValue(ambientSound),
          deviceEnvServiceProvider.overrideWithValue(deviceEnv),
          capabilityGapServiceProvider.overrideWithValue(
            CapabilityGapService(
              postJson: (uri, headers, body) async => (
                statusCode: 201,
                body: jsonEncode({
                  'number': 42,
                  'html_url':
                      'https://github.com/mono0926/electronics/issues/42',
                }),
              ),
            ),
          ),
          accelerometerStreamProvider.overrideWithValue(accelCtrl.stream),
          memoryRepositoryProvider.overrideWithValue(MemoryRepository()),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await ble.dispose();
      await camera.dispose();
      await spatial.dispose();
      await audio.dispose();
      await live.dispose();
      await ambientSound.dispose();
      await deviceEnv.dispose();
      await accelCtrl.close();
    });

    test(
      'handles ambient sound reflex, charging/night mode, dynamic '
      'compose_custom_behavior + learned skills, face enroll, diary & '
      'GitHub gap filing',
      () async {
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // 1. 環境音（くしゃみ）反射
        ambientSound.emit(
          AmbientSoundEvent(
            category: AmbientSoundCategory.sneeze,
            rawIdentifier: 'sneeze',
            confidence: 0.85,
            detectedAt: DateTime.now(),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          container.read(robotControllerProvider).latestAmbientSound?.category,
          AmbientSoundCategory.sneeze,
        );
        expect(
          container.read(robotControllerProvider).activeThought?.emoji,
          '🤧',
        );

        // 2. 充電開始リアクション & 暗所ナイトモード自動遷移
        deviceEnv.emit(
          const DeviceEnvironmentState(
            batteryLevel: 0.65,
            batteryState: DeviceBatteryState.charging,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          container.read(robotControllerProvider).deviceEnv.isCharging,
          isTrue,
        );
        expect(
          container.read(robotControllerProvider).activeThought?.emoji,
          '⚡',
        );

        for (var i = 0; i < 6; i++) {
          camera.emitFace(
            const FaceDetectionResult(
              detected: false,
              centerX: 0.5,
              centerY: 0.5,
              width: 0,
              height: 0,
              dualCameraActive: false,
              activeCamera: 'front',
              ambientBrightness: 0.05,
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(robotControllerProvider).isNightMode, isTrue);

        // 3. 動的アクション合成 + カスタム音階 + 特技記憶 + 再現
        final plan = CustomBehaviorPlan.fromMap({
          'name': 'くるりんお辞儀',
          'description': '可愛くお辞儀する特技',
          'thought_emoji': '🎩',
          'thought_text': 'ペコリ！',
          'mood': 'happy',
          'sound_notes': [
            {'start_hz': 440, 'end_hz': 660, 'duration_ms': 100},
          ],
          'steps': [
            {'type': 'wait', 'duration_ms': 30},
            {'type': 'mood', 'mood': 'curious'},
          ],
          'save_as_skill': true,
        });
        expect(await ctrl.performCustomBehavior(plan), isTrue);
        expect(audio.customMelodyCalls, 1);
        expect(
          container.read(robotControllerProvider).learnedSkills.length,
          1,
        );
        expect(await ctrl.performLearnedSkill('くるりん'), isTrue);
        expect(audio.customMelodyCalls, 2);

        // 4. 家族顔登録 + 認識
        final enroll = await ctrl.enrollCurrentFace('パパ');
        expect(enroll.enrolled, isTrue);
        expect(
          container.read(robotControllerProvider).enrolledFaceNames,
          contains('パパ'),
        );

        // 5. 思い出日記生成（オフラインフォールバック）
        final diary = await ctrl.runBackgroundReflection();
        expect(diary, isNotNull);
        expect(
          container.read(robotControllerProvider).diaryEntries.length,
          1,
        );

        // 6. GitHub 認証設定後の自動起票
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            githubToken: 'ghp_dummy_token',
            githubRepo: 'mono0926/electronics',
            autoFileCapabilityGap: true,
          ),
        );
        final gapRes = await ctrl.recordAndMaybeFileCapabilityGap(
          title: 'ボール転がしゲーム',
          userRequest: 'ボールを転がして遊んで',
          improvisedAction: '前進プッシュで代替実演',
          proposedImplementation: '物体追従モード追加',
        );
        expect(gapRes.recorded, isTrue);
        expect(gapRes.filed, isTrue);
        expect(gapRes.issueUrl, contains('/issues/42'));
        expect(
          container.read(robotControllerProvider).capabilityGaps.first.isFiled,
          isTrue,
        );
      },
    );
  });
}

class _FakeV3Ble() extends BleRobotService {
  final _statusCtrl = StreamController<BleConnectionStatus>.broadcast();
  final _telemCtrl = StreamController<BotTelemetry>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  @override
  Stream<BleConnectionStatus> get statusStream => _statusCtrl.stream;
  @override
  Stream<BotTelemetry> get telemetryStream => _telemCtrl.stream;
  @override
  Stream<String> get errorStream => _errCtrl.stream;
  @override
  Future<void> sendMotor({
    required int leftPct,
    required int rightPct,
    bool emergencyStop = false,
    bool bypassTofGuard = false,
  }) async {}
  @override
  Future<void> dispose() async {
    await _statusCtrl.close();
    await _telemCtrl.close();
    await _errCtrl.close();
  }
}

class _FakeV3Camera() extends DualCameraService {
  final _visionCtrl = StreamController<FaceDetectionResult>.broadcast();
  final List<String> _names = [];
  void emitFace(FaceDetectionResult face) => _visionCtrl.add(face);
  @override
  Stream<FaceDetectionResult> get visionStream => _visionCtrl.stream;
  @override
  Future<({bool dualActive, String activeCamera, bool lidarActive})> start({
    bool dualCamera = true,
    String preferredCamera = 'front',
  }) async => (dualActive: false, activeCamera: 'front', lidarActive: false);
  @override
  Future<void> stop() async {}
  @override
  Future<({bool enrolled, int sampleCount, List<String> names, String? error})>
  enrollFace(String name) async {
    if (!_names.contains(name)) {
      _names.add(name);
    }
    return (
      enrolled: true,
      sampleCount: 1,
      names: List<String>.from(_names),
      error: null,
    );
  }

  @override
  Future<List<String>> listEnrolledFaces() async => List<String>.from(_names);
  @override
  Future<List<String>> deleteEnrolledFace(String name) async {
    _names.remove(name);
    return List<String>.from(_names);
  }

  Future<void> dispose() => _visionCtrl.close();
}

class _FakeV3Spatial() extends ArkitSpatialService {
  final _ctrl = StreamController<ArkitSpatialUpdate>.broadcast();
  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _ctrl.stream;
  @override
  Future<bool> isSupported() async => false;
  @override
  Future<bool> hasSavedWorldMap() async => false;
  @override
  Future<void> stop() async {}
  Future<void> dispose() => _ctrl.close();
}

class _FakeV3Audio() extends LiveAudioService {
  final _levelCtrl = StreamController<double>.broadcast();
  int customMelodyCalls = 0;
  @override
  Stream<double> get outputLevelStream => _levelCtrl.stream;
  @override
  Stream<Uint8List> get micStream => const Stream.empty();
  @override
  Future<void> playSoundEffect({
    required String effect,
    required String persona,
  }) async {}
  @override
  Future<void> playCustomMelody({
    required List<CustomToneNote> notes,
    required String persona,
  }) async {
    customMelodyCalls++;
  }

  @override
  Future<void> stopCapture() async {}
  Future<void> dispose() => _levelCtrl.close();
}

class _FakeV3Live() extends GeminiLiveService {
  final _eventsCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _connCtrl = StreamController<bool>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  @override
  Stream<GeminiLiveServerEvent> get events => _eventsCtrl.stream;
  @override
  Stream<bool> get connectionStream => _connCtrl.stream;
  @override
  Stream<String> get errorStream => _errCtrl.stream;
  @override
  Future<void> dispose() async {
    await _eventsCtrl.close();
    await _connCtrl.close();
    await _errCtrl.close();
  }
}

class _FakeAmbientSound() extends AmbientSoundService {
  final _ctrl = StreamController<AmbientSoundEvent>.broadcast();
  void emit(AmbientSoundEvent e) => _ctrl.add(e);
  @override
  Stream<AmbientSoundEvent> get soundStream => _ctrl.stream;
  @override
  Future<void> setEnabled({required bool enabled}) async {}
  Future<void> dispose() => _ctrl.close();
}

class _FakeDeviceEnv() extends DeviceEnvService {
  final _ctrl = StreamController<DeviceEnvironmentState>.broadcast();
  void emit(DeviceEnvironmentState e) => _ctrl.add(e);
  @override
  Stream<DeviceEnvironmentState> get envStream => _ctrl.stream;
  @override
  Future<DeviceEnvironmentState> currentEnvironment() async =>
      DeviceEnvironmentState.unknown;
  Future<void> dispose() => _ctrl.close();
}
