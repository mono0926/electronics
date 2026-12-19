import 'dart:async';
import 'dart:math' as math;

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/arkit_spatial_service.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/data/dual_camera_service.dart';
import 'package:ai_bot_app/data/gemini_live_protocol.dart';
import 'package:ai_bot_app/data/gemini_live_service.dart';
import 'package:ai_bot_app/data/live_audio_service.dart';
import 'package:ai_bot_app/data/memory_repository.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/body_sense.dart';
import 'package:ai_bot_app/domain/bot_memory.dart';
import 'package:ai_bot_app/domain/choreography.dart';
import 'package:ai_bot_app/domain/hide_and_seek.dart';
import 'package:ai_bot_app/domain/play_activity.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:ai_bot_app/domain/thermal_policy.dart';
import 'package:ai_bot_app/main.dart';
import 'package:ai_bot_app/ui/screens/settings_screen.dart';
import 'package:ai_bot_app/ui/widgets/ambient_aura_overlay.dart';
import 'package:ai_bot_app/ui/widgets/play_activity_overlay.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

Future<void> _waitUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 3),
  Duration pollInterval = const Duration(milliseconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(pollInterval);
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('PlayActivity domain tests', () {
    test('judges rock-paper-scissors outcomes and maps hand gestures', () {
      expect(RpsHand.fromHandGesture(HandGesture.fist), RpsHand.rock);
      expect(RpsHand.fromHandGesture(HandGesture.peace), RpsHand.scissors);
      expect(RpsHand.fromHandGesture(HandGesture.openPalm), RpsHand.paper);
      expect(RpsHand.fromHandGesture(HandGesture.wave), isNull);

      expect(RpsHand.scissors.judgePlayerOutcome(RpsHand.rock), 1);
      expect(RpsHand.paper.judgePlayerOutcome(RpsHand.rock), -1);
      expect(RpsHand.rock.judgePlayerOutcome(RpsHand.rock), 0);
      expect(PlayActivityType.parse('rock_paper_scissors'),
          PlayActivityType.rockPaperScissors);
      expect(PlayActivityType.parse('red_light_green_light'),
          PlayActivityType.redLightGreenLight);
      expect(PlayActivityType.parse('show_and_tell'),
          PlayActivityType.showAndTell);
      expect(PlayActivityType.parse('dance_party'),
          PlayActivityType.danceParty);
    });

    test('detects stillness violations after reference frame', () {
      final detector = StillnessMotionDetector();
      expect(
        detector.evaluateSample(visible: true, cx: 0.5, cy: 0.5, size: 0.2),
        isFalse,
      );
      expect(
        detector.evaluateSample(visible: true, cx: 0.51, cy: 0.5, size: 0.2),
        isFalse,
      );
      expect(
        detector.evaluateSample(visible: true, cx: 0.65, cy: 0.5, size: 0.2),
        isFalse,
      );
      expect(
        detector.evaluateSample(visible: true, cx: 0.66, cy: 0.5, size: 0.2),
        isTrue,
      );
    });
  });

  group('RobotController 2.0 integration tests', () {
    late _FakePlayBleService fakeBle;
    late _FakePlayCameraService fakeCamera;
    late _FakePlaySpatialService fakeSpatial;
    late _FakePlayAudioService fakeAudio;
    late _FakePlayLiveService fakeLive;
    late StreamController<AccelerometerEvent> accelCtrl;
    late MemoryRepository memRepo;
    late ProviderContainer container;

    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      const sensorsChannel = MethodChannel(
        'dev.fluttercommunity.plus/sensors/method',
      );
      const permChannel = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        sensorsChannel,
        (call) async => null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        permChannel,
        (call) async => <int, int>{7: 1},
      );

      fakeBle = _FakePlayBleService();
      fakeCamera = _FakePlayCameraService();
      fakeSpatial = _FakePlaySpatialService();
      fakeAudio = _FakePlayAudioService();
      fakeLive = _FakePlayLiveService();
      accelCtrl = StreamController<AccelerometerEvent>.broadcast();
      memRepo = MemoryRepository(InMemoryKeyValueStore());

      container = ProviderContainer(
        overrides: [
          bleServiceProvider.overrideWithValue(fakeBle),
          dualCameraServiceProvider.overrideWithValue(fakeCamera),
          arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
          liveAudioServiceProvider.overrideWithValue(fakeAudio),
          geminiLiveServiceProvider.overrideWithValue(fakeLive),
          memoryRepositoryProvider.overrideWithValue(memRepo),
          accelerometerStreamProvider.overrideWithValue(accelCtrl.stream),
          bodySenseConfirmDurationProvider.overrideWithValue(Duration.zero),
          rpsCooldownDurationProvider.overrideWithValue(
            const Duration(milliseconds: 40),
          ),
          playRandomProvider.overrideWithValue(_SequencedRandom([0, 1, 2])),
          relocalizeTimeoutProvider.overrideWithValue(
            const Duration(milliseconds: 120),
          ),
          hideAndSeekTickDurationProvider.overrideWithValue(
            const Duration(milliseconds: 20),
          ),
          lifeTickDurationProvider.overrideWithValue(
            const Duration(milliseconds: 60),
          ),
        ],
      );
    });

    tearDown(() async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/sensors/method'),
          null,
        )
        ..setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          null,
        );
      await accelCtrl.close();
      await fakeCamera.dispose();
      await fakeSpatial.dispose();
      await fakeAudio.dispose();
      await fakeLive.dispose();
      container.dispose();
    });

    test('triggers expressive behavior, sound effects, and IMU pickup safety',
        () async {
      container.read(robotControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final ctrl = container.read(robotControllerProvider.notifier);

      await ctrl.performBehavior(ExpressiveBehavior.nodYes);
      expect(fakeAudio.playedEffects, contains('gesture_ack'));
      expect(
        container.read(robotControllerProvider).activeThought?.text,
        contains('うんうん'),
      );

      // かくれんぼカウントダウン（ズル防止中）に持ち上げても安全にモード解除＆非常停止する
      expect(await ctrl.startHideAndSeek(countdownSec: 8), isTrue);
      expect(
        container.read(robotControllerProvider).hideAndSeek.isAntiCheatBlind,
        isTrue,
      );
      fakeBle.motorLog.clear();

      // まず基準姿勢（直立 ≈1g）をキャリブレーションしてから、45° 傾き 3 回で持ち上げ検知
      accelCtrl.add(AccelerometerEvent(0, 9.8, 0, DateTime.now()));
      await Future<void>.delayed(Duration.zero);
      for (var i = 0; i < 3; i++) {
        accelCtrl.add(AccelerometerEvent(7, 7, 0, DateTime.now()));
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(robotControllerProvider).isPickedUp, isTrue);
      expect(
        container.read(robotControllerProvider).hideAndSeek.isActive,
        isFalse,
      );
      expect(
        container.read(robotControllerProvider).hideAndSeek.isAntiCheatBlind,
        isFalse,
      );
      expect(fakeBle.motorLog, isNotEmpty);
      expect(fakeBle.motorLog.last.estop, isTrue);
      expect(fakeBle.motorLog.last.left, 0);
      expect(fakeBle.motorLog.last.right, 0);
      expect(container.read(robotControllerProvider).mood, RobotMood.surprised);
      expect(fakeAudio.playedEffects, contains('surprised'));

      // 戻すと復帰
      for (var i = 0; i < 3; i++) {
        accelCtrl.add(AccelerometerEvent(0, 9.8, 0, DateTime.now()));
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(robotControllerProvider).isPickedUp, isFalse);
    });

    test('handles hand gestures, zone petting, bond XP, and Gemini 2.0 tools',
        () async {
      container.read(robotControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final ctrl = container.read(robotControllerProvider.notifier);
      await ctrl.updateSettings(
        container.read(robotControllerProvider).settings.copyWith(
          apiKey: 'dummy-api-key',
        ),
      );

      expect(await ctrl.startLiveSession(), isTrue);
      expect(fakeLive.isConnected, isTrue);

      await ctrl.onPettedAt(normalizedX: 0.2);
      expect(fakeAudio.playedEffects, contains('tickle'));
      expect(container.read(robotControllerProvider).bond.xp, greaterThan(0));

      // 空間マップ未稼働時は (0, 0) 上書きを避け remember_place が false を返す
      fakeLive.emitToolCall(
        id: 'p0',
        name: 'remember_place',
        args: {'name': '未稼働スポット'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(container.read(robotControllerProvider).savedPlaces, isEmpty);
      expect(fakeLive.toolResponses.last.result['saved'], isFalse);

      // デモ空間探索を開始してから remember_place → 正常保存される
      expect(await ctrl.startSpatialExploration(), isTrue);
      fakeLive
        ..emitToolCall(
          id: 'p1',
          name: 'remember_place',
          args: {'name': 'ソファ前', 'note': 'ひなた'},
        )
        ..emitToolCall(
          id: 'p2',
          name: 'perform_behavior',
          args: {'behavior': 'curious_peek'},
        )
        ..emitToolCall(
          id: 'p3',
          name: 'play_sound_effect',
          args: {'effect': 'victory'},
        )
        ..emitToolCall(
          id: 'p4',
          name: 'start_play_activity',
          args: {'activity': 'rock_paper_scissors'},
        );
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(container.read(robotControllerProvider).savedPlaces.length, 1);
      expect(
        container.read(robotControllerProvider).playActivity.type,
        PlayActivityType.rockPaperScissors,
      );
      expect(container.read(robotControllerProvider).spatial.isActive, isFalse);
      expect(fakeAudio.playedEffects, contains('victory'));

      // Round 1: プレイヤー チョキ vs ボット グー（_SequencedRandom[0] = rock）→ ボット勝ち
      // 5Hz 連続ピースフレームでもリアクション＆クールダウン中は二重発火せず 1 ラウンドのみ進む
      const peaceFrame = FaceDetectionResult(
        detected: true,
        centerX: 0.5,
        centerY: 0.5,
        width: 0.2,
        height: 0.2,
        dualCameraActive: true,
        activeCamera: 'front',
        handGesture: HandGesture.peace,
      );
      fakeCamera
        ..emitFace(peaceFrame)
        ..emitFace(peaceFrame)
        ..emitFace(peaceFrame);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final rps1 = container.read(robotControllerProvider).playActivity;
      expect(rps1.lastPlayerHand, RpsHand.scissors);
      expect(rps1.botHand, RpsHand.rock);
      expect(rps1.round, 2);
      expect(rps1.botWins, 1);
      expect(rps1.playerWins, 0);
      expect(rps1.draws, 0);
      expect(rps1.waitingForPlayerHand, isFalse);

      // Round 2: クールダウン完了後にプレイヤー グー vs ボット チョキ
      // （_SequencedRandom[1] = scissors）→ プレイヤー勝ち
      await _waitUntil(
        () => container
            .read(robotControllerProvider)
            .playActivity
            .waitingForPlayerHand,
      );
      expect(
        container
            .read(robotControllerProvider)
            .playActivity
            .waitingForPlayerHand,
        isTrue,
      );
      fakeCamera.emitFace(
        const FaceDetectionResult(
          detected: true,
          centerX: 0.5,
          centerY: 0.5,
          width: 0.2,
          height: 0.2,
          dualCameraActive: true,
          activeCamera: 'front',
          handGesture: HandGesture.fist,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final rps2 = container.read(robotControllerProvider).playActivity;
      expect(rps2.lastPlayerHand, RpsHand.rock);
      expect(rps2.botHand, RpsHand.scissors);
      expect(rps2.round, 3);
      expect(rps2.playerWins, 1);
      expect(rps2.botWins, 1);
      expect(rps2.draws, 0);

      // Round 3: プレイヤー パー vs ボット パー（_SequencedRandom[2] = paper）→ あいこ
      await _waitUntil(
        () => container
            .read(robotControllerProvider)
            .playActivity
            .waitingForPlayerHand,
      );
      fakeCamera.emitFace(
        const FaceDetectionResult(
          detected: true,
          centerX: 0.5,
          centerY: 0.5,
          width: 0.2,
          height: 0.2,
          dualCameraActive: true,
          activeCamera: 'front',
          handGesture: HandGesture.openPalm,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final rps3 = container.read(robotControllerProvider).playActivity;
      expect(rps3.lastPlayerHand, RpsHand.paper);
      expect(rps3.botHand, RpsHand.paper);
      expect(rps3.round, 4);
      expect(rps3.playerWins, 1);
      expect(rps3.botWins, 1);
      expect(rps3.draws, 1);

      // stop_play_activity ツール経由で終了できること
      fakeLive.emitToolCall(
        id: 'p_stop',
        name: 'stop_play_activity',
        args: const {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(
        container.read(robotControllerProvider).playActivity.isActive,
        isFalse,
      );
      expect(fakeLive.toolResponses.last.result['stopped'], isTrue);
    });

    test(
      'go_to_place & goToSavedPlace validate relocalization and fail closed '
      'on timeout',
      () async {
        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final ctrl = container.read(robotControllerProvider.notifier);
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'dummy-api-key',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        // 空名・未登録スポットは navigating: false
        fakeLive
          ..emitToolCall(
            id: 'g1',
            name: 'go_to_place',
            args: const {'name': ''},
          )
          ..emitToolCall(
            id: 'g2',
            name: 'go_to_place',
            args: const {'name': '存在しない場所'},
          );
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(fakeLive.toolResponses[0].result['navigating'], isFalse);
        expect(fakeLive.toolResponses[1].result['navigating'], isFalse);

        // デモ空間でスポットを登録して go_to_place で移動開始できること
        expect(await ctrl.startSpatialExploration(), isTrue);
        expect(await ctrl.rememberCurrentPlace('リビング中央'), isTrue);
        await ctrl.stopSpatialExploration();

        fakeLive.emitToolCall(
          id: 'g3',
          name: 'go_to_place',
          args: const {'name': 'リビング中央'},
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(fakeLive.toolResponses.last.result['navigating'], isTrue);
        await ctrl.stopSpatialExploration();

        // 実機保存済みマップあり・未再ローカライズでタイムアウト時は fail-closed（誤走行しない）
        fakeSpatial
          ..supported = true
          ..loadedSavedMap = true;
        fakeBle.motorLog.clear();
        final failedReloc = await ctrl.goToSavedPlace('リビング中央');
        expect(failedReloc, isFalse);
        expect(
          fakeBle.motorLog.where((m) => m.left != 0 || m.right != 0),
          isEmpty,
        );
        await ctrl.stopSpatialExploration();

        // 再ローカライズ成功イベントが届けば正常にナビ開始する
        final relocFuture = ctrl.goToSavedPlace('リビング中央');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        fakeSpatial.emitSpatial(
          ArkitSpatialUpdate(
            pose: const SpatialPose(
              trackingState: SpatialTrackingState.normal,
              lidarMeshActive: true,
            ),
            grid: OccupancyGrid.demoLivingRoom(),
            gridUpdated: true,
            hasSavedWorldMap: true,
            relocalizedFromSavedMap: true,
          ),
        );
        expect(await relocFuture, isTrue);
        await ctrl.stopSpatialExploration();
      },
    );

    test(
      'supports Hide-and-Seek 3.0 on-device face ID, ARKit rear box split, '
      'and bypassGate verification shot',
      () async {
        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final ctrl = container.read(robotControllerProvider.notifier);
        await ctrl.updateSettings(
          container.read(robotControllerProvider).settings.copyWith(
            apiKey: 'dummy-api-key',
          ),
        );
        expect(await ctrl.startLiveSession(), isTrue);

        // 2名の家族を登録
        expect((await ctrl.enrollCurrentFace('パパ')).enrolled, isTrue);
        expect((await ctrl.enrollCurrentFace('タロウ')).enrolled, isTrue);

        // オフラインでも登録済み別家族（パパ）は誤確定せずスキップし、本人（タロウ）で即確定
        await ctrl.stopLiveSession();
        expect(
          await ctrl.startHideAndSeek(
            countdownSec: 5,
            targetDescription: 'タロウ',
          ),
          isTrue,
        );
        await ctrl.startHideAndSeekSearchNow();
        await Future<void>.delayed(const Duration(milliseconds: 40));

        const wrongPerson = FaceDetectionResult(
          detected: true,
          centerX: 0.5,
          centerY: 0.5,
          width: 0.16,
          height: 0.2,
          dualCameraActive: true,
          activeCamera: 'front',
          recognizedPersonName: 'パパ',
        );
        fakeCamera
          ..emitFace(wrongPerson)
          ..emitFace(wrongPerson);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          container.read(robotControllerProvider).hideAndSeek.phase,
          HideAndSeekPhase.searching,
        );
        expect(
          container.read(robotControllerProvider).hideAndSeek.foundCount,
          0,
        );
        await ctrl.stopHideAndSeek();

        // ARKit 背面検出：顔は小さく (0.04) 全身が大きい (0.42) 場合も personHeight で捕捉＋本人確定
        fakeSpatial
          ..supported = true
          ..loadedSavedMap = false;
        expect(
          await ctrl.startHideAndSeek(
            countdownSec: 5,
            targetDescription: 'タロウ',
          ),
          isTrue,
        );
        await ctrl.startHideAndSeekSearchNow();
        await Future<void>.delayed(const Duration(milliseconds: 60));
        const rearUpdate = ArkitSpatialUpdate(
          pose: SpatialPose(
            trackingState: SpatialTrackingState.normal,
            lidarMeshActive: true,
          ),
          faceDetected: true,
          personDetected: true,
          targetWidth: 0.04,
          targetHeight: 0.06,
          faceWidth: 0.04,
          faceHeight: 0.06,
          personWidth: 0.18,
          personHeight: 0.42,
          recognizedPersonName: 'タロウ',
        );
        fakeSpatial
          ..emitSpatial(rearUpdate)
          ..emitSpatial(rearUpdate);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(
          container.read(robotControllerProvider).hideAndSeek.phase,
          HideAndSeekPhase.found,
        );
        await ctrl.stopHideAndSeek();

        // Live 接続時：直前（<1秒）にフレーム送信済みでレート制限中でも、本人確認ショットは bypassGate で必ず送信される
        fakeSpatial.supported = false;
        expect(await ctrl.startLiveSession(), isTrue);
        fakeLive.sentVideoFrames = 0;

        // 先行フレームを 1 枚確定送信して VisualChangeGate._lastSentAt を直近時刻に更新する
        fakeCamera.emitFace(
          const FaceDetectionResult(
            detected: true,
            centerX: 0.5,
            centerY: 0.5,
            width: 0.2,
            height: 0.2,
            dualCameraActive: true,
            activeCamera: 'front',
            handGesture: HandGesture.openPalm,
          ),
        );
        await _waitUntil(() => fakeLive.sentVideoFrames >= 1);
        expect(fakeLive.sentVideoFrames, 1);

        // 1 秒未満の直後にかくれんぼ探索 → 未識別顔検出で本人確認ショットが bypassGate により 2 枚目として送信される
        expect(
          await ctrl.startHideAndSeek(
            targetDescription: '緑の服の子',
          ),
          isTrue,
        );
        await ctrl.startHideAndSeekSearchNow();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        const unknownFace = FaceDetectionResult(
          detected: true,
          centerX: 0.5,
          centerY: 0.5,
          width: 0.16,
          height: 0.2,
          dualCameraActive: true,
          activeCamera: 'front',
        );
        fakeCamera
          ..emitFace(unknownFace)
          ..emitFace(unknownFace);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(
          container.read(robotControllerProvider).hideAndSeek.phase,
          HideAndSeekPhase.verifyingTarget,
        );
        expect(fakeLive.sentVideoFrames, 2);
        await ctrl.stopHideAndSeek();

        // DualCamera 経路でも後ろ姿・全身のみ（顔非検出: height=0, personHeight=0.45）で発見できること
        await ctrl.stopLiveSession();
        expect(await ctrl.startHideAndSeek(), isTrue);
        await ctrl.startHideAndSeekSearchNow();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        const rearBodyOnly = FaceDetectionResult(
          detected: false,
          centerX: 0.5,
          centerY: 0.5,
          width: 0,
          height: 0,
          dualCameraActive: true,
          activeCamera: 'rear',
          personDetected: true,
          personWidth: 0.22,
          personHeight: 0.45,
        );
        fakeCamera
          ..emitFace(rearBodyOnly)
          ..emitFace(rearBodyOnly);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(
          container.read(robotControllerProvider).hideAndSeek.phase,
          HideAndSeekPhase.found,
        );
        expect(
          container.read(robotControllerProvider).hideAndSeek.foundCount,
          1,
        );
        await ctrl.stopHideAndSeek();
      },
    );

    test(
      'Daruma redLightGreenLight handles stillness catch, deduplicated touch '
      'win, and canTurnBack safety',
      () async {
        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final ctrl = container.read(robotControllerProvider.notifier);

        // 陽性対照：正常テレメトリ時は初回180°旋回完了後の振り返り（canTurnBack=true）で非ゼロ駆動が発生する
        expect(
          await ctrl.startPlayActivity(PlayActivityType.redLightGreenLight),
          isTrue,
        );
        await _waitUntil(
          () {
            final s = container.read(robotControllerProvider);
            return s.playActivity.redLightPhase ==
                    RedLightPhase.countingBackTurned &&
                !s.isTurning;
          },
        );
        fakeBle.motorLog.clear();
        await _waitUntil(
          () =>
              container
                  .read(robotControllerProvider)
                  .playActivity
                  .redLightPhase ==
              RedLightPhase.watchingStillness,
        );
        expect(
          container.read(robotControllerProvider).playActivity.redLightPhase,
          RedLightPhase.watchingStillness,
        );
        expect(
          fakeBle.motorLog.where((m) => m.left != 0 || m.right != 0),
          isNotEmpty,
        );

        // 基準フレーム → 2フレーム連続で大きく動いたフレームで caughtMoving & botWins++
        fakeCamera
          ..emitFace(
            const FaceDetectionResult(
              detected: true,
              centerX: 0.5,
              centerY: 0.5,
              width: 0.2,
              height: 0.2,
              dualCameraActive: true,
              activeCamera: 'front',
              frontDepthMm: 1000,
            ),
          )
          ..emitFace(
            const FaceDetectionResult(
              detected: true,
              centerX: 0.72,
              centerY: 0.5,
              width: 0.2,
              height: 0.2,
              dualCameraActive: true,
              activeCamera: 'front',
              frontDepthMm: 1000,
            ),
          )
          ..emitFace(
            const FaceDetectionResult(
              detected: true,
              centerX: 0.74,
              centerY: 0.5,
              width: 0.2,
              height: 0.2,
              dualCameraActive: true,
              activeCamera: 'front',
              frontDepthMm: 1000,
            ),
          );
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(
          container.read(robotControllerProvider).playActivity.redLightPhase,
          RedLightPhase.caughtMoving,
        );
        expect(
          container.read(robotControllerProvider).playActivity.botWins,
          1,
        );

        // タッチ勝利の二重連打でも playerWins は 1 のみ加算
        await Future.wait([
          ctrl.triggerDarumaPlayerTouch(),
          ctrl.triggerDarumaPlayerTouch(),
        ]);
        expect(
          container.read(robotControllerProvider).playActivity.redLightPhase,
          RedLightPhase.playerWon,
        );
        expect(
          container.read(robotControllerProvider).playActivity.playerWins,
          1,
        );
        await ctrl.stopPlayActivity();

        // 安全検証（canTurnBack=false）：カウントダウン中に崖検知テレメトリが入ったら振り返り旋回を行わない
        expect(
          await ctrl.startPlayActivity(PlayActivityType.redLightGreenLight),
          isTrue,
        );
        await _waitUntil(
          () {
            final s = container.read(robotControllerProvider);
            return s.playActivity.redLightPhase ==
                    RedLightPhase.countingBackTurned &&
                !s.isTurning;
          },
        );
        fakeBle.motorLog.clear();
        fakeBle.emitTelemetry(
          BotTelemetry(
            frontMm: 1000,
            rearMm: 1000,
            safetyFlags: BleProtocol.flagCliffFront,
            uptime100ms: 10,
            receivedAt: DateTime.now(),
          ),
        );
        await _waitUntil(
          () =>
              container
                  .read(robotControllerProvider)
                  .playActivity
                  .redLightPhase ==
              RedLightPhase.watchingStillness,
        );
        expect(
          fakeBle.motorLog.where((m) => m.left != 0 || m.right != 0),
          isEmpty,
        );
        await ctrl.stopPlayActivity();
      },
    );

    test('supports Hide-and-Seek 2.0 target verification and multi-person',
        () async {
      container.read(robotControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final ctrl = container.read(robotControllerProvider.notifier);
      await ctrl.updateSettings(
        container.read(robotControllerProvider).settings.copyWith(
          apiKey: 'dummy-api-key',
        ),
      );
      expect(await ctrl.startLiveSession(), isTrue);
      expect(fakeLive.isConnected, isTrue);

      final started = await ctrl.startHideAndSeek(
        countdownSec: 5,
        targetDescription: '赤い服の子',
        targetCount: 2,
      );
      expect(started, isTrue);
      await ctrl.startHideAndSeekSearchNow();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      // 人物検出（2フレーム）→ verifyingTarget で停止し Gemini へ確認依頼（foundCount は増えない）
      const personFrame = FaceDetectionResult(
        detected: true,
        centerX: 0.5,
        centerY: 0.5,
        width: 0.14,
        height: 0.18,
        dualCameraActive: true,
        activeCamera: 'front',
      );
      fakeCamera.emitFace(personFrame);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      fakeCamera.emitFace(personFrame);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(
        container.read(robotControllerProvider).hideAndSeek.phase,
        HideAndSeekPhase.verifyingTarget,
      );
      expect(
        container.read(robotControllerProvider).hideAndSeek.foundCount,
        0,
      );
      expect(
        fakeLive.sentTexts.any(
          (t) => t.contains('verify_hide_and_seek_target'),
        ),
        isTrue,
      );

      // 別人（パパ）だった場合は探索継続へ戻る
      fakeLive.emitToolCall(
        id: 'v1',
        name: 'verify_hide_and_seek_target',
        args: {'is_target': false, 'person_description': 'パパ'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(
        container.read(robotControllerProvider).hideAndSeek.phase,
        HideAndSeekPhase.searching,
      );
      expect(
        container.read(robotControllerProvider).hideAndSeek.foundCount,
        0,
      );

      // 1人目発見 → celebratingNext（verifyingTarget を誤再利用しない & 二重カウント不可）
      fakeLive.emitToolCall(
        id: 'f1',
        name: 'report_hide_and_seek_found',
        args: {'location_note': 'カーテンの後ろ'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(
        container.read(robotControllerProvider).hideAndSeek.foundCount,
        1,
      );
      expect(
        container.read(robotControllerProvider).hideAndSeek.phase,
        HideAndSeekPhase.celebratingNext,
      );

      // celebratingNext 中の重複発見報告は拒否される
      fakeLive.emitToolCall(
        id: 'f_dup',
        name: 'report_hide_and_seek_found',
        args: {'location_note': '重複報告'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(
        container.read(robotControllerProvider).hideAndSeek.foundCount,
        1,
      );
      expect(fakeLive.toolResponses.last.result['found_confirmed'], isFalse);

      await ctrl.stopHideAndSeek();

      // 1人ターゲットの本人確認 is_target: true → found 確定
      expect(
        await ctrl.startHideAndSeek(
          countdownSec: 5,
          targetDescription: '青い帽子の子',
        ),
        isTrue,
      );
      await ctrl.startHideAndSeekSearchNow();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      fakeCamera.emitFace(personFrame);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      fakeCamera.emitFace(personFrame);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(
        container.read(robotControllerProvider).hideAndSeek.phase,
        HideAndSeekPhase.verifyingTarget,
      );
      fakeLive.emitToolCall(
        id: 'v2',
        name: 'verify_hide_and_seek_target',
        args: {'is_target': true, 'location_note': 'ソファのうしろ'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(
        container.read(robotControllerProvider).hideAndSeek.phase,
        HideAndSeekPhase.found,
      );
      expect(
        container.read(robotControllerProvider).hideAndSeek.foundCount,
        1,
      );
      await ctrl.stopHideAndSeek();
    });
  });

  group('UI 2.0 Widgets & Responsive Overflow Check', () {
    testWidgets(
      'RobotHomeScreen displays aura, thought bubble, play HUD, and fits '
      'compact 667x375 landscape without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(667, 375);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const ProviderScope(child: AiBotApp()));
        await tester.pump(const Duration(milliseconds: 100));

        // 操作ドロワーを開く
        await tester.tap(find.byTooltip('操作パネル表示'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('play_rps_chip')), findsOneWidget);
        expect(find.byKey(const Key('play_daruma_chip')), findsOneWidget);
        expect(find.byKey(const Key('play_show_chip')), findsOneWidget);
        expect(find.byKey(const Key('play_dance_chip')), findsOneWidget);
        expect(find.byKey(const Key('autonomous_life_chip')), findsOneWidget);
        expect(find.byKey(const Key('remember_place_chip')), findsOneWidget);

        // じゃんけんチップをタップすると PlayActivityOverlay と思考ふきだしが出る
        await tester.tap(find.byKey(const Key('play_rps_chip')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(PlayActivityOverlay), findsOneWidget);
        expect(find.byType(AmbientAuraOverlay), findsOneWidget);
        expect(
          find.byKey(const Key('companion_thought_bubble')),
          findsOneWidget,
        );

        // じゃんけんの手ボタンで 1 ラウンド遊べる
        await tester.tap(find.byKey(const Key('rps_btn_rock')));
        await tester.pump(const Duration(seconds: 2));
        expect(find.textContaining('vs ロボ:'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('SettingsScreen exposes AI Bot 2.0 switches and places',
        (tester) async {
      final memRepo = MemoryRepository(InMemoryKeyValueStore());
      await memRepo.save(
        BotMemorySnapshot.empty.savePlace(
          name: 'キッチン',
          x: 1.2,
          z: -0.5,
          now: DateTime(2026),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [memoryRepositoryProvider.overrideWithValue(memRepo)],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));

      final sw = find.byKey(const Key('autonomous_life_switch'));
      await tester.scrollUntilVisible(
        sw,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(sw, findsOneWidget);

      final placeFinder = find.text('キッチン');
      await tester.scrollUntilVisible(
        placeFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(placeFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'AmbientAuraOverlay pauses animation on sleepy/nightMode/serious thermal '
      'and wakes cleanly on touchPulse',
      (tester) async {
        final touchNotifier = ValueNotifier<TouchPulseEvent?>(null);
        addTearDown(touchNotifier.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  AmbientAuraOverlay(
                    mood: RobotMood.sleepy,
                    isNightMode: true,
                    thermalLevel: DeviceThermalLevel.serious,
                    isBeingPetted: false,
                    isPickedUp: false,
                    speechLevel: 0,
                    activeThought: null,
                    touchPulse: touchNotifier,
                  ),
                ],
              ),
            ),
          ),
        );
        // Ticker が静止しているため pumpAndSettle がタイムアウトせず即完了する
        await tester.pumpAndSettle();
        touchNotifier.value = const TouchPulseEvent(
          position: Offset(100, 100),
          sequence: 1,
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _SequencedRandom(final List<int> _values) implements math.Random {
  int _idx = 0;

  @override
  int nextInt(int max) {
    final v = _values[_idx % _values.length];
    _idx++;
    return v % max;
  }

  @override
  bool nextBool() => nextInt(2) == 0;

  @override
  double nextDouble() => 0.5;
}

class _FakePlayBleService() extends BleRobotService {
  final _statusCtrl = StreamController<BleConnectionStatus>.broadcast();
  final _telemCtrl = StreamController<BotTelemetry>.broadcast();
  final List<({int left, int right, bool estop})> motorLog = [];

  @override
  Stream<BleConnectionStatus> get statusStream => _statusCtrl.stream;

  @override
  Stream<BotTelemetry> get telemetryStream => _telemCtrl.stream;

  void emitTelemetry(BotTelemetry telemetry) => _telemCtrl.add(telemetry);

  @override
  Future<void> sendMotor({
    required int leftPct,
    required int rightPct,
    bool emergencyStop = false,
    bool bypassTofGuard = false,
  }) async {
    motorLog.add((left: leftPct, right: rightPct, estop: emergencyStop));
  }

  @override
  Future<void> dispose() async {
    await _statusCtrl.close();
    await _telemCtrl.close();
  }
}

class _FakePlayCameraService() extends DualCameraService {
  final _visionCtrl = StreamController<FaceDetectionResult>.broadcast();
  final List<String> _enrolled = [];

  @override
  Stream<FaceDetectionResult> get visionStream => _visionCtrl.stream;

  void emitFace(FaceDetectionResult face) => _visionCtrl.add(face);

  @override
  Future<({bool dualActive, String activeCamera, bool lidarActive})> start({
    required bool dualCamera,
    String preferredCamera = 'front',
  }) async => (
    dualActive: dualCamera,
    activeCamera: preferredCamera,
    lidarActive: true,
  );

  @override
  Future<Uint8List?> captureJpeg({
    CameraCaptureMode mode = CameraCaptureMode.dualComposite,
    int maxWidth = 768,
    double quality = 0.70,
  }) async => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

  @override
  Future<({bool enrolled, int sampleCount, List<String> names, String? error})>
  enrollFace(String name) async {
    if (!_enrolled.contains(name)) {
      _enrolled.add(name);
    }
    return (
      enrolled: true,
      sampleCount: 1,
      names: List<String>.from(_enrolled),
      error: null,
    );
  }

  @override
  Future<List<String>> listEnrolledFaces() async =>
      List<String>.from(_enrolled);

  @override
  Future<void> clearEnrolledFaces() async => _enrolled.clear();

  Future<void> dispose() => _visionCtrl.close();
}

class _FakePlaySpatialService() extends ArkitSpatialService {
  final _spatialCtrl = StreamController<ArkitSpatialUpdate>.broadcast();
  bool supported = false;
  bool loadedSavedMap = false;

  void emitSpatial(ArkitSpatialUpdate update) => _spatialCtrl.add(update);

  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _spatialCtrl.stream;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> hasSavedWorldMap() async => loadedSavedMap;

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
    started: true,
    lidarMeshActive: true,
    meshClassificationActive: true,
    loadedSavedMap: loadedSavedMap,
  );

  @override
  Future<void> setPersonDetectionEnabled({required bool enabled}) async {}

  @override
  Future<Uint8List?> captureAnnotatedJpeg({
    List<SpatialWaypoint> waypoints = const [],
    double quality = 0.72,
  }) async => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

  @override
  Future<void> stop() async {}

  Future<void> dispose() => _spatialCtrl.close();
}

class _FakePlayAudioService() extends LiveAudioService {
  final _levelCtrl = StreamController<double>.broadcast();
  final List<String> playedEffects = [];

  @override
  Stream<double> get outputLevelStream => _levelCtrl.stream;

  @override
  Stream<Uint8List> get micStream => const Stream.empty();

  @override
  Future<bool> startCapture() async => true;

  @override
  Future<void> stopCapture() async {}

  @override
  Future<void> clearPlayback() async {}

  @override
  Future<void> playSoundEffect({
    required String effect,
    required String persona,
  }) async {
    playedEffects.add(effect);
  }

  Future<void> dispose() => _levelCtrl.close();
}

class _FakePlayLiveService() extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _eventsCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final List<String> sentTexts = [];
  int sentVideoFrames = 0;
  final List<({String id, String name, Map<String, dynamic> result})>
  toolResponses = [];
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Stream<bool> get connectionStream => _connCtrl.stream;

  @override
  Stream<GeminiLiveServerEvent> get events => _eventsCtrl.stream;

  @override
  Stream<String> get errorStream => _errCtrl.stream;

  void emitToolCall({
    required String id,
    required String name,
    required Map<String, dynamic> args,
  }) {
    _eventsCtrl.add(
      GeminiLiveServerEvent(
        toolCalls: [GeminiToolCall(id: id, name: name, args: args)],
      ),
    );
  }

  @override
  void sendText(String text) => sentTexts.add(text);

  @override
  void sendVideoFrameJpeg(Uint8List jpeg) => sentVideoFrames++;

  @override
  void sendToolResponse({
    required String id,
    required String name,
    required Map<String, dynamic> result,
  }) {
    toolResponses.add((id: id, name: name, result: result));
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
    _connected = false;
    _connCtrl.add(false);
  }

  @override
  Future<void> dispose() async {
    await _connCtrl.close();
    await _eventsCtrl.close();
    await _errCtrl.close();
  }
}
