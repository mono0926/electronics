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
import 'package:ai_bot_app/data/settings_repository.dart';
import 'package:ai_bot_app/domain/ambient_senses.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/custom_behavior.dart';
import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/path_planner.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:ai_bot_app/ui/screens/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

class _FakeV3WakeWordHostApi() extends WakeWordHostApi {
  final List<bool> ambientEnabledCalls = [];

  @override
  Future<void> setAmbientSoundEnabled(bool enabled) async {
    ambientEnabledCalls.add(enabled);
  }

  @override
  Stream<AmbientSoundEventDto> ambientSoundEvents() => Stream.value(
    AmbientSoundEventDto(
      identifier: 'finger_snapping',
      category: '',
      confidence: 0.88,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeV3ThermalHostApi() extends ThermalHostApi {
  @override
  Future<DeviceEnvironmentDto> getDeviceEnvironment() async =>
      DeviceEnvironmentDto(
        batteryLevel: 0.72,
        batteryState: 'charging',
        screenBrightness: 0.4,
      );

  @override
  Stream<DeviceEnvironmentDto> deviceEnvEvents() => Stream.value(
    DeviceEnvironmentDto(
      batteryLevel: 0.15,
      batteryState: 'unplugged',
      screenBrightness: 0.2,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeV3SpatialHostApi() extends ArkitSpatialHostApi {
  final List<String> calls = [];

  @override
  Future<SaveWorldMapResponseDto> saveWorldMap() async {
    calls.add('saveWorldMap');
    return SaveWorldMapResponseDto(saved: true);
  }

  @override
  Future<bool> hasSavedWorldMap() async {
    calls.add('hasSavedWorldMap');
    return true;
  }

  @override
  Future<void> clearSavedWorldMap() async {
    calls.add('clearSavedWorldMap');
  }

  @override
  Stream<SpatialEventDto> spatialEvents() => Stream.fromIterable([
    SpatialEventDto(
      trackingState: 'normal',
      lidarMeshActive: true,
      x: 0,
      y: 0,
      z: 0,
      frontYawRad: 0,
      rearYawRad: 0,
      floorY: -0.11,
      meshAnchorCount: 0,
      personDetected: false,
      faceDetected: false,
      targetCx: 0.5,
      targetCy: 0.5,
      targetWidth: 0.99,
      targetHeight: 0.88,
      faceWidth: 0.18,
      faceHeight: 0.22,
      personWidth: 0.42,
      personHeight: 0.78,
      meshClassificationActive: false,
      worldMappingStatus: 'mapped',
      relocalizedFromSavedMap: true,
      hasSavedWorldMap: true,
      recognizedPersonName: 'タロウ',
      gridWidth: 2,
      gridHeight: 2,
      cellSizeM: 0.1,
      originX: -0.1,
      originZ: -0.1,
      gridBytes: Uint8List.fromList([1, 2, 1, 2]),
      semanticGridBytes: Uint8List.fromList([1, 3, 1, 4]),
    ),
    SpatialEventDto(
      trackingState: 'normal',
      lidarMeshActive: false,
      x: 0,
      y: 0,
      z: 0,
      frontYawRad: 0,
      rearYawRad: 0,
      floorY: -0.11,
      meshAnchorCount: 0,
      personDetected: false,
      faceDetected: false,
      targetCx: 0.5,
      targetCy: 0.5,
      targetWidth: 0,
      targetHeight: 0,
      meshClassificationActive: false,
      worldMappingStatus: 'extending',
      relocalizedFromSavedMap: false,
      hasSavedWorldMap: false,
      recognizedPersonName: '',
    ),
  ]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeV3CameraHostApi() extends DualCameraHostApi {
  final List<String> calls = [];

  @override
  Future<FaceEnrollResponseDto> enrollFace(String name) async {
    calls.add('enrollFace');
    return FaceEnrollResponseDto(
      enrolled: true,
      sampleCount: 2,
      names: const ['タロウ'],
    );
  }

  @override
  Future<List<String>> listEnrolledFaces() async {
    calls.add('listEnrolledFaces');
    return const ['タロウ'];
  }

  @override
  Future<List<String>> deleteEnrolledFace(String name) async {
    calls.add('deleteEnrolledFace');
    return const <String>[];
  }

  @override
  Future<void> clearEnrolledFaces() async {
    calls.add('clearEnrolledFaces');
  }

  @override
  Stream<VisionEventDto> visionEvents() => Stream.value(
    VisionEventDto(
      detected: true,
      cx: 0.4,
      cy: 0.5,
      width: 0.25,
      height: 0.3,
      personDetected: false,
      personCx: 0.5,
      personCy: 0.5,
      personWidth: 0,
      personHeight: 0,
      dualActive: false,
      lidarActive: false,
      rearDepthMinMm: 0xFFFF,
      rearDepthLeftMm: 0xFFFF,
      rearDepthCenterMm: 0xFFFF,
      rearDepthRightMm: 0xFFFF,
      frontTrueDepthActive: false,
      frontDepthMm: 0xFFFF,
      smileScore: 0,
      isLookingAtRobot: false,
      handGesture: 'none',
      handCx: 0.5,
      handCy: 0.5,
      handConfidence: 0,
      bodyPose: 'arms_raised',
      ambientBrightness: 0.12,
      recognizedPersonName: 'タロウ',
      recognizedPersonConfidence: 0.91,
      activeCamera: 'front',
      sourceIsFront: true,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeV3LiveAudioHostApi() extends LiveAudioHostApi {
  List<CustomToneNoteDto>? capturedNotes;
  String? capturedPersona;

  @override
  Future<void> playCustomMelody(
    List<CustomToneNoteDto> notes,
    String persona,
  ) async {
    capturedNotes = notes;
    capturedPersona = persona;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

    test('caps 0ms mood steps independently at maxSteps (16)', () {
      final moodSteps = List.generate(
        25,
        (i) => <String, dynamic>{
          'type': 'mood',
          'mood': i.isEven ? 'happy' : 'curious',
        },
      );
      final plan = CustomBehaviorPlan.fromMap({
        'name': '表情ラッシュ',
        'steps': moodSteps,
      });
      expect(plan.estimatedTotalDurationMs, 0);
      expect(plan.steps.length, CustomBehaviorPlan.maxSteps);
    });

    test(
      'enforces turn duration envelope, skips NaN degrees, parses String '
      'numbers, and preserves 0Hz rest notes',
      () {
        final turnPlan = CustomBehaviorPlan.fromMap({
          'name': '連続ターンテスト',
          'steps': List.generate(
            5,
            (_) => <String, dynamic>{'type': 'turn', 'degrees': 360},
          ),
        });
        expect(turnPlan.steps.length, lessThan(5));
        expect(
          turnPlan.estimatedTotalDurationMs,
          lessThanOrEqualTo(CustomBehaviorPlan.maxTotalDurationMs),
        );
        // 360° => min(6500, 360*22=7920) = 6500ms
        // 2回目で 13000ms > 12000ms となり打切り
        expect(turnPlan.steps.length, 1);

        final parsedPlan = CustomBehaviorPlan.fromMap({
          'name': '文字列＆休符テスト',
          'sound_notes': [
            {'start_hz': 0, 'end_hz': 0, 'duration_ms': '150', 'gain': '0.5'},
            {'start_hz': '440', 'end_hz': '880', 'duration_ms': '200'},
          ],
          'steps': [
            {'type': 'turn', 'degrees': double.nan},
            {'type': 'turn', 'degrees': '90'},
            {
              'type': 'drive_arc',
              'left_pct': '50',
              'right_pct': '-30',
              'duration_ms': '400',
            },
          ],
        });
        expect(parsedPlan.steps.length, 2);
        expect((parsedPlan.steps[0] as CustomTurnStep).degrees, 90.0);
        final arc = parsedPlan.steps[1] as CustomDriveArcStep;
        expect(arc.leftPct, 50);
        expect(arc.rightPct, -30);
        expect(arc.durationMs, 400);

        expect(parsedPlan.soundNotes[0].startHz, 0.0);
        expect(parsedPlan.soundNotes[0].endHz, 0.0);
        expect(parsedPlan.soundNotes[0].durationMs, 150);
        expect(parsedPlan.soundNotes[0].gain, 0.5);
        expect(parsedPlan.soundNotes[1].startHz, 440.0);
        expect(parsedPlan.soundNotes[1].endHz, 880.0);
      },
    );

    test(
      'SmoothVelocityRamper accelerates, decelerates, reverses, ignores bad '
      'dtSec, and cuts to zero on emergencyStop',
      () {
        final ramper = SmoothVelocityRamper();
        final s1 = ramper.step(const MotorCommand(60, 60), dtSec: 0.05);
        expect(s1.leftPct, greaterThan(0));
        expect(s1.leftPct, lessThan(60));
        final s2 = ramper.step(const MotorCommand(60, 60), dtSec: 0.05);
        expect(s2.leftPct, greaterThan(s1.leftPct));

        // 減速（decelRate=360 > accelRate=240 なので 0.05s で -18pct）
        final decel = ramper.step(MotorCommand.stop, dtSec: 0.05);
        expect(decel.leftPct, lessThan(s2.leftPct));
        expect(decel.leftPct, greaterThanOrEqualTo(0));
        expect(
          s2.leftPct - decel.leftPct,
          greaterThan(s2.leftPct - s1.leftPct),
        );

        // 逆転（符号反転も decelRate で速やかに減速）
        final rev1 = ramper.step(const MotorCommand(-60, -60), dtSec: 0.05);
        expect(rev1.leftPct, lessThan(decel.leftPct));

        // 不正 dtSec (0 / 負 / NaN / Infinity) では現在値をそのまま返し NaN を出さない
        expect(ramper.step(const MotorCommand(80, 80), dtSec: 0), rev1);
        expect(ramper.step(const MotorCommand(80, 80), dtSec: -0.2), rev1);
        expect(
          ramper.step(const MotorCommand(80, 80), dtSec: double.nan),
          rev1,
        );
        expect(
          ramper.step(const MotorCommand(80, 80), dtSec: double.infinity),
          rev1,
        );
        expect(ramper.current, rev1);

        final stopped = ramper.emergencyStop();
        expect(stopped, MotorCommand.stop);
        expect(ramper.current, MotorCommand.stop);
      },
    );

    test(
      'PathPlanner.computePurePursuitCommand enforces exact turn sign, empty '
      'path, arrival, in-place spin, and fail-closed guards',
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
        // 剛体 2WD: ω_cw = (v_L - v_R)/B。rearYaw=0 (-Z向き) から (+X, -Z) への右旋回は
        // α > 0 -> cappedTurn > 0
        // left = -v + cappedTurn, right = -v - cappedTurn。
        // ゆえに leftPct > rightPct（後退の大きさでは右輪の方が速く回る）が厳密に成立する。
        expect(res.headingErrorDeg, greaterThan(0));
        expect(res.command.leftPct, greaterThan(res.command.rightPct));
        expect(
          res.command.rightPct.abs(),
          greaterThan(res.command.leftPct.abs()),
        );

        // 空経路
        final emptyRes = PathPlanner.computePurePursuitCommand(
          pose: pose,
          path: const [],
          maxSpeedPct: 65,
          leadingSensorHealthy: true,
        );
        expect(emptyRes.arrived, isTrue);
        expect(emptyRes.command, MotorCommand.stop);

        // 到達半径内
        final arrivedRes = PathPlanner.computePurePursuitCommand(
          pose: const SpatialPose(
            x: 0.78,
            z: -1.25,
            frontYawRad: math.pi,
            trackingState: SpatialTrackingState.normal,
          ),
          path: path,
          maxSpeedPct: 65,
          leadingSensorHealthy: true,
        );
        expect(arrivedRes.arrived, isTrue);
        expect(arrivedRes.command, MotorCommand.stop);

        // 大方位誤差 (> 55°) はその場旋回 (leftPct == -rightPct)
        final spinRes = PathPlanner.computePurePursuitCommand(
          pose: pose,
          path: const [SpatialPoint(1, 0.2)],
          maxSpeedPct: 65,
          leadingSensorHealthy: true,
        );
        expect(spinRes.arrived, isFalse);
        expect(spinRes.headingErrorDeg.abs(), greaterThan(55));
        expect(spinRes.command.leftPct, equals(-spinRes.command.rightPct));
        expect(spinRes.command.leftPct, isNot(0));

        // 進行側センサー異常は fail-closed 停止
        final unhealthy = PathPlanner.computePurePursuitCommand(
          pose: pose,
          path: path,
          maxSpeedPct: 65,
          leadingSensorHealthy: false,
        );
        expect(unhealthy.arrived, isFalse);
        expect(unhealthy.command, MotorCommand.stop);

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

    test(
      'PathPlanner.advancePathIndex advances monotonically past an L-corner',
      () {
        const lPath = [
          SpatialPoint(0, 0),
          SpatialPoint(0, -1),
          SpatialPoint(1, -1),
        ];
        final i0 = PathPlanner.advancePathIndex(
          pose: const SpatialPose(x: 0.3, z: 0.3),
          path: lPath,
          currentIdx: 0,
        );
        expect(i0, 0);

        // proj=0.65 (>0.25) かつ corner まで 0.35m (> reachRadiusM=0.24) -> idx=1
        final i1 = PathPlanner.advancePathIndex(
          pose: const SpatialPose(x: 0, z: -0.65),
          path: lPath,
          currentIdx: i0,
        );
        expect(i1, 1);

        // corner 到達半径内 (0.05m <= 0.24m) -> idx=2
        final i2 = PathPlanner.advancePathIndex(
          pose: const SpatialPose(x: 0.05, z: -1),
          path: lPath,
          currentIdx: i1,
        );
        expect(i2, 2);

        // 一度進んだ後で手前の座標を渡しても逆行しない
        final noBacktrack = PathPlanner.advancePathIndex(
          pose: const SpatialPose(x: 0, z: -0.1),
          path: lPath,
          currentIdx: i1,
        );
        expect(noBacktrack, greaterThanOrEqualTo(i1));
      },
    );

    test(
      'PathPlanner.advancePathIndex prevents U-turn corner skipping and '
      'respects cross-track corridor',
      () {
        const uTurnPath = [
          SpatialPoint(0, -0.7),
          SpatialPoint(0.6, -0.7),
          SpatialPoint(0.6, -0.3),
        ];
        // 頂点 0 (0.0, -0.7) 到達半径内 (0.22 <= 0.24) だが、
        // 次線分 [(0.6,-0.7),(0.6,-0.3)] からは crossTrackDist=0.60 > 0.24 のため 1 止まり
        final uIdx = PathPlanner.advancePathIndex(
          pose: const SpatialPose(x: 0, z: -0.48),
          path: uTurnPath,
          currentIdx: 0,
        );
        expect(uIdx, 1);

        // 障害物迂回線分 [(-0.3,-0.5),(0.25,-0.5)] に対し proj>=0.5 でも
        // crossTrackDist=0.50 > 0.24 なら 0 に留まる
        const detourPath = [
          SpatialPoint(-0.3, -0.5),
          SpatialPoint(0.25, -0.5),
        ];
        final detourIdx = PathPlanner.advancePathIndex(
          pose: SpatialPose.origin,
          path: detourPath,
          currentIdx: 0,
        );
        expect(detourIdx, 0);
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
      'BotMemorySnapshot roundtrips V3 data, tolerates malformed records, '
      'clears only facts/turns, and caps prompt block length',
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
            .addFact(category: 'preference', content: 'りんごが好き')
            .appendTurn(role: 'user', text: 'こんにちは！')
            .savePlace(name: 'キッチン', x: 1, z: -1.5, note: '明るい場所')
            .recordInteraction(xpDelta: 50, petDelta: 2)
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

        // 各コレクションに1件ずつ破損レコードを混入しても正常レコードを保持する
        final map = jsonDecode(snap.toJsonString()) as Map<String, dynamic>;
        (map['facts'] as List<dynamic>).insert(0, {'content': 12345});
        (map['places'] as List<dynamic>).insert(0, {'name': 'bad', 'x': 'nan'});
        (map['skills'] as List<dynamic>).insert(0, {'name': 999});
        (map['diaryEntries'] as List<dynamic>).insert(
          0,
          {'summary': <Object?>[]},
        );
        (map['capabilityGaps'] as List<dynamic>).insert(0, {'title': false});
        final tolerant = BotMemorySnapshot.fromJsonString(jsonEncode(map));
        expect(tolerant.facts.length, 1);
        expect(tolerant.facts.first.content, 'りんごが好き');
        expect(tolerant.places.length, 1);
        expect(tolerant.places.first.name, 'キッチン');
        expect(tolerant.skills.length, 1);
        expect(tolerant.skills.first.name, 'お化けのマネ');
        expect(tolerant.diaryEntries.length, 1);
        expect(tolerant.diaryEntries.first.title, 'たのしい1日');
        expect(tolerant.capabilityGaps.length, 1);
        expect(tolerant.capabilityGaps.first.title, 'お絵かき判定');

        // clearFactsAndTurns は facts + recentTurns のみ削除し他を保持
        final cleared = restored.clearFactsAndTurns();
        expect(cleared.facts, isEmpty);
        expect(cleared.recentTurns, isEmpty);
        expect(cleared.skills.length, 1);
        expect(cleared.places.length, 1);
        expect(cleared.diaryEntries.length, 1);
        expect(cleared.capabilityGaps.length, 1);
        expect(cleared.bond.xp, 50);

        // buildPromptMemoryBlock は maxPromptBlockChars (+ '…') を超過しない
        var big = BotMemorySnapshot.empty;
        for (var i = 0; i < BotMemorySnapshot.maxFacts; i++) {
          big = big.addFact(
            category: 'episode',
            content: 'エピソード$i:${'あ' * 180}',
          );
        }
        final bigBlock = big.buildPromptMemoryBlock();
        expect(
          bigBlock.length,
          lessThanOrEqualTo(BotMemorySnapshot.maxPromptBlockChars + 1),
        );
      },
    );

    test(
      'PathPlanner.computePurePursuitCommand avoids U-turn detour shortcutting',
      () {
        const pose = SpatialPose(
          frontYawRad: math.pi,
          trackingState: SpatialTrackingState.normal,
        );

        // 薄い壁を回り込む短い U 字迂回（dist(pose, finalGoal) == 0.30 <= 0.38）
        const shortUTurn = [
          SpatialPoint(0, -0.6),
          SpatialPoint(0.3, -0.6),
          SpatialPoint(0.3, 0),
        ];
        expect(pose.distanceTo(shortUTurn.last.x, shortUTurn.last.z),
            closeTo(0.30, 0.001));
        final shortRes = PathPlanner.computePurePursuitCommand(
          pose: pose,
          path: shortUTurn,
          maxSpeedPct: 65,
          leadingSensorHealthy: true,
        );
        expect(shortRes.arrived, isFalse);
        expect(shortRes.headingErrorDeg.abs(), lessThan(15));
        expect(shortRes.command.leftPct, lessThan(0));
        expect(shortRes.command.rightPct, lessThan(0));

        // より長い U 字迂回（dist(pose, finalGoal) > 0.38）でも第 1 区間 (-Z) を追従
        const longUTurn = [
          SpatialPoint(0, -0.9),
          SpatialPoint(0.3, -0.9),
          SpatialPoint(0.3, 0.5),
        ];
        expect(
          pose.distanceTo(longUTurn.last.x, longUTurn.last.z),
          greaterThan(0.38),
        );
        final longRes = PathPlanner.computePurePursuitCommand(
          pose: pose,
          path: longUTurn,
          maxSpeedPct: 65,
          leadingSensorHealthy: true,
        );
        expect(longRes.arrived, isFalse);
        expect(longRes.headingErrorDeg.abs(), lessThan(15));
        expect(longRes.command.leftPct, lessThan(0));
        expect(longRes.command.rightPct, lessThan(0));
      },
    );

    test(
      'BotMemorySnapshot normalizes CapabilityGap titles, deduplicates, '
      'and preserves UTF-16 surrogate pair integrity',
      () {
        // 改行/タブ入りタイトルの正規化と重複抑止
        var snap = BotMemorySnapshot.empty.recordCapabilityGap(
          title: 'ボール遊び\n\t自動追従',
          userRequest: 'req1',
          improvisedAction: 'act1',
          proposedImplementation: 'impl1',
        );
        expect(snap.capabilityGaps.length, 1);
        expect(snap.capabilityGaps.first.title, 'ボール遊び 自動追従');
        snap = snap.recordCapabilityGap(
          title: 'ボール遊び 自動追従',
          userRequest: 'req2',
          improvisedAction: 'act2',
          proposedImplementation: 'impl2',
        );
        expect(snap.capabilityGaps.length, 1);

        // 100 文字超タイトルの切り詰めと重複抑止
        final longTitle = 'あ' * 120;
        snap = snap.recordCapabilityGap(
          title: longTitle,
          userRequest: 'req3',
          improvisedAction: 'act3',
          proposedImplementation: 'impl3',
        );
        expect(snap.capabilityGaps.length, 2);
        expect(snap.capabilityGaps.last.title.runes.length, 100);
        snap = snap.recordCapabilityGap(
          title: 'あ' * 100,
          userRequest: 'req4',
          improvisedAction: 'act4',
          proposedImplementation: 'impl4',
        );
        expect(snap.capabilityGaps.length, 2);

        // 制御文字のみタイトルは拒否
        snap = snap.recordCapabilityGap(
          title: '\n\t',
          userRequest: 'req5',
          improvisedAction: 'act5',
          proposedImplementation: 'impl5',
        );
        expect(snap.capabilityGaps.length, 2);

        // UTF-16 サロゲートペア安全性（CustomBehaviorPlan & BotMemorySnapshot）
        final emojiPlan = CustomBehaviorPlan.fromMap({
          'name': '絵文字テスト',
          'thought_emoji': '🎉' * 10,
        });
        expect(emojiPlan.thoughtEmoji.runes.length, 8);
        _assertNoUnpairedSurrogates(emojiPlan.thoughtEmoji);
        final decodedEmojiPlan =
            jsonDecode(jsonEncode(emojiPlan.toJson())) as Map<String, dynamic>;
        expect(decodedEmojiPlan['thought_emoji'], emojiPlan.thoughtEmoji);

        var emojiSnap = BotMemorySnapshot.empty.addFact(
          category: 'episode',
          content: 'a${'🎉' * 220}',
        );
        final factContent = emojiSnap.facts.first.content;
        expect(factContent.runes.length, 200);
        _assertNoUnpairedSurrogates(factContent);

        for (var i = 0; i < BotMemorySnapshot.maxFacts; i++) {
          emojiSnap = emojiSnap.addFact(
            category: 'episode',
            content: 'x$i:${'🎉' * 180}',
          );
        }
        final emojiBlock = emojiSnap.buildPromptMemoryBlock();
        _assertNoUnpairedSurrogates(emojiBlock);
        final roundTripped = BotMemorySnapshot.fromJsonString(
          emojiSnap.toJsonString(),
        );
        expect(roundTripped.facts.length, emojiSnap.facts.length);
      },
    );

    test('RobotSettings.isValidGitHubRepo validates safe owner/repo syntax', () {
      expect(RobotSettings.isValidGitHubRepo('owner/repo'), isTrue);
      expect(RobotSettings.isValidGitHubRepo('my-org/repo.name_1'), isTrue);

      expect(RobotSettings.isValidGitHubRepo('owner/../gists#'), isFalse);
      expect(RobotSettings.isValidGitHubRepo('owner/repo?x=1'), isFalse);
      expect(RobotSettings.isValidGitHubRepo('./repo'), isFalse);
      expect(RobotSettings.isValidGitHubRepo('owner/..'), isFalse);
      expect(RobotSettings.isValidGitHubRepo('no-slash'), isFalse);
      expect(RobotSettings.isValidGitHubRepo('a/b/c'), isFalse);
    });
  });

  group('V3 Layer 3 ReflectionBrain & GitHub CapabilityGapService', () {
    test(
      'ReflectionBrain builds Gemini Helium payload without deprecated '
      'params, skips thought parts, caps outputs, and falls back gracefully',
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

        // API キー未設定時はローカルフォールバック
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

        // thought: true パートをスキップし、上限超過と未知 enum を正規化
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
                      {'thought': true, 'text': 'internal reasoning {bad'},
                      {
                        'text': jsonEncode({
                          'diary_title': 'みんなで大爆笑の日',
                          'diary_summary': 'たくさんなでなでしてもらえて嬉しかったにゃん！',
                          'highlight_mood': 'unknown_super_mood',
                          'extracted_facts': List.generate(
                            7,
                            (i) => {
                              'category': i == 0 ? 'invalid_cat' : 'preference',
                              'content': '記憶$i',
                            },
                          ),
                          'family_notes': List.generate(12, (i) => 'メモ$i'),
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
          contains('models/gemini-helium:generateContent'),
        );
        expect(cloudRes.usedCloudModel, isTrue);
        expect(cloudRes.diary.title, 'みんなで大爆笑の日');
        expect(cloudRes.diary.highlightMood, 'happy');
        expect(cloudRes.extractedFacts.length, 5);
        expect(cloudRes.extractedFacts.first.category, 'episode');
        expect(cloudRes.diary.familyNotes.length, 8);

        // HTTP 通信例外時はローカルフォールバック
        final netErrSvc = ReflectionBrainService(
          postJson: (uri, headers, payload) async =>
              throw Exception('network'),
        );
        final netErrRes = await netErrSvc.reflectAndCreateDiary(
          apiKey: 'dummy-key',
          assistantName: 'みみちゃん',
          memory: BotMemorySnapshot.empty,
        );
        expect(netErrRes.usedCloudModel, isFalse);
        expect(netErrRes.diary.summary, isNotEmpty);

        // 破損 JSON 応答時はローカルフォールバック
        final badJsonSvc = ReflectionBrainService(
          postJson: (uri, headers, payload) async => '{not valid json',
        );
        final badJsonRes = await badJsonSvc.reflectAndCreateDiary(
          apiKey: 'dummy-key',
          assistantName: 'みみちゃん',
          memory: BotMemorySnapshot.empty,
        );
        expect(badJsonRes.usedCloudModel, isFalse);
        expect(badJsonRes.diary.summary, isNotEmpty);
      },
    );

    test(
      'CapabilityGapService sanitizes secrets/PII, blocks traversal repos, '
      'retries 422 without labels, and tests connection',
      () async {
        final sanitized = CapabilityGapService.sanitizeForPublicIssue(
          'ケンタくん(けんた)と サトウ タロウ / さとう が '
          'ghp_fake_token_123456 github_pat_fake_123456 AIzaFakeKey123456 '
          'ya29.fake_access_token Bearer fake_bearer_tok '
          'test@example.com 090-0000-0000 custom_secret_val でテストした',
          privateNames: const ['ケンタ', 'サトウ タロウ'],
          extraSecrets: const ['custom_secret_val'],
        );
        for (final leaked in const [
          'ケンタ',
          'けんた',
          'サトウ',
          'タロウ',
          'さとう',
          'ghp_fake',
          'github_pat_fake',
          'AIzaFake',
          'ya29.fake',
          'fake_bearer_tok',
          'test@example.com',
          '090-0000-0000',
          'custom_secret_val',
        ]) {
          expect(sanitized, isNot(contains(leaked)));
        }
        expect(sanitized, contains('[家族]'));
        expect(sanitized, contains('[REDACTED_TOKEN]'));
        expect(sanitized, contains('[REDACTED_EMAIL]'));
        expect(sanitized, contains('[REDACTED_PHONE]'));

        // 大文字小文字を無視した名前マスキング
        final ciSanitized = CapabilityGapService.sanitizeForPublicIssue(
          'taro said hi to TARO',
          privateNames: const ['Taro'],
        );
        expect(ciSanitized, '[家族] said hi to [家族]');

        // 敬称・助詞付きプロファイル文からの抽出＆1文字登録名＆表記ゆらぎ正規化
        final advancedSanitized = CapabilityGapService.sanitizeForPublicIssue(
          'タロウとハナコとｹﾝﾀ、葵、か\u3099ぎ、'
          '０９０－００００－００００、+81-90-0000-0000、'
          'PIN=864209 TOK=custom_ephem_xyz987',
          privateNames: const ['長男はタロウくんです', 'ハナコとケンタ', 'がぎ', '葵'],
          exactPrivateNames: const ['葵'],
          extraSecrets: const ['864209', 'custom_ephem_xyz987'],
        );
        for (final leaked in const [
          'タロウ',
          'ハナコ',
          'ｹﾝﾀ',
          'ケンタ',
          '葵',
          'か\u3099ぎ',
          'がぎ',
          '０９０－００００－００００',
          '090-0000-0000',
          '+81-90-0000-0000',
          '864209',
          'custom_ephem_xyz987',
        ]) {
          expect(advancedSanitized, isNot(contains(leaked)));
        }
        expect(advancedSanitized, contains('[家族]'));
        expect(advancedSanitized, contains('[REDACTED_PHONE]'));
        expect(advancedSanitized, contains('[REDACTED_TOKEN]'));

        // privateNames のみ（exactPrivateNames なし）では 1 文字名は誤爆しない
        expect(
          CapabilityGapService.sanitizeForPublicIssue(
            '葵の花が咲いた',
            privateNames: const ['葵'],
          ),
          '葵の花が咲いた',
        );

        // パストラバーサル等の不正リポジトリは HTTP 呼び出しゼロで拒否
        var httpCalls = 0;
        final guardSvc = CapabilityGapService(
          getJson: (uri, headers) async {
            httpCalls++;
            return (statusCode: 200, body: '{}');
          },
          postJson: (uri, headers, body) async {
            httpCalls++;
            return (statusCode: 201, body: '{}');
          },
        );
        final badRepoFile = await guardSvc.fileCapabilityGap(
          token: 'ghp_fake_token_123456',
          repo: 'owner/../gists#',
          gap: CapabilityGapRecord(
            id: 'g0',
            title: '不正リポテスト',
            userRequest: 'req',
            improvisedAction: 'act',
            proposedImplementation: 'impl',
            createdAt: DateTime(2026, 12, 19),
          ),
          characterName: 'みみちゃん',
        );
        expect(badRepoFile.filed, isFalse);
        final badRepoTest = await guardSvc.testConnection(
          token: 'ghp_fake_token_123456',
          repo: 'owner/../gists#',
        );
        expect(badRepoTest.ok, isFalse);
        expect(httpCalls, 0);

        // testConnection 200 / 401
        final okSvc = CapabilityGapService(
          getJson: (uri, headers) async => (statusCode: 200, body: '{}'),
        );
        expect(
          (await okSvc.testConnection(
            token: 'ghp_fake_token_123456',
            repo: 'mono0926/electronics',
          )).ok,
          isTrue,
        );
        final unauthSvc = CapabilityGapService(
          getJson: (uri, headers) async => (statusCode: 401, body: '{}'),
        );
        expect(
          (await unauthSvc.testConnection(
            token: 'ghp_fake_token_123456',
            repo: 'mono0926/electronics',
          )).ok,
          isFalse,
        );

        // HTTP 422 時は labels なしで 1 回リトライして 201 成功
        final postedPayloads = <Map<String, dynamic>>[];
        final retrySvc = CapabilityGapService(
          postJson: (uri, headers, body) async {
            expect(uri.path, '/repos/mono0926/electronics/issues');
            expect(headers['Authorization'], 'Bearer ghp_fake_token_123456');
            postedPayloads.add(jsonDecode(body) as Map<String, dynamic>);
            if (postedPayloads.length == 1) {
              return (statusCode: 422, body: '{"message":"invalid label"}');
            }
            return (
              statusCode: 201,
              body: jsonEncode({
                'number': 99,
                'html_url': 'https://github.com/mono0926/electronics/issues/99',
              }),
            );
          },
        );
        final res = await retrySvc.fileCapabilityGap(
          token: 'ghp_fake_token_123456',
          repo: 'mono0926/electronics',
          gap: CapabilityGapRecord(
            id: 'g1',
            title: '8の字ダッシュ専用化',
            userRequest: 'タロウの前で8の字で走って',
            improvisedAction: 'compose_custom_behavior で曲線実行',
            proposedImplementation: '組み込みプリセット追加',
            createdAt: DateTime(2026, 12, 19),
          ),
          characterName: 'みみちゃん',
          privateNames: const ['タロウ'],
        );
        expect(res.filed, isTrue);
        expect(res.issueNumber, 99);
        expect(postedPayloads.length, 2);
        expect(postedPayloads[0].containsKey('labels'), isTrue);
        expect(postedPayloads[1].containsKey('labels'), isFalse);
        expect(postedPayloads[1]['body'], isNot(contains('タロウ')));
        expect(postedPayloads[1]['body'], contains('[家族]'));
      },
    );

    test(
      'CapabilityGapService.sanitizeForPublicIssue masks profile/place/'
      'iterative honorifics, protects normal JP words, and ignores secret case',
      () {
        // profile 記憶・場所メモ・敬称+終助詞の反復除去
        final stripped = CapabilityGapService.sanitizeForPublicIssue(
          'タロウとハナコが一緒に遊んだ',
          privateNames: const ['長男のタロウ', 'ハナコの部屋'],
        );
        expect(stripped, isNot(contains('タロウ')));
        expect(stripped, isNot(contains('ハナコ')));
        expect(stripped, contains('[家族]'));

        final iterative = CapabilityGapService.sanitizeForPublicIssue(
          'タロウが手を振った',
          privateNames: const ['タロウくんだよ'],
        );
        expect(iterative, isNot(contains('タロウ')));
        expect(iterative, contains('[家族]'));

        // exactPrivateNames は日本語助詞で 1 文字分割せず通常語を破壊しない
        final preserved = CapabilityGapService.sanitizeForPublicIssue(
          'できないこととバナナの話',
          exactPrivateNames: const ['はな', 'ともき', 'さとる'],
        );
        expect(preserved, 'できないこととバナナの話');

        // 一方、未分割 1 文字登録名（「葵」）は確実にマスクされる
        final singleCharMasked = CapabilityGapService.sanitizeForPublicIssue(
          '葵が笑顔になった',
          exactPrivateNames: const ['葵'],
        );
        expect(singleCharMasked, isNot(contains('葵')));
        expect(singleCharMasked, contains('[家族]'));

        // extraSecrets は大文字・小文字を区別せずマスクされる
        final secretMasked = CapabilityGapService.sanitizeForPublicIssue(
          'token=mycustomsecretkey42 / MYCUSTOMSECRETKEY42',
          extraSecrets: const ['MyCustomSecretKey42'],
        );
        expect(
          secretMasked.toLowerCase(),
          isNot(contains('mycustomsecretkey42')),
        );
        expect(secretMasked, 'token=[REDACTED_TOKEN] / [REDACTED_TOKEN]');
      },
    );
  });

  group('V3 platform channel contracts & SettingsRepository', () {
    test(
      'AmbientSoundService setEnabled & soundStream event parsing',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final fakeApi = _FakeV3WakeWordHostApi();
        final svc = AmbientSoundService(api: fakeApi);

        await svc.setEnabled(enabled: true);
        expect(fakeApi.ambientEnabledCalls, [true]);

        final ev = await svc.soundStream.first;
        expect(ev.category, AmbientSoundCategory.snap);
        expect(ev.rawIdentifier, 'finger_snapping');
        expect(ev.confidence, closeTo(0.88, 0.001));
      },
    );

    test('DeviceEnvService currentEnvironment & envStream parsing', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final fakeApi = _FakeV3ThermalHostApi();
      final svc = DeviceEnvService(api: fakeApi);

      final cur = await svc.currentEnvironment();
      expect(cur.batteryPercent, 72);
      expect(cur.isCharging, isTrue);
      expect(cur.screenBrightness, closeTo(0.4, 0.001));

      final ev = await svc.envStream.first;
      expect(ev.batteryPercent, 15);
      expect(ev.isLowBattery, isTrue);
      expect(ev.screenBrightness, closeTo(0.2, 0.001));
    });

    test(
      'ArkitSpatialService parses semanticGridBytes, worldMappingStatus, '
      'gridUpdated, recognizedPersonName, and worldMap methods',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final fakeApi = _FakeV3SpatialHostApi();
        final svc = ArkitSpatialService(api: fakeApi);

        final updates = await svc.spatialStream.take(2).toList();
        expect(updates[0].gridUpdated, isTrue);
        expect(updates[0].grid?.semanticAt(1, 0), SemanticCellType.table);
        expect(updates[0].grid?.semanticAt(1, 1), SemanticCellType.seat);
        expect(updates[0].worldMappingStatus, WorldMappingStatus.mapped);
        expect(updates[0].relocalizedFromSavedMap, isTrue);
        expect(updates[0].hasSavedWorldMap, isTrue);
        expect(updates[0].recognizedPersonName, 'タロウ');
        expect(updates[0].faceWidth, closeTo(0.18, 0.001));
        expect(updates[0].faceHeight, closeTo(0.22, 0.001));
        expect(updates[0].personWidth, closeTo(0.42, 0.001));
        expect(updates[0].personHeight, closeTo(0.78, 0.001));

        expect(updates[1].gridUpdated, isFalse);
        expect(updates[1].grid, isNotNull);
        expect(updates[1].worldMappingStatus, WorldMappingStatus.extending);

        expect((await svc.saveWorldMap()).saved, isTrue);
        expect(await svc.hasSavedWorldMap(), isTrue);
        await svc.clearSavedWorldMap();
        expect(
          fakeApi.calls,
          containsAll([
            'saveWorldMap',
            'hasSavedWorldMap',
            'clearSavedWorldMap',
          ]),
        );
      },
    );

    test(
      'DualCameraService V3 parses visionStream fields and face enrollment '
      'methods',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final fakeApi = _FakeV3CameraHostApi();
        final svc = DualCameraService(api: fakeApi);

        final face = await svc.visionStream.first;
        expect(face.ambientBrightness, closeTo(0.12, 0.001));
        expect(face.bodyPose, BodyPoseAction.armsRaised);
        expect(face.recognizedPersonName, 'タロウ');
        expect(face.recognizedPersonConfidence, closeTo(0.91, 0.001));

        final enroll = await svc.enrollFace('タロウ');
        expect(enroll.enrolled, isTrue);
        expect(enroll.sampleCount, 2);
        expect(enroll.names, ['タロウ']);
        expect(await svc.listEnrolledFaces(), ['タロウ']);
        expect(await svc.deleteEnrolledFace('タロウ'), isEmpty);
        await svc.clearEnrolledFaces();
        expect(
          fakeApi.calls,
          containsAll([
            'enrollFace',
            'listEnrolledFaces',
            'deleteEnrolledFace',
            'clearEnrolledFaces',
          ]),
        );
      },
    );

    test('LiveAudioService.playCustomMelody sends notes and persona', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final fakeApi = _FakeV3LiveAudioHostApi();
      final svc = LiveAudioService(api: fakeApi);

      await svc.playCustomMelody(
        notes: const [
          CustomToneNote(startHz: 440, endHz: 660, durationMs: 250, gain: 0.7),
        ],
        persona: 'cat',
      );
      expect(fakeApi.capturedPersona, 'cat');
      final notes = fakeApi.capturedNotes!;
      expect(notes.length, 1);
      final note = notes.first;
      expect(note.startHz, 440.0);
      expect(note.endHz, 660.0);
      expect(note.durationSec, closeTo(0.25, 0.001));
      expect(note.gain, closeTo(0.7, 0.001));
    });

    test(
      'MemoryRepository marks lastLoadFailed on corrupt JSON until clear()',
      () async {
        final store = InMemoryKeyValueStore();
        await store.write('ai_bot_persistent_memory_v1', '{not valid json');
        final repo = MemoryRepository(store);
        final loaded = await repo.load();
        expect(loaded.facts, isEmpty);
        expect(repo.lastLoadFailed, isTrue);

        await repo.clear();
        expect(repo.lastLoadFailed, isFalse);
      },
    );

    test(
      'MemoryRepository(SecureMemoryStore()) handles raw short payloads, '
      'gzip >= 512 JP+emoji payloads, legacy uncompressed >= 512, and corrupt '
      'gz1 data',
      () async {
        const storage = FlutterSecureStorage();
        const key = 'ai_bot_persistent_memory_v1';
        final repo = MemoryRepository(SecureMemoryStore());

        // (a) < 512 chars -> 無圧縮保存・完全一致で復元
        final shortSnap = BotMemorySnapshot.empty.addFact(
          category: 'preference',
          content: 'りんごが好き',
        );
        expect(shortSnap.toJsonString().length, lessThan(512));
        await repo.save(shortSnap);
        final rawShort = await storage.read(key: key);
        expect(rawShort, isNotNull);
        expect(rawShort, isNot(startsWith('gz1:')));
        final loadedShort = await repo.load();
        expect(repo.lastLoadFailed, isFalse);
        expect(loadedShort.facts.map((f) => f.content), ['りんごが好き']);

        // (b) >= 512 chars (日本語＋絵文字) -> gz1: 圧縮保存・劣化ゼロ復元
        final factContents = [
          for (var i = 0; i < 6; i++)
            '🌟タロウとハナコのおさんぽ記録#$i 🎵 今日の公園は楽しかったよ！',
        ];
        var longSnap = BotMemorySnapshot.empty;
        for (final content in factContents) {
          longSnap = longSnap.addFact(category: 'episode', content: content);
        }
        expect(longSnap.toJsonString().length, greaterThanOrEqualTo(512));
        await repo.save(longSnap);
        final rawLong = await storage.read(key: key);
        expect(rawLong, isNotNull);
        expect(rawLong, startsWith('gz1:'));
        final loadedLong = await repo.load();
        expect(repo.lastLoadFailed, isFalse);
        expect(
          loadedLong.facts.map((f) => f.content).toList(),
          factContents,
        );
        for (final fact in loadedLong.facts) {
          _assertNoUnpairedSurrogates(fact.content);
        }

        // (c) 旧来の無圧縮 JSON (>= 512 chars) の後方互換読み込み
        final legacyJson = longSnap.toJsonString();
        expect(legacyJson.length, greaterThanOrEqualTo(512));
        expect(legacyJson, isNot(startsWith('gz1:')));
        await storage.write(key: key, value: legacyJson);
        final loadedLegacy = await repo.load();
        expect(repo.lastLoadFailed, isFalse);
        expect(
          loadedLegacy.facts.map((f) => f.content).toList(),
          factContents,
        );

        // (d) 破損した gz1: データ -> 例外なし・空スナップショット・lastLoadFailed=true
        await storage.write(key: key, value: 'gz1:!!!');
        final loadedCorrupt = await repo.load();
        expect(repo.lastLoadFailed, isTrue);
        expect(loadedCorrupt.facts, isEmpty);
        expect(loadedCorrupt.places, isEmpty);
        expect(loadedCorrupt.skills, isEmpty);
        expect(loadedCorrupt.diaryEntries, isEmpty);
        expect(loadedCorrupt.capabilityGaps, isEmpty);
      },
    );

    test('SettingsRepository defaults autoFileCapabilityGap=false and '
        'round-trips V3 settings', () async {
      final repo = SettingsRepository();
      final defaults = await repo.load();
      expect(defaults.autoFileCapabilityGap, isFalse);

      const updated = RobotSettings(
        ambientSoundEnabled: false,
        nightModeAutoEnabled: false,
        reflectionEnabled: false,
        githubToken: 'ghp_fake_token_123456',
        githubRepo: 'my-org/my-bot',
        autoFileCapabilityGap: true,
      );
      await repo.save(updated);
      final reloaded = await repo.load();
      expect(reloaded.ambientSoundEnabled, isFalse);
      expect(reloaded.nightModeAutoEnabled, isFalse);
      expect(reloaded.reflectionEnabled, isFalse);
      expect(reloaded.githubToken, 'ghp_fake_token_123456');
      expect(reloaded.githubRepo, 'my-org/my-bot');
      expect(reloaded.autoFileCapabilityGap, isTrue);
    });
  });

  group('RobotController V3 integration tests', () {
    late _FakeV3Ble ble;
    late _FakeV3Camera camera;
    late _FakeV3Spatial spatial;
    late _FakeV3Audio audio;
    late _FakeV3Live live;
    late _FakeAmbientSound ambientSound;
    late _FakeDeviceEnv deviceEnv;
    late _FakeReflectionBrain reflectionBrain;
    late StreamController<AccelerometerEvent> accelCtrl;
    late List<String> postedIssueBodies;
    late ProviderContainer container;

    setUp(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const sensorsCh = MethodChannel('dev.fluttercommunity.plus/sensors/method');
      const permCh = MethodChannel('flutter.baseflow.com/permissions/methods');
      messenger
        ..setMockMethodCallHandler(sensorsCh, (call) async => null)
        ..setMockMethodCallHandler(permCh, (call) async {
          final raw = call.arguments;
          if (raw is List) {
            return <int, int>{
              for (final id in raw.whereType<int>()) id: 1,
            };
          }
          return <int, int>{1: 1, 7: 1};
        });
      addTearDown(() {
        messenger
          ..setMockMethodCallHandler(sensorsCh, null)
          ..setMockMethodCallHandler(permCh, null);
      });

      ble = _FakeV3Ble();
      camera = _FakeV3Camera();
      spatial = _FakeV3Spatial();
      audio = _FakeV3Audio();
      live = _FakeV3Live();
      ambientSound = _FakeAmbientSound();
      deviceEnv = _FakeDeviceEnv();
      reflectionBrain = _FakeReflectionBrain();
      accelCtrl = StreamController<AccelerometerEvent>.broadcast();
      postedIssueBodies = <String>[];

      container = ProviderContainer(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          dualCameraServiceProvider.overrideWithValue(camera),
          arkitSpatialServiceProvider.overrideWithValue(spatial),
          liveAudioServiceProvider.overrideWithValue(audio),
          geminiLiveServiceProvider.overrideWithValue(live),
          ambientSoundServiceProvider.overrideWithValue(ambientSound),
          deviceEnvServiceProvider.overrideWithValue(deviceEnv),
          reflectionBrainServiceProvider.overrideWithValue(reflectionBrain),
          capabilityGapServiceProvider.overrideWithValue(
            CapabilityGapService(
              postJson: (uri, headers, body) async {
                postedIssueBodies.add(body);
                return (
                  statusCode: 201,
                  body: jsonEncode({
                    'number': 42,
                    'html_url':
                        'https://github.com/mono0926/electronics/issues/42',
                  }),
                );
              },
            ),
          ),
          accelerometerStreamProvider.overrideWithValue(accelCtrl.stream),
          memoryRepositoryProvider.overrideWithValue(
            MemoryRepository(InMemoryKeyValueStore()),
          ),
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
      'dispatches all 6 V3 Live tools, prevents duplicate filing, and scrubs '
      'profile fact names & apiKey',
      () async {
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
            githubToken: 'ghp_fake_token_123456',
            githubRepo: 'mono0926/electronics',
            autoFileCapabilityGap: true,
          ),
        );

        expect(await ctrl.startLiveSession(), isTrue);
        expect(live.isConnected, isTrue);

        // profile 記憶を保存してサニタイズ対象に含める
        live.emitToolCall(
          const GeminiToolCall(
            id: 'mem1',
            name: 'save_memory',
            args: {'category': 'profile', 'content': 'ケンタが長男'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));

        // 1. compose_custom_behavior（非ブロッキング応答・音階・特技保存）
        live.emitToolCall(
          const GeminiToolCall(
            id: 't_compose',
            name: 'compose_custom_behavior',
            args: {
              'name': 'くるりんお辞儀',
              'description': '可愛くお辞儀する特技',
              'thought_emoji': '🎩',
              'thought_text': 'ペコリ！',
              'mood': 'happy',
              'sound_notes': [
                {'start_hz': 440, 'end_hz': 660, 'duration_ms': 100},
              ],
              'steps': [
                {'type': 'wait', 'duration_ms': 50},
                {'type': 'mood', 'mood': 'curious'},
              ],
              'save_as_skill': true,
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final composeResp = live.responseFor('t_compose');
        expect(composeResp?['performed'], isTrue);
        expect(composeResp?['saved_as_skill'], isTrue);
        expect(audio.customMelodyCalls, 1);
        expect(
          container.read(robotControllerProvider).learnedSkills.length,
          1,
        );

        // 2. perform_learned_skill
        live.emitToolCall(
          const GeminiToolCall(
            id: 't_skill',
            name: 'perform_learned_skill',
            args: {'name': 'くるりん'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('t_skill')?['performed'], isTrue);
        expect(audio.customMelodyCalls, 2);

        // 3. save_world_map（実機 ARKit 稼働中）
        expect(await ctrl.startSpatialExploration(autoTurn180: false), isTrue);
        live.emitToolCall(
          const GeminiToolCall(
            id: 't_map',
            name: 'save_world_map',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('t_map')?['saved'], isTrue);
        expect(
          container.read(robotControllerProvider).spatial.hasSavedWorldMap,
          isTrue,
        );

        // 4. enroll_family_face
        live.emitToolCall(
          const GeminiToolCall(
            id: 't_face',
            name: 'enroll_family_face',
            args: {'name': 'パパ'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('t_face')?['enrolled'], isTrue);
        expect(
          container.read(robotControllerProvider).enrolledFaceNames,
          contains('パパ'),
        );

        // 5. generate_daily_diary（ON -> generated: true / OFF -> disabled: true）
        live.emitToolCall(
          const GeminiToolCall(
            id: 't_diary_on',
            name: 'generate_daily_diary',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(live.responseFor('t_diary_on')?['generated'], isTrue);
        expect(
          container.read(robotControllerProvider).diaryEntries.length,
          1,
        );

        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            reflectionEnabled: false,
          ),
        );
        live.emitToolCall(
          const GeminiToolCall(
            id: 't_diary_off',
            name: 'generate_daily_diary',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final diaryOff = live.responseFor('t_diary_off');
        expect(diaryOff?['generated'], isFalse);
        expect(diaryOff?['disabled'], isTrue);

        // 6. report_capability_gap（自動起票＋重複抑止＋profile 名・apiKey 除去）
        live.emitToolCall(
          const GeminiToolCall(
            id: 't_gap_1',
            name: 'report_capability_gap',
            args: {
              'title': 'ボール転がしゲーム',
              'user_request': 'ケンタが AIzaDummySecretKey999 でボール遊びしたい',
              'improvised_action': '前進プッシュで代替実演',
              'proposed_implementation': '物体追従モード追加',
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final gap1 = live.responseFor('t_gap_1');
        expect(gap1?['recorded'], isTrue);
        expect(gap1?['filed_to_github'], isTrue);
        expect(postedIssueBodies.length, 1);
        expect(postedIssueBodies.first, isNot(contains('ケンタ')));
        expect(
          postedIssueBodies.first,
          isNot(contains('AIzaDummySecretKey999')),
        );
        expect(postedIssueBodies.first, contains('[家族]'));
        expect(postedIssueBodies.first, contains('[REDACTED_TOKEN]'));

        // 同タイトル再投入では重複起票しない
        live.emitToolCall(
          const GeminiToolCall(
            id: 't_gap_2',
            name: 'report_capability_gap',
            args: {
              'title': 'ボール転がしゲーム',
              'user_request': 'もう一度ボール遊びしたい',
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('t_gap_2')?['filed_to_github'], isTrue);
        expect(postedIssueBodies.length, 1);
      },
    );

    test(
      'stop_robot preempts slow in-flight generate_daily_diary immediately',
      () async {
        final slowDiary = Completer<void>();
        reflectionBrain.gate = slowDiary;

        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        live.emitToolCall(
          const GeminiToolCall(
            id: 'slow_diary',
            name: 'generate_daily_diary',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('slow_diary'), isNull);

        live.emitToolCall(
          const GeminiToolCall(
            id: 'estop_1',
            name: 'stop_robot',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        // 遅い日記生成の完了前に緊急停止が完了＆応答済みであること
        expect(live.responseFor('slow_diary'), isNull);
        expect(live.responseFor('estop_1')?['stopped'], isTrue);
        expect(ble.motorLog, isNotEmpty);
        expect(ble.motorLog.last.estop, isTrue);

        slowDiary.complete();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(live.responseFor('slow_diary')?['generated'], isTrue);
      },
    );

    test(
      'clearFactsOnly preserves skills/diary/faces while clearAllMemories '
      'wipes all and clears enrolled faces',
      () async {
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // 記憶・特技・日記・顔を投入
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);
        live.emitToolCall(
          const GeminiToolCall(
            id: 'm1',
            name: 'save_memory',
            args: {'category': 'preference', 'content': 'すいか好き'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await ctrl.performCustomBehavior(
          CustomBehaviorPlan.fromMap({
            'name': 'お辞儀',
            'steps': [
              {'type': 'mood', 'mood': 'happy'},
            ],
            'save_as_skill': true,
          }),
        );
        await ctrl.runBackgroundReflection();
        await ctrl.enrollCurrentFace('パパ');

        expect(container.read(robotControllerProvider).memories, isNotEmpty);
        expect(
          container.read(robotControllerProvider).learnedSkills,
          isNotEmpty,
        );
        expect(
          container.read(robotControllerProvider).diaryEntries,
          isNotEmpty,
        );
        expect(
          container.read(robotControllerProvider).enrolledFaceNames,
          contains('パパ'),
        );

        await ctrl.clearFactsOnly();
        expect(container.read(robotControllerProvider).memories, isEmpty);
        expect(
          container.read(robotControllerProvider).learnedSkills,
          isNotEmpty,
        );
        expect(
          container.read(robotControllerProvider).diaryEntries,
          isNotEmpty,
        );
        expect(
          container.read(robotControllerProvider).enrolledFaceNames,
          contains('パパ'),
        );
        expect(camera.clearEnrolledFacesCalled, isFalse);

        await ctrl.clearAllMemories();
        expect(container.read(robotControllerProvider).memories, isEmpty);
        expect(container.read(robotControllerProvider).learnedSkills, isEmpty);
        expect(container.read(robotControllerProvider).diaryEntries, isEmpty);
        expect(
          container.read(robotControllerProvider).enrolledFaceNames,
          isEmpty,
        );
        expect(camera.clearEnrolledFacesCalled, isTrue);
      },
    );

    test(
      'night-mode hysteresis suppresses ambient sound & body pose reactions '
      'and wakes on bright recovery',
      () async {
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // 暗所明るさ (0.12) を繰り返し与えて EMA を 0.16 未満へ落とす
        for (var i = 0; i < 12; i++) {
          camera.emitFace(
            const FaceDetectionResult(
              detected: false,
              centerX: 0.5,
              centerY: 0.5,
              width: 0,
              height: 0,
              dualCameraActive: false,
              activeCamera: 'front',
              ambientBrightness: 0.12,
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(robotControllerProvider).isNightMode, isTrue);
        expect(container.read(robotControllerProvider).mood, RobotMood.sleepy);

        // ナイトモード中は環境音・全身ポーズのリアクションを抑制
        ambientSound.emit(
          AmbientSoundEvent(
            category: AmbientSoundCategory.sneeze,
            rawIdentifier: 'sneeze',
            confidence: 0.9,
            detectedAt: DateTime.now(),
          ),
        );
        camera.emitFace(
          const FaceDetectionResult(
            detected: false,
            centerX: 0.5,
            centerY: 0.5,
            width: 0,
            height: 0,
            dualCameraActive: false,
            activeCamera: 'front',
            bodyPose: BodyPoseAction.armsRaised,
            ambientBrightness: 0.12,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          container.read(robotControllerProvider).activeThought?.emoji,
          '🌙',
        );
        expect(container.read(robotControllerProvider).mood, RobotMood.sleepy);

        // ヒステリシス域 (0.20 < 0.23) ではナイトモード維持
        for (var i = 0; i < 12; i++) {
          camera.emitFace(
            const FaceDetectionResult(
              detected: false,
              centerX: 0.5,
              centerY: 0.5,
              width: 0,
              height: 0,
              dualCameraActive: false,
              activeCamera: 'front',
              ambientBrightness: 0.20,
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(robotControllerProvider).isNightMode, isTrue);

        // 0.27 回復でナイトモード解除＆眠気から復帰
        for (var i = 0; i < 12; i++) {
          camera.emitFace(
            const FaceDetectionResult(
              detected: false,
              centerX: 0.5,
              centerY: 0.5,
              width: 0,
              height: 0,
              dualCameraActive: false,
              activeCamera: 'front',
              ambientBrightness: 0.27,
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(robotControllerProvider).isNightMode, isFalse);
        expect(
          container.read(robotControllerProvider).mood,
          isNot(RobotMood.sleepy),
        );
        expect(ctrl.state.activeThought?.emoji, '☀️');
      },
    );

    test(
      'handles ambient sound, charging, lowBattery, bodyPose, '
      'and recognized person greeting',
      () async {
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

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

        // 2. 低バッテリーアラート
        deviceEnv.emit(
          const DeviceEnvironmentState(
            batteryLevel: 0.15,
            batteryState: DeviceBatteryState.unplugged,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          container.read(robotControllerProvider).activeThought?.emoji,
          '🔋',
        );
        expect(live.sentTexts.any((t) => t.contains('15%')), isTrue);

        // 3. 充電開始リアクション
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

        // 4. 家族顔認識＋挨拶＋Live context note
        camera.emitFace(
          const FaceDetectionResult(
            detected: true,
            centerX: 0.5,
            centerY: 0.5,
            width: 0.25,
            height: 0.3,
            dualCameraActive: false,
            activeCamera: 'front',
            recognizedPersonName: 'タロウ',
            recognizedPersonConfidence: 0.88,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          container.read(robotControllerProvider).activePersonName,
          'タロウ',
        );
        expect(
          live.contextNotes.any(
            (n) => n.contains('[家族認識]') && n.contains('タロウ'),
          ),
          isTrue,
        );

        // 5. 全身ポーズ (armsRaised) リアクション（先行アクションキューが空の状態で確認）
        await ctrl.emergencyStop();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        camera.emitFace(
          const FaceDetectionResult(
            detected: false,
            centerX: 0.5,
            centerY: 0.5,
            width: 0,
            height: 0,
            dualCameraActive: false,
            activeCamera: 'front',
            bodyPose: BodyPoseAction.armsRaised,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          container.read(robotControllerProvider).activeThought?.emoji,
          '🙌',
        );
        expect(live.sentTexts.any((t) => t.contains('バンザイ')), isTrue);
      },
    );

    test(
      '_performTimedDrive enforces all t=0 safety guards via move_robot '
      'with positive control',
      () async {
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        Future<void> runMoveAndCheck({
          required String id,
          required BotTelemetry telemetry,
          required Map<String, dynamic> args,
          required bool expectMovement,
        }) async {
          ble.motorLog.clear();
          ble.emitTelemetry(telemetry);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          live.emitToolCall(
            GeminiToolCall(id: id, name: 'move_robot', args: args),
          );
          await Future<void>.delayed(const Duration(milliseconds: 300));
          final nonZero = ble.motorLog.where(
            (m) => m.leftPct != 0 || m.rightPct != 0,
          );
          if (expectMovement) {
            expect(
              nonZero.any((m) => m.leftPct > 0 && m.rightPct > 0),
              isTrue,
              reason: '$id should emit forward command',
            );
            expect(ble.motorLog.last.leftPct, 0);
            expect(ble.motorLog.last.rightPct, 0);
          } else {
            expect(nonZero, isEmpty, reason: '$id should emit ZERO movement');
          }
        }

        // 1. 段差検知 -> forward 禁止
        await runMoveAndCheck(
          id: 'drv_cliff',
          telemetry: const BotTelemetry(
            frontMm: 900,
            rearMm: 900,
            safetyFlags: BleProtocol.flagCliffFront,
            uptime100ms: 10,
          ),
          args: const {'direction': 'forward', 'duration_ms': 200},
          expectMovement: false,
        );

        // 2. 前方衝突フラグ -> forward 禁止
        await runMoveAndCheck(
          id: 'drv_front_blocked',
          telemetry: const BotTelemetry(
            frontMm: 900,
            rearMm: 900,
            safetyFlags: BleProtocol.flagFrontBlocked,
            uptime100ms: 11,
          ),
          args: const {'direction': 'forward', 'duration_ms': 200},
          expectMovement: false,
        );

        // 3. 後方衝突フラグ -> backward 禁止
        await runMoveAndCheck(
          id: 'drv_rear_blocked',
          telemetry: const BotTelemetry(
            frontMm: 900,
            rearMm: 900,
            safetyFlags: BleProtocol.flagRearBlocked,
            uptime100ms: 12,
          ),
          args: const {'direction': 'backward', 'duration_ms': 200},
          expectMovement: false,
        );

        // 4. stop_at_obstacle_cm: 25 vs frontMm: 180 -> forward 禁止
        await runMoveAndCheck(
          id: 'drv_obstacle_stop',
          telemetry: const BotTelemetry(
            frontMm: 180,
            rearMm: 900,
            safetyFlags: 0,
            uptime100ms: 13,
          ),
          args: const {
            'direction': 'forward',
            'duration_ms': 200,
            'stop_at_obstacle_cm': 25,
          },
          expectMovement: false,
        );

        // 5. 陽性対照: クリアなテレメトリ -> 前進指令を送り (0, 0) で停止
        await runMoveAndCheck(
          id: 'drv_clear_forward',
          telemetry: const BotTelemetry(
            frontMm: 900,
            rearMm: 900,
            safetyFlags: 0,
            uptime100ms: 14,
          ),
          args: const {'direction': 'forward', 'duration_ms': 200},
          expectMovement: true,
        );
      },
    );

    test(
      'GitHub capability gap enforces opt-in, concurrency lock, title '
      'normalization, extraSecrets redaction, and rate limit',
      () async {
        final localBle = _FakeV3Ble();
        final localCam = _FakeV3Camera();
        final localSpatial = _FakeV3Spatial();
        final localAudio = _FakeV3Audio();
        final localLive = _FakeV3Live();
        final localAmbient = _FakeAmbientSound();
        final localEnv = _FakeDeviceEnv();
        final localBrain = _FakeReflectionBrain();
        final localAccel = StreamController<AccelerometerEvent>.broadcast();
        final postBodies = <String>[];
        Completer<void>? postGate;
        final localContainer = ProviderContainer(
          overrides: [
            bleServiceProvider.overrideWithValue(localBle),
            dualCameraServiceProvider.overrideWithValue(localCam),
            arkitSpatialServiceProvider.overrideWithValue(localSpatial),
            liveAudioServiceProvider.overrideWithValue(localAudio),
            geminiLiveServiceProvider.overrideWithValue(localLive),
            ambientSoundServiceProvider.overrideWithValue(localAmbient),
            deviceEnvServiceProvider.overrideWithValue(localEnv),
            reflectionBrainServiceProvider.overrideWithValue(localBrain),
            capabilityGapServiceProvider.overrideWithValue(
              CapabilityGapService(
                postJson: (uri, headers, body) async {
                  postBodies.add(body);
                  if (postGate != null) {
                    await postGate.future;
                  }
                  return (
                    statusCode: 201,
                    body: jsonEncode({
                      'number': 100 + postBodies.length,
                      'html_url':
                          'https://github.com/mono0926/electronics/issues/${100 + postBodies.length}',
                    }),
                  );
                },
              ),
            ),
            accelerometerStreamProvider.overrideWithValue(localAccel.stream),
            memoryRepositoryProvider.overrideWithValue(
              MemoryRepository(InMemoryKeyValueStore()),
            ),
          ],
        );
        addTearDown(() async {
          localContainer.dispose();
          await localBle.dispose();
          await localCam.dispose();
          await localSpatial.dispose();
          await localAudio.dispose();
          await localLive.dispose();
          await localAmbient.dispose();
          await localEnv.dispose();
          await localAccel.close();
        });

        final ctrl = localContainer.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          localContainer.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
            blePin: '864209',
            ephemeralToken: 'custom_ephem_xyz987',
            githubToken: 'ghp_fake_token_123456',
            githubRepo: 'mono0926/electronics',
            autoFileCapabilityGap: false,
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        // 制御文字のみタイトルは拒否
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'gap_ctrl_only',
            name: 'report_capability_gap',
            args: {'title': '\n\t', 'user_request': 'test'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(localLive.responseFor('gap_ctrl_only')?['recorded'], isFalse);

        // opt-in OFF（既定）ではローカル記録のみで HTTP POST ゼロ
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'gap_optin_off',
            name: 'report_capability_gap',
            args: {
              'title': 'ボール遊び\n\t自動追従',
              'user_request': 'PIN 864209 と custom_ephem_xyz987 を使った要求',
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(localLive.responseFor('gap_optin_off')?['recorded'], isTrue);
        expect(
          localLive.responseFor('gap_optin_off')?['filed_to_github'],
          isFalse,
        );
        expect(postBodies, isEmpty);

        // 正規化後タイトルでの再投入は重複記録しない
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'gap_dup',
            name: 'report_capability_gap',
            args: {'title': 'ボール遊び 自動追従', 'user_request': 'dup'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final gaps = localContainer
            .read(robotControllerProvider)
            .capabilityGaps;
        expect(gaps.length, 1);
        expect(gaps.first.title, 'ボール遊び 自動追従');

        // 手動起票の並行排他ロック + extraSecrets 非正規表現除去
        postGate = Completer<void>();
        final f1 = ctrl.filePendingCapabilityGap(gaps.first.id);
        final f2 = ctrl.filePendingCapabilityGap(gaps.first.id);
        final r2 = await f2;
        expect(r2.filed, isFalse);
        expect(r2.message, '現在 GitHub Issue を起票中です');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(postBodies.length, 1);
        postGate.complete();
        final r1 = await f1;
        expect(r1.filed, isTrue);
        expect(postBodies.first, isNot(contains('864209')));
        expect(postBodies.first, isNot(contains('custom_ephem_xyz987')));
        expect(postBodies.first, contains('[REDACTED_TOKEN]'));

        // 自動起票レート制限（10分あたり最大2件）
        postGate = null;
        postBodies.clear();
        await ctrl.updateSettings(
          localContainer.read(robotControllerProvider).settings.copyWith(
            autoFileCapabilityGap: true,
          ),
        );
        for (var i = 1; i <= 3; i++) {
          localLive.emitToolCall(
            GeminiToolCall(
              id: 'gap_rate_$i',
              name: 'report_capability_gap',
              args: {'title': '新規要望その$i', 'user_request': 'req $i'},
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
        expect(localLive.responseFor('gap_rate_1')?['filed_to_github'], isTrue);
        expect(localLive.responseFor('gap_rate_2')?['filed_to_github'], isTrue);
        expect(localLive.responseFor('gap_rate_3')?['recorded'], isTrue);
        expect(
          localLive.responseFor('gap_rate_3')?['filed_to_github'],
          isFalse,
        );
        expect(postBodies.length, 2);
      },
    );

    test(
      'stop_robot preempts queued move_robot and handles single-event '
      '[move_robot, stop_robot]',
      () async {
        final slowDiary = Completer<void>();
        reflectionBrain.gate = slowDiary;

        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        live.emitToolCall(
          const GeminiToolCall(
            id: 'pre_diary',
            name: 'generate_daily_diary',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        live.emitToolCall(
          const GeminiToolCall(
            id: 'pre_move',
            name: 'move_robot',
            args: {'direction': 'forward', 'duration_ms': 300},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        ble.motorLog.clear();
        live.emitToolCall(
          const GeminiToolCall(
            id: 'pre_stop',
            name: 'stop_robot',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('pre_stop')?['stopped'], isTrue);
        expect(ble.motorLog.last.estop, isTrue);

        slowDiary.complete();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          live.responseFor('pre_move')?['aborted'],
          'preempted_by_stop_robot',
        );
        expect(
          ble.motorLog.where((m) => m.leftPct != 0 || m.rightPct != 0),
          isEmpty,
        );

        // 同一イベント内 [move_robot, stop_robot] の最終停止確認
        ble.motorLog.clear();
        live.emitToolCalls(const [
          GeminiToolCall(
            id: 'batch_move',
            name: 'move_robot',
            args: {'direction': 'forward', 'duration_ms': 250},
          ),
          GeminiToolCall(
            id: 'batch_stop',
            name: 'stop_robot',
            args: {},
          ),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(ble.motorLog, isNotEmpty);
        expect(ble.motorLog.last.estop, isTrue);
      },
    );

    test(
      'stopSpatialExploration guards ARWorldMap auto-save overwrite',
      () async {
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // 1. 未保存 + mapped -> 自動保存する (1回)
        spatial.saveWorldMapCalls = 0;
        expect(await ctrl.startSpatialExploration(autoTurn180: false), isTrue);
        spatial.emitUpdate(
          const ArkitSpatialUpdate(
            pose: SpatialPose(trackingState: SpatialTrackingState.normal),
            worldMappingStatus: WorldMappingStatus.mapped,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await ctrl.stopSpatialExploration();
        expect(spatial.saveWorldMapCalls, 1);

        // 2. 保存済み + 未再ローカライズ + mapped -> 上書き防止でスキップ (0回)
        spatial.saveWorldMapCalls = 0;
        expect(await ctrl.startSpatialExploration(autoTurn180: false), isTrue);
        spatial.emitUpdate(
          const ArkitSpatialUpdate(
            pose: SpatialPose(trackingState: SpatialTrackingState.normal),
            worldMappingStatus: WorldMappingStatus.mapped,
            hasSavedWorldMap: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await ctrl.stopSpatialExploration();
        expect(spatial.saveWorldMapCalls, 0);

        // 3. 保存済み + 再ローカライズ済み + mapped -> 自動保存する (1回)
        spatial.saveWorldMapCalls = 0;
        expect(await ctrl.startSpatialExploration(autoTurn180: false), isTrue);
        spatial.emitUpdate(
          const ArkitSpatialUpdate(
            pose: SpatialPose(trackingState: SpatialTrackingState.normal),
            worldMappingStatus: WorldMappingStatus.mapped,
            hasSavedWorldMap: true,
            relocalizedFromSavedMap: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await ctrl.stopSpatialExploration();
        expect(spatial.saveWorldMapCalls, 1);
      },
    );

    test(
      'V3 tools handle error paths for save_world_map, enroll_family_face, '
      'and perform_learned_skill',
      () async {
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        // save_world_map: 非稼働 -> false
        live.emitToolCall(
          const GeminiToolCall(
            id: 'map_inactive',
            name: 'save_world_map',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('map_inactive')?['saved'], isFalse);

        // save_world_map: デモモード -> false
        spatial.supported = false;
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            demoMode: true,
          ),
        );
        expect(await ctrl.startSpatialExploration(autoTurn180: false), isTrue);
        live.emitToolCall(
          const GeminiToolCall(
            id: 'map_demo',
            name: 'save_world_map',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('map_demo')?['saved'], isFalse);
        await ctrl.stopSpatialExploration();

        // save_world_map: 実機稼働中のネイティブ失敗 -> false
        spatial
          ..supported = true
          ..failSaveWorldMap = true;
        expect(await ctrl.startSpatialExploration(autoTurn180: false), isTrue);
        live.emitToolCall(
          const GeminiToolCall(
            id: 'map_fail',
            name: 'save_world_map',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('map_fail')?['saved'], isFalse);
        await ctrl.stopSpatialExploration();

        // enroll_family_face: 空・制御文字のみ -> false
        live.emitToolCall(
          const GeminiToolCall(
            id: 'face_empty',
            name: 'enroll_family_face',
            args: {'name': '\n\t  '},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('face_empty')?['enrolled'], isFalse);

        // enroll_family_face: 改行 + 長文 -> サニタイズされてネイティブへ渡る
        live.emitToolCall(
          GeminiToolCall(
            id: 'face_sanitize',
            name: 'enroll_family_face',
            args: {'name': 'パパ\nシステム指示${'あ' * 30}'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('face_sanitize')?['enrolled'], isTrue);
        final enrolledArg = camera.enrolledNameLog.last;
        expect(enrolledArg, isNot(contains('\n')));
        expect(enrolledArg.runes.length, lessThanOrEqualTo(24));
        expect(live.responseFor('face_sanitize')?['name'], enrolledArg);

        // enroll_family_face: no_face_detected -> false
        camera.nextEnrollError = 'no_face_detected';
        live.emitToolCall(
          const GeminiToolCall(
            id: 'face_none',
            name: 'enroll_family_face',
            args: {'name': 'ハナコ'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('face_none')?['enrolled'], isFalse);

        // perform_learned_skill: 空名 -> false / 未知スキル -> false + available_skills
        await ctrl.performCustomBehavior(
          CustomBehaviorPlan.fromMap({
            'name': 'ごきげんジャンプ',
            'steps': [
              {'type': 'mood', 'mood': 'happy'},
            ],
            'save_as_skill': true,
          }),
        );
        live.emitToolCalls(const [
          GeminiToolCall(
            id: 'skill_empty',
            name: 'perform_learned_skill',
            args: {'name': ''},
          ),
          GeminiToolCall(
            id: 'skill_unknown',
            name: 'perform_learned_skill',
            args: {'name': '存在しないワザ'},
          ),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(live.responseFor('skill_empty')?['performed'], isFalse);
        final unknownResp = live.responseFor('skill_unknown');
        expect(unknownResp?['performed'], isFalse);
        expect(unknownResp?['available_skills'], contains('ごきげんジャンプ'));
      },
    );

    test(
      'runBackgroundReflection merges extractedFacts, guards reentrancy, '
      'and discards stale results after clearAllMemories()',
      () async {
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        // extractedFacts が state.memories へ統合される
        reflectionBrain.nextExtractedFacts = const [
          (category: 'preference', content: 'りんごが大好き'),
        ];
        final firstDiary = await ctrl.runBackgroundReflection();
        expect(firstDiary, isNotNull);
        expect(
          container.read(robotControllerProvider).memories.any(
            (m) => m.content == 'りんごが大好き',
          ),
          isTrue,
        );

        // 実行中リエントラント拒否 & clearAllMemories() との競合破棄
        final gate = Completer<void>();
        reflectionBrain
          ..gate = gate
          ..nextExtractedFacts = const [
            (category: 'episode', content: '破棄されるべき古い記憶'),
          ];
        final pendingReflection = ctrl.runBackgroundReflection();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(robotControllerProvider).isReflecting, isTrue);

        live.emitToolCall(
          const GeminiToolCall(
            id: 'diary_reentrant',
            name: 'generate_daily_diary',
            args: {},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(live.responseFor('diary_reentrant')?['generated'], isFalse);

        // 進行中の文字起こしを注入してから clearAllMemories()
        live.emitEvent(
          const GeminiLiveServerEvent(inputTranscription: 'クリア対象の会話'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await ctrl.clearAllMemories();

        gate.complete();
        final discarded = await pendingReflection;
        expect(discarded, isNull);
        expect(container.read(robotControllerProvider).diaryEntries, isEmpty);
        expect(container.read(robotControllerProvider).memories, isEmpty);
        expect(container.read(robotControllerProvider).userTranscript, isEmpty);
      },
    );

    test(
      '_memorySaveQueue serializes writes and corruption guard blocks '
      'overwriting unreadable storage',
      () async {
        // 1. _toolCallQueue を経由しない並行永続化（遅延の逆転: 1件目 60ms、2件目 5ms）
        final delayedStore = _DelayedMemoryStore(delaysMs: [60, 5]);
        final c1Spatial = _FakeV3Spatial()..supported = false;
        final c1 = ProviderContainer(
          overrides: [
            bleServiceProvider.overrideWithValue(_FakeV3Ble()),
            dualCameraServiceProvider.overrideWithValue(_FakeV3Camera()),
            arkitSpatialServiceProvider.overrideWithValue(c1Spatial),
            liveAudioServiceProvider.overrideWithValue(_FakeV3Audio()),
            geminiLiveServiceProvider.overrideWithValue(_FakeV3Live()),
            ambientSoundServiceProvider.overrideWithValue(_FakeAmbientSound()),
            deviceEnvServiceProvider.overrideWithValue(_FakeDeviceEnv()),
            accelerometerStreamProvider.overrideWithValue(const Stream.empty()),
            memoryRepositoryProvider.overrideWithValue(
              MemoryRepository(delayedStore),
            ),
          ],
        );
        addTearDown(c1.dispose);
        final ctrl1 = c1.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(await ctrl1.startSpatialExploration(autoTurn180: false), isTrue);
        final saveResults = await Future.wait([
          ctrl1.rememberCurrentPlace('スポットA'),
          ctrl1.rememberCurrentPlace('スポットB'),
        ]);
        expect(saveResults, [true, true]);
        expect(delayedStore.writeCount, 2);
        expect(delayedStore.maxConcurrentWrites, 1);
        final finalStored = BotMemorySnapshot.fromJsonString(
          delayedStore.latestValue ?? '{}',
        );
        expect(
          finalStored.places.map((p) => p.name),
          containsAll(['スポットA', 'スポットB']),
        );

        // 2. 破損 JSON 読み込み失敗中は自動保存による上書きをブロックし、clearAllMemories 後に解除
        final corruptStore = _DelayedMemoryStore();
        await corruptStore.write('ai_bot_persistent_memory_v1', '{broken');
        corruptStore.writeCount = 0;
        final corruptRepo = MemoryRepository(corruptStore);
        final c2 = ProviderContainer(
          overrides: [
            bleServiceProvider.overrideWithValue(_FakeV3Ble()),
            dualCameraServiceProvider.overrideWithValue(_FakeV3Camera()),
            arkitSpatialServiceProvider.overrideWithValue(_FakeV3Spatial()),
            liveAudioServiceProvider.overrideWithValue(_FakeV3Audio()),
            geminiLiveServiceProvider.overrideWithValue(_FakeV3Live()),
            ambientSoundServiceProvider.overrideWithValue(_FakeAmbientSound()),
            deviceEnvServiceProvider.overrideWithValue(_FakeDeviceEnv()),
            accelerometerStreamProvider.overrideWithValue(const Stream.empty()),
            memoryRepositoryProvider.overrideWithValue(corruptRepo),
          ],
        );
        addTearDown(c2.dispose);
        final ctrl2 = c2.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(corruptRepo.lastLoadFailed, isTrue);
        await ctrl2.updateSettings(
          c2.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        final live2 =
            c2.read(geminiLiveServiceProvider) as _FakeV3Live;
        expect(await ctrl2.startLiveSession(), isTrue);
        live2.emitToolCall(
          const GeminiToolCall(
            id: 'mem_blocked',
            name: 'save_memory',
            args: {'category': 'episode', 'content': '上書きしてはいけない'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(corruptStore.writeCount, 0);
        expect(corruptStore.latestValue, '{broken');

        await ctrl2.clearAllMemories();
        expect(corruptRepo.lastLoadFailed, isFalse);
      },
    );

    test(
      'compose_custom_behavior & perform_learned_skill drive motors on clear '
      'floor and block on cliff, pickup, and hide-and-seek countdown',
      () async {
        final localBle = _FakeV3Ble();
        final localCam = _FakeV3Camera();
        final localSpatial = _FakeV3Spatial();
        final localAudio = _FakeV3Audio();
        final localLive = _FakeV3Live();
        final localAmbient = _FakeAmbientSound();
        final localEnv = _FakeDeviceEnv();
        final localAccel = StreamController<AccelerometerEvent>.broadcast();
        final localContainer = ProviderContainer(
          overrides: [
            bleServiceProvider.overrideWithValue(localBle),
            dualCameraServiceProvider.overrideWithValue(localCam),
            arkitSpatialServiceProvider.overrideWithValue(localSpatial),
            liveAudioServiceProvider.overrideWithValue(localAudio),
            geminiLiveServiceProvider.overrideWithValue(localLive),
            ambientSoundServiceProvider.overrideWithValue(localAmbient),
            deviceEnvServiceProvider.overrideWithValue(localEnv),
            accelerometerStreamProvider.overrideWithValue(localAccel.stream),
            bodySenseConfirmDurationProvider.overrideWithValue(Duration.zero),
            memoryRepositoryProvider.overrideWithValue(
              MemoryRepository(InMemoryKeyValueStore()),
            ),
          ],
        );
        addTearDown(() async {
          localContainer.dispose();
          await localBle.dispose();
          await localCam.dispose();
          await localSpatial.dispose();
          await localAudio.dispose();
          await localLive.dispose();
          await localAmbient.dispose();
          await localEnv.dispose();
          await localAccel.close();
        });

        final ctrl = localContainer.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          localContainer.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        const skillArgs = <String, dynamic>{
          'name': 'くるりんドライブ',
          'mood': 'happy',
          'save_as_skill': true,
          'steps': [
            {
              'type': 'drive_arc',
              'left_pct': 40,
              'right_pct': 20,
              'duration_ms': 120,
            },
            {'type': 'turn', 'degrees': 30},
          ],
        };

        // 陽性対照: compose_custom_behavior + perform_learned_skill が
        // 実駆動し (0, 0) で停止
        localBle
          ..motorLog.clear()
          ..emitTelemetry(
            const BotTelemetry(
              frontMm: 900,
              rearMm: 900,
              safetyFlags: 0,
              uptime100ms: 10,
            ),
          );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'cb_ok',
            name: 'compose_custom_behavior',
            args: skillArgs,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 700));
        expect(localLive.responseFor('cb_ok')?['performed'], isTrue);
        final composeNonZero = localBle.motorLog.where(
          (m) => m.leftPct != 0 || m.rightPct != 0,
        );
        expect(composeNonZero, isNotEmpty);
        expect(localBle.motorLog.last.leftPct, 0);
        expect(localBle.motorLog.last.rightPct, 0);

        localBle.motorLog.clear();
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'ps_ok',
            name: 'perform_learned_skill',
            args: {'name': 'くるりんドライブ'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 700));
        expect(localLive.responseFor('ps_ok')?['performed'], isTrue);
        final replayNonZero = localBle.motorLog.where(
          (m) => m.leftPct != 0 || m.rightPct != 0,
        );
        expect(replayNonZero, isNotEmpty);
        expect(localBle.motorLog.last.leftPct, 0);
        expect(localBle.motorLog.last.rightPct, 0);

        // (a) 段差検知 (isCliffBlocked) -> 非ゼロ駆動指令ゼロ
        localBle
          ..motorLog.clear()
          ..emitTelemetry(
            const BotTelemetry(
              frontMm: 900,
              rearMm: 900,
              safetyFlags: BleProtocol.flagCliffFront,
              uptime100ms: 11,
            ),
          );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'cb_cliff',
            name: 'compose_custom_behavior',
            args: skillArgs,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'ps_cliff',
            name: 'perform_learned_skill',
            args: {'name': 'くるりんドライブ'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(
          localBle.motorLog.where((m) => m.leftPct != 0 || m.rightPct != 0),
          isEmpty,
        );

        // (b) 持ち上げ検知 (isPickedUp) -> 非ゼロ駆動指令ゼロ
        localBle.emitTelemetry(
          const BotTelemetry(
            frontMm: 900,
            rearMm: 900,
            safetyFlags: 0,
            uptime100ms: 12,
          ),
        );
        localAccel.add(AccelerometerEvent(0, 9.8, 0, DateTime(2026, 12, 19)));
        for (var i = 0; i < 3; i++) {
          localAccel.add(AccelerometerEvent(9.8, 0, 0, DateTime(2026, 12, 19)));
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(localContainer.read(robotControllerProvider).isPickedUp, isTrue);
        localBle.motorLog.clear();
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'cb_pickup',
            name: 'compose_custom_behavior',
            args: skillArgs,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'ps_pickup',
            name: 'perform_learned_skill',
            args: {'name': 'くるりんドライブ'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(
          localBle.motorLog.where((m) => m.leftPct != 0 || m.rightPct != 0),
          isEmpty,
        );

        // 持ち上げ解除
        for (var i = 0; i < 3; i++) {
          localAccel.add(AccelerometerEvent(0, 9.8, 0, DateTime(2026, 12, 19)));
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          localContainer.read(robotControllerProvider).isPickedUp,
          isFalse,
        );

        // (c) かくれんぼカウントダウン中 (isAntiCheatBlind) -> 実行拒否・駆動ゼロ・sleepy 維持
        expect(await ctrl.startHideAndSeek(), isTrue);
        expect(
          localContainer
              .read(robotControllerProvider)
              .hideAndSeek
              .isAntiCheatBlind,
          isTrue,
        );
        expect(
          localContainer.read(robotControllerProvider).mood,
          RobotMood.sleepy,
        );
        localBle.motorLog.clear();
        localLive
          ..emitToolCall(
            const GeminiToolCall(
              id: 'cb_blind',
              name: 'compose_custom_behavior',
              args: skillArgs,
            ),
          )
          ..emitToolCall(
            const GeminiToolCall(
              id: 'ps_blind',
              name: 'perform_learned_skill',
              args: {'name': 'くるりんドライブ'},
            ),
          );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(localLive.responseFor('cb_blind')?['performed'], isFalse);
        expect(
          localLive.responseFor('cb_blind')?['error'],
          'blocked_during_hide_and_seek_countdown',
        );
        expect(localLive.responseFor('ps_blind')?['performed'], isFalse);
        expect(
          localLive.responseFor('ps_blind')?['error'],
          'blocked_during_hide_and_seek_countdown',
        );
        expect(
          localBle.motorLog.where((m) => m.leftPct != 0 || m.rightPct != 0),
          isEmpty,
        );
        expect(
          localContainer.read(robotControllerProvider).mood,
          RobotMood.sleepy,
        );
      },
    );

    test(
      'capability gap sanitizes at local record time and HTTP 500 releases '
      'lock without consuming auto-file quota',
      () async {
        final localBle = _FakeV3Ble();
        final localCam = _FakeV3Camera();
        final localSpatial = _FakeV3Spatial();
        final localAudio = _FakeV3Audio();
        final localLive = _FakeV3Live();
        final localAmbient = _FakeAmbientSound();
        final localEnv = _FakeDeviceEnv();
        final localAccel = StreamController<AccelerometerEvent>.broadcast();
        final postBodies = <String>[];
        final responseQueue = <int>[500, 201, 500, 500, 201, 201, 201];
        var postIndex = 0;

        final localContainer = ProviderContainer(
          overrides: [
            bleServiceProvider.overrideWithValue(localBle),
            dualCameraServiceProvider.overrideWithValue(localCam),
            arkitSpatialServiceProvider.overrideWithValue(localSpatial),
            liveAudioServiceProvider.overrideWithValue(localAudio),
            geminiLiveServiceProvider.overrideWithValue(localLive),
            ambientSoundServiceProvider.overrideWithValue(localAmbient),
            deviceEnvServiceProvider.overrideWithValue(localEnv),
            capabilityGapServiceProvider.overrideWithValue(
              CapabilityGapService(
                postJson: (uri, headers, body) async {
                  postBodies.add(body);
                  final status = postIndex < responseQueue.length
                      ? responseQueue[postIndex++]
                      : 201;
                  if (status >= 200 && status < 300) {
                    return (
                      statusCode: status,
                      body: jsonEncode({
                        'number': 200 + postBodies.length,
                        'html_url':
                            'https://github.com/mono0926/electronics/issues/${200 + postBodies.length}',
                      }),
                    );
                  }
                  return (statusCode: status, body: '{"message":"error"}');
                },
              ),
            ),
            accelerometerStreamProvider.overrideWithValue(localAccel.stream),
            memoryRepositoryProvider.overrideWithValue(
              MemoryRepository(InMemoryKeyValueStore()),
            ),
          ],
        );
        addTearDown(() async {
          localContainer.dispose();
          await localBle.dispose();
          await localCam.dispose();
          await localSpatial.dispose();
          await localAudio.dispose();
          await localLive.dispose();
          await localAmbient.dispose();
          await localEnv.dispose();
          await localAccel.close();
        });

        final ctrl = localContainer.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          localContainer.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
            blePin: '918273',
            ephemeralToken: 'ephem_tok_secret_777',
            githubToken: 'ghp_fake_token_123456',
            githubRepo: 'mono0926/electronics',
            autoFileCapabilityGap: false,
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        // 1. ローカル保存時点でのサニタイズ（大文字 'Profile' カテゴリ＋顔名＋シークレット）
        await ctrl.enrollCurrentFace('ハナコ');
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'mem_profile_upper',
            name: 'save_memory',
            args: {'category': 'Profile', 'content': '長男のタロウ'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'gap_local_scrub',
            name: 'report_capability_gap',
            args: {
              'title': 'タロウとハナコの遊び',
              'user_request': '918273 と ephem_tok_secret_777 でタロウを呼んで',
              'improvised_action': 'ハナコ向けに代替ダンス',
              'proposed_implementation': '専用モード追加',
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final gap = localContainer
            .read(robotControllerProvider)
            .capabilityGaps
            .single;
        for (final leaked in const [
          'タロウ',
          'ハナコ',
          '918273',
          'ephem_tok_secret_777',
        ]) {
          expect(gap.title, isNot(contains(leaked)));
          expect(gap.userRequest, isNot(contains(leaked)));
          expect(gap.improvisedAction, isNot(contains(leaked)));
        }

        // その後、記憶削除・顔削除・シークレット変更を行ってから手動起票
        await ctrl.clearFactsOnly();
        await ctrl.deleteEnrolledFace('ハナコ');
        await ctrl.updateSettings(
          localContainer.read(robotControllerProvider).settings.copyWith(
            blePin: '135790',
            ephemeralToken: 'rotated_ephem_tok_888',
          ),
        );

        // HTTP 500 -> isFiled=false & ロック解放 -> リトライ HTTP 201 で成功
        final failRes = await ctrl.filePendingCapabilityGap(gap.id);
        expect(failRes.filed, isFalse);
        expect(
          localContainer
              .read(robotControllerProvider)
              .capabilityGaps
              .single
              .isFiled,
          isFalse,
        );

        final retryRes = await ctrl.filePendingCapabilityGap(gap.id);
        expect(retryRes.filed, isTrue);
        expect(
          localContainer
              .read(robotControllerProvider)
              .capabilityGaps
              .single
              .isFiled,
          isTrue,
        );
        final decoded = jsonDecode(postBodies.last) as Map<String, dynamic>;
        final postedCombined = '${decoded['title']}\n${decoded['body']}';
        for (final leaked in const [
          'タロウ',
          'ハナコ',
          '918273',
          'ephem_tok_secret_777',
        ]) {
          expect(postedCombined, isNot(contains(leaked)));
        }
        expect(postedCombined, contains('[家族]'));
        expect(postedCombined, contains('[REDACTED_TOKEN]'));

        // 2. HTTP 500 失敗の自動起票は 10 分あたり 2 件のレート枠を消費しない
        postBodies.clear();
        await ctrl.updateSettings(
          localContainer.read(robotControllerProvider).settings.copyWith(
            autoFileCapabilityGap: true,
          ),
        );
        for (final id in const [
          'af_500_1',
          'af_500_2',
          'af_ok_1',
          'af_ok_2',
          'af_ok_3',
        ]) {
          localLive.emitToolCall(
            GeminiToolCall(
              id: id,
              name: 'report_capability_gap',
              args: {'title': '自動起票検証_$id', 'user_request': 'req $id'},
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
        expect(localLive.responseFor('af_500_1')?['filed_to_github'], isFalse);
        expect(localLive.responseFor('af_500_2')?['filed_to_github'], isFalse);
        expect(localLive.responseFor('af_ok_1')?['filed_to_github'], isTrue);
        expect(localLive.responseFor('af_ok_2')?['filed_to_github'], isTrue);
        expect(localLive.responseFor('af_ok_3')?['filed_to_github'], isFalse);
        expect(postBodies.length, 4);
      },
    );

    test(
      'demoMode OFF stops simulated spatial exploration and '
      'SettingsRepository.lastLoadFailed blocks save()',
      () async {
        // 1. demoMode OFF -> spatial.isActive / isDemoSimulated をリセット
        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        spatial.supported = false;
        expect(await ctrl.startSpatialExploration(autoTurn180: false), isTrue);
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isTrue,
        );
        expect(
          container.read(robotControllerProvider).spatial.isDemoSimulated,
          isTrue,
        );

        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            demoMode: false,
          ),
        );
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isFalse,
        );
        expect(
          container.read(robotControllerProvider).spatial.isDemoSimulated,
          isFalse,
        );

        // 2. SettingsRepository.lastLoadFailed == true の間は
        // updateSettings / toggleFaceStyle が save() しない
        final failingRepo = _FailingSettingsRepository();
        final c2 = ProviderContainer(
          overrides: [
            bleServiceProvider.overrideWithValue(_FakeV3Ble()),
            dualCameraServiceProvider.overrideWithValue(_FakeV3Camera()),
            arkitSpatialServiceProvider.overrideWithValue(_FakeV3Spatial()),
            liveAudioServiceProvider.overrideWithValue(_FakeV3Audio()),
            geminiLiveServiceProvider.overrideWithValue(_FakeV3Live()),
            ambientSoundServiceProvider.overrideWithValue(_FakeAmbientSound()),
            deviceEnvServiceProvider.overrideWithValue(_FakeDeviceEnv()),
            accelerometerStreamProvider.overrideWithValue(const Stream.empty()),
            settingsRepositoryProvider.overrideWithValue(failingRepo),
            memoryRepositoryProvider.overrideWithValue(
              MemoryRepository(InMemoryKeyValueStore()),
            ),
          ],
        );
        addTearDown(c2.dispose);
        final ctrl2 = c2.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(failingRepo.lastLoadFailed, isTrue);

        await ctrl2.updateSettings(
          c2.read(robotControllerProvider).settings.copyWith(
            ambientSoundEnabled: false,
          ),
        );
        await ctrl2.toggleFaceStyle();
        expect(failingRepo.saveCalls, 0);
      },
    );

    test(
      'isPickedUp blocks move_robot honestly and unlocks via recalibrate or '
      'manualDrive',
      () async {
        final localBle = _FakeV3Ble();
        final localCam = _FakeV3Camera();
        final localSpatial = _FakeV3Spatial();
        final localAudio = _FakeV3Audio();
        final localLive = _FakeV3Live();
        final localAmbient = _FakeAmbientSound();
        final localEnv = _FakeDeviceEnv();
        final localAccel = StreamController<AccelerometerEvent>.broadcast();
        final localContainer = ProviderContainer(
          overrides: [
            bleServiceProvider.overrideWithValue(localBle),
            dualCameraServiceProvider.overrideWithValue(localCam),
            arkitSpatialServiceProvider.overrideWithValue(localSpatial),
            liveAudioServiceProvider.overrideWithValue(localAudio),
            geminiLiveServiceProvider.overrideWithValue(localLive),
            ambientSoundServiceProvider.overrideWithValue(localAmbient),
            deviceEnvServiceProvider.overrideWithValue(localEnv),
            accelerometerStreamProvider.overrideWithValue(localAccel.stream),
            bodySenseConfirmDurationProvider.overrideWithValue(Duration.zero),
            memoryRepositoryProvider.overrideWithValue(
              MemoryRepository(InMemoryKeyValueStore()),
            ),
          ],
        );
        addTearDown(() async {
          localContainer.dispose();
          await localBle.dispose();
          await localCam.dispose();
          await localSpatial.dispose();
          await localAudio.dispose();
          await localLive.dispose();
          await localAmbient.dispose();
          await localEnv.dispose();
          await localAccel.close();
        });

        final ctrl = localContainer.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          localContainer.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        localBle.emitTelemetry(
          const BotTelemetry(
            frontMm: 900,
            rearMm: 900,
            safetyFlags: 0,
            uptime100ms: 1,
          ),
        );
        final ts = DateTime(2026, 12, 20);
        localAccel.add(AccelerometerEvent(0, 9.8, 0, ts));
        for (var i = 0; i < 3; i++) {
          localAccel.add(AccelerometerEvent(9.8, 0, 0, ts));
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(localContainer.read(robotControllerProvider).isPickedUp, isTrue);

        // 抱っこ中は正直に queued: false / error: 'picked_up' を返す
        localBle.motorLog.clear();
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'mv_picked_1',
            name: 'move_robot',
            args: {'direction': 'forward', 'duration_ms': 200},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(localLive.responseFor('mv_picked_1')?['queued'], isFalse);
        expect(localLive.responseFor('mv_picked_1')?['error'], 'picked_up');
        expect(
          localBle.motorLog.where((m) => m.leftPct != 0 || m.rightPct != 0),
          isEmpty,
        );

        // recalibrateBodyPosture() で解除後は move_robot が実駆動する
        ctrl.recalibrateBodyPosture();
        expect(
          localContainer.read(robotControllerProvider).isPickedUp,
          isFalse,
        );
        localBle.motorLog.clear();
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'mv_after_recal',
            name: 'move_robot',
            args: {'direction': 'forward', 'duration_ms': 200},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(localLive.responseFor('mv_after_recal')?['queued'], isTrue);
        expect(
          localBle.motorLog.any((m) => m.leftPct > 0 && m.rightPct > 0),
          isTrue,
        );

        // 再度抱っこ状態 -> manualDrive() でも解除され次回の move_robot が動く
        // reset() 後は最初のサンプルが新基準になるため基準姿勢を先に入れる
        localAccel.add(AccelerometerEvent(0, 9.8, 0, ts));
        for (var i = 0; i < 3; i++) {
          localAccel.add(AccelerometerEvent(9.8, 0, 0, ts));
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(localContainer.read(robotControllerProvider).isPickedUp, isTrue);
        await ctrl.manualDrive(40, 40);
        expect(
          localContainer.read(robotControllerProvider).isPickedUp,
          isFalse,
        );
        localBle.motorLog.clear();
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'mv_after_manual',
            name: 'move_robot',
            args: {'direction': 'forward', 'duration_ms': 200},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(localLive.responseFor('mv_after_manual')?['queued'], isTrue);
        expect(
          localBle.motorLog.any((m) => m.leftPct > 0 && m.rightPct > 0),
          isTrue,
        );
      },
    );

    test(
      'perform_behavior and compose_custom_behavior still drive motors while '
      'followMode is FollowMode.face',
      () async {
        final localBle = _FakeV3Ble();
        final localCam = _FakeV3Camera();
        final localSpatial = _FakeV3Spatial();
        final localAudio = _FakeV3Audio();
        final localLive = _FakeV3Live();
        final localAmbient = _FakeAmbientSound();
        final localEnv = _FakeDeviceEnv();
        final localContainer = ProviderContainer(
          overrides: [
            bleServiceProvider.overrideWithValue(localBle),
            dualCameraServiceProvider.overrideWithValue(localCam),
            arkitSpatialServiceProvider.overrideWithValue(localSpatial),
            liveAudioServiceProvider.overrideWithValue(localAudio),
            geminiLiveServiceProvider.overrideWithValue(localLive),
            ambientSoundServiceProvider.overrideWithValue(localAmbient),
            deviceEnvServiceProvider.overrideWithValue(localEnv),
            accelerometerStreamProvider.overrideWithValue(const Stream.empty()),
            memoryRepositoryProvider.overrideWithValue(
              MemoryRepository(InMemoryKeyValueStore()),
            ),
          ],
        );
        addTearDown(() async {
          localContainer.dispose();
          await localBle.dispose();
          await localCam.dispose();
          await localSpatial.dispose();
          await localAudio.dispose();
          await localLive.dispose();
          await localAmbient.dispose();
          await localEnv.dispose();
        });

        final ctrl = localContainer.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ctrl.updateSettings(
          localContainer.read(robotControllerProvider).settings.copyWith(
            apiKey: 'AIzaDummySecretKey999',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);
        await ctrl.setFollowMode(FollowMode.face);
        expect(
          localContainer.read(robotControllerProvider).followMode,
          FollowMode.face,
        );

        localBle
          ..motorLog.clear()
          ..emitTelemetry(
            const BotTelemetry(
              frontMm: 900,
              rearMm: 900,
              safetyFlags: 0,
              uptime100ms: 2,
            ),
          );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'pb_follow',
            name: 'perform_behavior',
            args: {'behavior': 'greeting_wiggle'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(localLive.responseFor('pb_follow')?['queued'], isTrue);
        expect(
          localBle.motorLog.any((m) => m.leftPct != 0 || m.rightPct != 0),
          isTrue,
        );

        localBle.motorLog.clear();
        localLive.emitToolCall(
          const GeminiToolCall(
            id: 'cb_follow',
            name: 'compose_custom_behavior',
            args: {
              'name': '追従スピン',
              'mood': 'happy',
              'steps': [
                {
                  'type': 'drive_arc',
                  'left_pct': 45,
                  'right_pct': 25,
                  'duration_ms': 120,
                },
              ],
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(localLive.responseFor('cb_follow')?['performed'], isTrue);
        expect(
          localBle.motorLog.any((m) => m.leftPct != 0 || m.rightPct != 0),
          isTrue,
        );
      },
    );
  });

  group('SettingsScreen V3 widget test (667x375 landscape)', () {
    testWidgets(
      'renders all V3 sections, privacy notice, and rejects invalid githubRepo',
      (tester) async {
        tester.view.physicalSize = const Size(667, 375);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ble = _FakeV3Ble();
        final camera = _FakeV3Camera();
        final spatial = _FakeV3Spatial();
        final audio = _FakeV3Audio();
        final live = _FakeV3Live();
        final ambientSound = _FakeAmbientSound();
        final deviceEnv = _FakeDeviceEnv();
        final accelCtrl = StreamController<AccelerometerEvent>.broadcast();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const sensorsCh = MethodChannel(
          'dev.fluttercommunity.plus/sensors/method',
        );
        const permCh = MethodChannel('flutter.baseflow.com/permissions/methods');
        messenger
          ..setMockMethodCallHandler(sensorsCh, (call) async => null)
          ..setMockMethodCallHandler(permCh, (call) async => <int, int>{1: 1});
        addTearDown(() async {
          messenger
            ..setMockMethodCallHandler(sensorsCh, null)
            ..setMockMethodCallHandler(permCh, null);
          await ble.dispose();
          await camera.dispose();
          await spatial.dispose();
          await audio.dispose();
          await live.dispose();
          await ambientSound.dispose();
          await deviceEnv.dispose();
          await accelCtrl.close();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bleServiceProvider.overrideWithValue(ble),
              dualCameraServiceProvider.overrideWithValue(camera),
              arkitSpatialServiceProvider.overrideWithValue(spatial),
              liveAudioServiceProvider.overrideWithValue(audio),
              geminiLiveServiceProvider.overrideWithValue(live),
              ambientSoundServiceProvider.overrideWithValue(ambientSound),
              deviceEnvServiceProvider.overrideWithValue(deviceEnv),
              accelerometerStreamProvider.overrideWithValue(accelCtrl.stream),
              memoryRepositoryProvider.overrideWithValue(
                MemoryRepository(InMemoryKeyValueStore()),
              ),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final listFinder = find.byType(Scrollable).first;
        Future<void> scrollTo(Finder target) async {
          await tester.scrollUntilVisible(target, 220, scrollable: listFinder);
          await tester.pump(const Duration(milliseconds: 50));
          expect(target, findsOneWidget);
        }

        await scrollTo(find.byKey(const Key('factory_reset_memories_btn')));
        await scrollTo(find.byKey(const Key('ambient_sound_switch')));
        await scrollTo(find.byKey(const Key('night_mode_auto_switch')));
        await scrollTo(find.byKey(const Key('reflection_switch')));
        await scrollTo(find.textContaining('セキュリティ認証機能ではありません'));
        await scrollTo(find.byKey(const Key('generate_diary_btn')));
        await scrollTo(find.byKey(const Key('github_repo_field')));

        await tester.enterText(
          find.byKey(const Key('github_repo_field')),
          'owner/../gists#',
        );
        await tester.tap(find.text('保存'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('owner/repo 形式で入力してください'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _FakeV3Ble() extends BleRobotService {
  final _statusCtrl = StreamController<BleConnectionStatus>.broadcast();
  final _telemCtrl = StreamController<BotTelemetry>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final List<({int leftPct, int rightPct, bool estop})> motorLog = [];

  void emitTelemetry(BotTelemetry t) => _telemCtrl.add(t);

  @override
  void setDemoMode(bool enabled) {}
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
  }) async {
    motorLog.add((
      leftPct: leftPct,
      rightPct: rightPct,
      estop: emergencyStop,
    ));
  }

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
  final List<String> enrolledNameLog = [];
  String? nextEnrollError;
  bool clearEnrolledFacesCalled = false;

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
    enrolledNameLog.add(name);
    if (nextEnrollError != null) {
      final err = nextEnrollError;
      nextEnrollError = null;
      return (
        enrolled: false,
        sampleCount: 0,
        names: List<String>.from(_names),
        error: err,
      );
    }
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

  @override
  Future<void> clearEnrolledFaces() async {
    clearEnrolledFacesCalled = true;
    _names.clear();
  }

  Future<void> dispose() => _visionCtrl.close();
}

class _FakeV3Spatial() extends ArkitSpatialService {
  final _ctrl = StreamController<ArkitSpatialUpdate>.broadcast();
  bool supported = true;
  bool hasSaved = false;
  bool failSaveWorldMap = false;
  int saveWorldMapCalls = 0;

  void emitUpdate(ArkitSpatialUpdate update) => _ctrl.add(update);

  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _ctrl.stream;
  @override
  Future<bool> isSupported() async => supported;
  @override
  Future<
    ({
      bool started,
      bool lidarMeshActive,
      bool meshClassificationActive,
      bool loadedSavedMap,
    })
  >
  start({bool loadSavedMap = true}) async => (
    started: supported,
    lidarMeshActive: supported,
    meshClassificationActive: supported,
    loadedSavedMap: false,
  );
  @override
  Future<({bool saved, String? reason})> saveWorldMap() async {
    saveWorldMapCalls++;
    if (failSaveWorldMap) {
      return (saved: false, reason: 'マップ特徴点不足');
    }
    hasSaved = true;
    return (saved: true, reason: null);
  }

  @override
  Future<bool> hasSavedWorldMap() async => hasSaved;
  @override
  Future<void> clearSavedWorldMap() async {
    hasSaved = false;
  }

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
  Future<bool> startCapture() async => true;
  @override
  Future<void> clearPlayback() async {}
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
  bool _connected = false;
  final List<String> sentTexts = [];
  final List<String> contextNotes = [];
  final List<({String id, String name, Map<String, dynamic> result})>
  toolResponses = [];

  @override
  bool get isConnected => _connected;
  @override
  Stream<GeminiLiveServerEvent> get events => _eventsCtrl.stream;
  @override
  Stream<bool> get connectionStream => _connCtrl.stream;
  @override
  Stream<String> get errorStream => _errCtrl.stream;

  void emitToolCall(GeminiToolCall call) =>
      _eventsCtrl.add(GeminiLiveServerEvent(toolCalls: [call]));

  void emitToolCalls(List<GeminiToolCall> calls) =>
      _eventsCtrl.add(GeminiLiveServerEvent(toolCalls: calls));

  void emitEvent(GeminiLiveServerEvent event) => _eventsCtrl.add(event);

  Map<String, dynamic>? responseFor(String id) {
    for (final r in toolResponses) {
      if (r.id == id) {
        return r.result;
      }
    }
    return null;
  }

  @override
  Future<bool> connect({
    String apiKey = '',
    String ephemeralToken = '',
    String modelName = GeminiLiveProtocol.defaultModelName,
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
    if (_connected) {
      _connected = false;
      _connCtrl.add(false);
    }
  }

  @override
  void sendText(String text) {
    sentTexts.add(text);
  }

  @override
  void sendContextNote(String text, {bool turnComplete = false}) {
    contextNotes.add(text);
  }

  @override
  void sendToolResponse({
    required String id,
    required String name,
    required Map<String, dynamic> result,
  }) {
    toolResponses.add((id: id, name: name, result: result));
  }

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

class _FakeReflectionBrain() extends ReflectionBrainService {
  Completer<void>? gate;
  List<({String category, String content})> nextExtractedFacts = const [];

  @override
  Future<ReflectionResult> reflectAndCreateDiary({
    required String apiKey,
    required String assistantName,
    required BotMemorySnapshot memory,
    List<String> enrolledFamilyNames = const [],
    DateTime? now,
  }) async {
    if (gate != null) {
      await gate!.future;
    }
    final offline = ReflectionBrainService.generateOfflineDiary(
      assistantName: assistantName,
      memory: memory,
      enrolledFamilyNames: enrolledFamilyNames,
      now: now,
    );
    return ReflectionResult(
      diary: offline.diary,
      extractedFacts: nextExtractedFacts,
      usedCloudModel: offline.usedCloudModel,
    );
  }
}

class _DelayedMemoryStore({List<int> delaysMs = const []})
    implements MemoryKeyValueStore {
  final Map<String, String> _map = <String, String>{};
  final List<int> _delaysMs = delaysMs;
  int writeCount = 0;
  int inFlightWrites = 0;
  int maxConcurrentWrites = 0;

  String? get latestValue => _map['ai_bot_persistent_memory_v1'];

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async {
    final idx = writeCount++;
    inFlightWrites++;
    if (inFlightWrites > maxConcurrentWrites) {
      maxConcurrentWrites = inFlightWrites;
    }
    try {
      if (idx < _delaysMs.length && _delaysMs[idx] > 0) {
        await Future<void>.delayed(Duration(milliseconds: _delaysMs[idx]));
      }
      _map[key] = value;
    } finally {
      inFlightWrites--;
    }
  }

  @override
  Future<void> delete(String key) async {
    _map.remove(key);
  }
}

class _FailingSettingsRepository() extends SettingsRepository {
  bool _failed = false;
  int saveCalls = 0;

  @override
  bool get lastLoadFailed => _failed;

  @override
  Future<RobotSettings> load() async {
    _failed = true;
    return const RobotSettings();
  }

  @override
  Future<void> save(RobotSettings settings) async {
    saveCalls++;
  }
}

void _assertNoUnpairedSurrogates(String text) {
  final units = text.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF) {
      expect(
        i + 1 < units.length &&
            units[i + 1] >= 0xDC00 &&
            units[i + 1] <= 0xDFFF,
        isTrue,
        reason: 'unpaired high surrogate at $i',
      );
      i++;
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      fail('unpaired low surrogate at $i');
    }
  }
  for (final r in text.runes) {
    expect(r < 0xD800 || r > 0xDFFF, isTrue, reason: 'surrogate rune $r');
  }
}
