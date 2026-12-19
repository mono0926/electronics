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
import 'package:ai_bot_app/domain/motion_controller.dart';
import 'package:ai_bot_app/domain/path_planner.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/domain/spatial_map.dart';
import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:ai_bot_app/ui/screens/robot_home_screen.dart';
import 'package:ai_bot_app/ui/widgets/spatial_map_overlay.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeArkitSpatialHostApi() extends ArkitSpatialHostApi {
  final _ctrl = StreamController<SpatialEventDto>.broadcast();
  List<SpatialWaypointDto>? capturedWaypoints;
  double? capturedQuality;

  void emit(SpatialEventDto dto) => _ctrl.add(dto);

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<bool> isLiDARMeshSupported() async => true;

  @override
  Future<SpatialStartResponseDto> start(bool loadSavedMap) async =>
      SpatialStartResponseDto(
        started: true,
        lidarMeshActive: true,
        meshClassificationActive: false,
        loadedSavedMap: false,
      );

  @override
  Future<Uint8List?> captureAnnotatedJpeg(
    List<SpatialWaypointDto> waypoints,
    double quality,
  ) async {
    capturedWaypoints = waypoints;
    capturedQuality = quality;
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Stream<SpatialEventDto> spatialEvents() => _ctrl.stream;

  Future<void> dispose() => _ctrl.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('OccupancyGrid & candidate waypoints', () {
    test('worldToGrid / gridToWorld round-trip and demoLivingRoom layout', () {
      final empty = OccupancyGrid.empty();
      final center = empty.worldToGrid(0.05, 0.05);
      final back = empty.gridToWorld(center.gx, center.gz);
      expect(back.x, closeTo(0.05, 0.06));
      expect(back.z, closeTo(0.05, 0.06));

      final demo = OccupancyGrid.demoLivingRoom();
      final floorCell = demo.worldToGrid(0, 0);
      expect(demo.cellAt(floorCell.gx, floorCell.gz), OccupancyGrid.cellFree);

      // テーブル障害物領域 (x in [-0.35, 0.35], z in [0.45, 0.95])
      final tableCell = demo.worldToGrid(0, 0.70);
      expect(
        demo.cellAt(tableCell.gx, tableCell.gz),
        OccupancyGrid.cellOccupied,
      );

      // おもちゃ箱領域 (x in [-1.25, -0.65], z in [-0.75, -0.15])
      final boxCell = demo.worldToGrid(-0.95, -0.45);
      expect(demo.cellAt(boxCell.gx, boxCell.gz), OccupancyGrid.cellOccupied);

      // 外壁
      final wallCell = demo.worldToGrid(-1.82, 0);
      expect(demo.cellAt(wallCell.gx, wallCell.gz), OccupancyGrid.cellOccupied);
    });

    test('inflateObstacles expands occupied cells by radius', () {
      final grid = OccupancyGrid.empty();
      final center = grid.worldToGrid(0, 0);
      grid.cells[center.gz * grid.width + center.gx] =
          OccupancyGrid.cellOccupied;

      // 半径 0.14m -> 0.10m は膨張、0.20m は対象外
      final safe14 = grid.inflateObstacles();
      expect(
        safe14.cellAt(center.gx + 1, center.gz),
        OccupancyGrid.cellOccupied,
      );
      expect(
        safe14.cellAt(center.gx + 2, center.gz),
        OccupancyGrid.cellUnknown,
      );

      // 半径 0.22m -> 2セル先 (0.20m) まで膨張、3セル先 (0.30m) は安全
      final safe22 = grid.inflateObstacles(robotRadiusM: 0.22);
      expect(
        safe22.cellAt(center.gx + 2, center.gz),
        OccupancyGrid.cellOccupied,
      );
      expect(
        safe22.cellAt(center.gx + 3, center.gz),
        OccupancyGrid.cellUnknown,
      );
    });

    test('generateCandidateWaypoints respects FOV, range, spacing, free', () {
      final demo = OccupancyGrid.demoLivingRoom();
      const pose = SpatialPose(
        frontYawRad: math.pi,
        trackingState: SpatialTrackingState.normal,
      );
      final waypoints = demo.generateCandidateWaypoints(pose);
      expect(waypoints.length, inInclusiveRange(1, 6));

      for (var i = 0; i < waypoints.length; i++) {
        final w = waypoints[i];
        expect(w.id, i + 1);
        expect(w.distanceM, inInclusiveRange(0.54, 2.81));
        expect(w.bearingDeg.abs(), lessThanOrEqualTo(35.01));
        final cell = demo.worldToGrid(w.x, w.z);
        expect(demo.cellAt(cell.gx, cell.gz), OccupancyGrid.cellFree);

        for (var j = i + 1; j < waypoints.length; j++) {
          final other = waypoints[j];
          final sep = math.sqrt(
            math.pow(w.x - other.x, 2) + math.pow(w.z - other.z, 2),
          );
          expect(sep, greaterThanOrEqualTo(0.449));
        }
      }
    });
  });

  group('PathPlanner A* & PID & 3-zone avoidance', () {
    test('findPath detours around table obstacle in demoLivingRoom', () {
      final demo = OccupancyGrid.demoLivingRoom();
      final path = PathPlanner.findPath(
        demo,
        start: const SpatialPoint(0, 0),
        goal: const SpatialPoint(0, 1.15),
      );
      expect(path, isNotEmpty);
      expect(path.last.x, closeTo(0, 0.15));
      expect(path.last.z, closeTo(1.15, 0.15));
      // 直線上にテーブルがあるため迂回点を含み、どの点もテーブル上に載らない
      expect(path.length, greaterThanOrEqualTo(2));
      for (final pt in path) {
        final g = demo.worldToGrid(pt.x, pt.z);
        expect(demo.cellAt(g.gx, g.gz), isNot(OccupancyGrid.cellOccupied));
      }
    });

    test('findPath prevents diagonal corner cutting and walled goals', () {
      final grid = OccupancyGrid.empty(width: 12, height: 12);
      grid.cells.fillRange(0, grid.cells.length, OccupancyGrid.cellFree);
      // (0..5, 6) と (6..11, 5) を壁にして (5, 5) -> (6, 6) の斜めすり抜けを阻止
      for (var gx = 0; gx <= 5; gx++) {
        grid.cells[6 * grid.width + gx] = OccupancyGrid.cellOccupied;
      }
      for (var gx = 6; gx < grid.width; gx++) {
        grid.cells[5 * grid.width + gx] = OccupancyGrid.cellOccupied;
      }
      expect(
        PathPlanner.findPath(
          grid,
          start: grid.gridToWorld(5, 5),
          goal: grid.gridToWorld(6, 6),
          robotRadiusM: 0,
        ),
        isEmpty,
      );

      // グリッド外目標は空リスト
      expect(
        PathPlanner.findPath(
          grid,
          start: const SpatialPoint(0, 0),
          goal: const SpatialPoint(9, 9),
        ),
        isEmpty,
      );
    });

    test(
      'computeWaypointDriveCommand covers arrive, spin, rear-first, stop',
      () {
        // 到着判定
        const pose = SpatialPose(
          frontYawRad: math.pi,
          trackingState: SpatialTrackingState.normal,
        );
        final arrived = PathPlanner.computeWaypointDriveCommand(
          pose: pose,
          target: const SpatialPoint(0.04, -0.04),
          maxSpeedPct: 60,
        );
        expect(arrived.arrived, isTrue);
        expect(arrived.command, MotorCommand.stop);

        // 大角度誤差 (>35°) でその場旋回
        final spin = PathPlanner.computeWaypointDriveCommand(
          pose: pose,
          target: const SpatialPoint(1, 0),
          maxSpeedPct: 60,
        );
        expect(spin.arrived, isFalse);
        expect(spin.command.leftPct, greaterThan(0));
        expect(spin.command.rightPct, lessThan(0));

        // 背面主導 (-Z 方向へ rearYawRad=0 のまま、少し右 +X 寄り目標):
        // 剛体 2WD 後退 + 時計回り (+yawErr) => L < 0, R < 0, L > R
        final steer = PathPlanner.computeWaypointDriveCommand(
          pose: pose,
          target: const SpatialPoint(0.25, -1),
          maxSpeedPct: 70,
        );
        expect(steer.arrived, isFalse);
        expect(steer.command.leftPct, lessThan(0));
        expect(steer.command.rightPct, lessThan(0));
        expect(steer.command.leftPct, greaterThan(steer.command.rightPct));

        // 進行方向 200mm 未満障害物で安全停止
        final stop = PathPlanner.computeWaypointDriveCommand(
          pose: pose,
          target: const SpatialPoint(0, -1),
          maxSpeedPct: 60,
          rearDistanceMm: 180,
        );
        expect(stop.arrived, isFalse);
        expect(stop.command, MotorCommand.stop);
      },
    );

    test('computeReactiveRearAvoidanceBias steers away from closer zone', () {
      expect(
        MotionController.computeReactiveRearAvoidanceBias(
          leftMm: 1200,
          centerMm: 1400,
          rightMm: 1100,
        ),
        0,
      );
      expect(
        MotionController.computeReactiveRearAvoidanceBias(
          leftMm: 220,
          centerMm: 1000,
          rightMm: 1200,
        ),
        greaterThan(0),
      );
      expect(
        MotionController.computeReactiveRearAvoidanceBias(
          leftMm: 1200,
          centerMm: 1000,
          rightMm: 220,
        ),
        lessThan(0),
      );
      expect(
        MotionController.computeReactiveRearAvoidanceBias(
          leftMm: 900,
          centerMm: 250,
          rightMm: 350,
        ),
        lessThan(0),
      );
    });
  });

  group('RobotController spatial lifecycle & Live tools', () {
    void installChannelMocks(TestWidgetsFlutterBinding binding) {
      const permChannel = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      const sensorsChannel = MethodChannel(
        'dev.fluttercommunity.plus/sensors/method',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        permChannel,
        (call) async {
          if (call.method == 'checkPermissionStatus') {
            return 1;
          }
          if (call.method == 'requestPermissions' && call.arguments is List) {
            return <int, int>{
              for (final id in call.arguments as List<dynamic>) (id as int): 1,
            };
          }
          return null;
        },
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        sensorsChannel,
        (call) async => null,
      );
      addTearDown(() {
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          permChannel,
          null,
        );
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          sensorsChannel,
          null,
        );
      });
    }

    test(
      'enforces exclusive camera.stop() <-> spatial.start() handoff order',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        final callLog = <String>[];
        final fakeCamera = _FakeDualCameraService(callLog);
        final fakeSpatial = _FakeArkitSpatialService(
          callLog,
          supported: true,
          lidarMeshSupported: true,
        );
        final fakeLive = _FakeGeminiLiveService();
        final fakeAudio = _FakeLiveAudioService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            dualCameraServiceProvider.overrideWithValue(fakeCamera),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          await fakeCamera.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        callLog.clear();

        final ctrl = container.read(robotControllerProvider.notifier);
        final ok = await ctrl.startSpatialExploration(autoTurn180: false);
        expect(ok, isTrue);
        expect(callLog, ['camera.stop', 'spatial.start']);
        final activeState = container.read(robotControllerProvider);
        expect(activeState.spatial.isActive, isTrue);
        expect(activeState.spatial.lidarMeshActive, isTrue);

        // Live の映像タイマーが AnnotatingCamera を呼び出せる
        await ctrl.updateSettings(
          activeState.settings.copyWith(apiKey: 'dummy'),
        );
        await ctrl.startLiveSession();
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        expect(fakeSpatial.captureCount, greaterThanOrEqualTo(1));

        // 停止時は spatial.stop -> camera.start の順で復帰
        callLog.clear();
        await ctrl.stopSpatialExploration();
        expect(callLog, ['spatial.stop', 'camera.start']);
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isFalse,
        );
      },
    );

    test(
      'demo mode spatial exploration, A* waypoint nav, returnHome, & tools',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        installChannelMocks(binding);

        final callLog = <String>[];
        final fakeCamera = _FakeDualCameraService(callLog);
        final fakeSpatial = _FakeArkitSpatialService(callLog);
        final fakeLive = _FakeGeminiLiveService();
        final fakeAudio = _FakeLiveAudioService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            dualCameraServiceProvider.overrideWithValue(fakeCamera),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          await fakeCamera.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));

        final ctrl = container.read(robotControllerProvider.notifier);
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(
                apiKey: 'dummy',
                demoMode: true,
              ),
        );
        await ctrl.startLiveSession();
        await Future<void>.delayed(Duration.zero);

        // ツール: start_spatial_exploration
        fakeLive.emitToolCall(
          id: 't1',
          name: 'start_spatial_exploration',
          args: {'auto_turn_180': true},
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final startedRes = fakeLive.toolResponses.last;
        expect(startedRes.name, 'start_spatial_exploration');
        expect(startedRes.result['started'], isTrue);
        expect(startedRes.result['demo_simulated'], isTrue);
        expect(startedRes.result['waypoints'], isNotEmpty);

        // ツール: navigate_to_waypoint (番号 1) -> デモ物理シミュレーション進行
        fakeLive.emitToolCall(
          id: 't2',
          name: 'navigate_to_waypoint',
          args: {'waypoint_id': 1},
        );
        await Future<void>.delayed(const Duration(milliseconds: 650));
        final navState = container.read(robotControllerProvider).spatial;
        expect(navState.isNavigating, isTrue);
        expect(navState.pose.distanceTo(0, 0), greaterThan(0.18));

        // ツール: return_home -> 原点 (0, 0) 向けパス計画
        fakeLive.emitToolCall(
          id: 't3',
          name: 'return_home',
          args: <String, dynamic>{},
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final returnState = container.read(robotControllerProvider).spatial;
        expect(returnState.isNavigating, isTrue);
        expect(returnState.activeGoal, const SpatialPoint(0, 0));

        // emergencyStop でナビ停止
        await ctrl.emergencyStop();
        expect(
          container.read(robotControllerProvider).spatial.isNavigating,
          isFalse,
        );

        // 3ゾーン LiDAR 付き move_robot 応答
        fakeCamera.emitFace(
          const FaceDetectionResult(
            detected: false,
            centerX: 0.5,
            centerY: 0.5,
            width: 0,
            height: 0,
            dualCameraActive: false,
            activeCamera: 'rear',
            lidarActive: true,
            rearDepthMinMm: 310,
            rearDepthLeftMm: 310,
            rearDepthCenterMm: 620,
            rearDepthRightMm: 890,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        fakeLive.emitToolCall(
          id: 't4',
          name: 'move_robot',
          args: {'direction': 'backward', 'distance_cm': 20},
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final moveRes = fakeLive.toolResponses.last.result;
        expect(moveRes['rear_lidar_left_mm'], 310);
        expect(moveRes['rear_lidar_center_mm'], 620);
        expect(moveRes['rear_lidar_right_mm'], 890);

        // setFollowMode / setCameraMode へ切替で探索終了
        await ctrl.startSpatialExploration(autoTurn180: false);
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isTrue,
        );
        await ctrl.setFollowMode(FollowMode.face);
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isFalse,
        );

        await ctrl.startSpatialExploration(autoTurn180: false);
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isTrue,
        );
        await ctrl.setCameraMode(CameraCaptureMode.frontOnly);
        expect(
          container.read(robotControllerProvider).spatial.isActive,
          isFalse,
        );
      },
    );
  });

  testWidgets('SpatialMapOverlay handles tap-to-navigate, return, and close', (
    tester,
  ) async {
    SpatialPoint? tapped;
    var returnedHome = false;
    var closed = false;

    final demo = OccupancyGrid.demoLivingRoom();
    const pose = SpatialPose(
      frontYawRad: math.pi,
      trackingState: SpatialTrackingState.normal,
    );
    final spatialState = SpatialNavigationState(
      isActive: true,
      isDemoSimulated: true,
      pose: pose,
      grid: demo,
      candidateWaypoints: demo.generateCandidateWaypoints(pose),
      plannedPath: const [SpatialPoint(0, 0), SpatialPoint(0, -1)],
      activeGoal: const SpatialPoint(0, -1),
      isNavigating: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SpatialMapOverlay(
              spatial: spatialState,
              onNavigateToPoint: (x, z) => tapped = SpatialPoint(x, z),
              onReturnHome: () => returnedHome = true,
              onClose: () => closed = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('デモ SLAM'), findsOneWidget);
    await tester.tap(find.byKey(const Key('spatial_minimap_canvas')));
    expect(tapped, isNotNull);

    await tester.tap(find.byKey(const Key('spatial_return_home_btn')));
    expect(returnedHome, isTrue);

    await tester.tap(find.byKey(const Key('spatial_close_btn')));
    expect(closed, isTrue);
  });

  group('ArkitSpatialService channels & non-demo / 3-zone / home UI', () {
    test(
      'ArkitSpatialService parses EventChannel gridBytes & caches grid',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final fakeApi = _FakeArkitSpatialHostApi();
        addTearDown(fakeApi.dispose);

        final svc = ArkitSpatialService(api: fakeApi);
        expect(await svc.isSupported(), isTrue);
        expect(await svc.isLiDARMeshSupported(), isTrue);
        final startRes = await svc.start();
        expect(startRes.started, isTrue);
        expect(startRes.lidarMeshActive, isTrue);

        final jpeg = await svc.captureAnnotatedJpeg(
          waypoints: const [
            SpatialWaypoint(
              id: 2,
              x: 0.4,
              z: -1.1,
              distanceM: 1.17,
              bearingDeg: 18,
            ),
          ],
          quality: 0.8,
        );
        expect(jpeg, Uint8List.fromList([1, 2, 3]));
        expect(fakeApi.capturedQuality, 0.8);
        expect(fakeApi.capturedWaypoints?.first.id, 2);

        final received = <ArkitSpatialUpdate>[];
        final sub = svc.spatialStream.listen(received.add);
        await Future<void>.delayed(Duration.zero);

        final gridBytes = Uint8List(4)..[3] = OccupancyGrid.cellOccupied;
        fakeApi
          ..emit(
            SpatialEventDto(
              trackingState: 'normal',
              lidarMeshActive: true,
              x: 0.1,
              y: 0.2,
              z: -0.3,
              frontYawRad: math.pi,
              rearYawRad: 0,
              floorY: -0.11,
              meshAnchorCount: 3,
              personDetected: false,
              faceDetected: false,
              targetCx: 0.5,
              targetCy: 0.5,
              targetWidth: 0,
              targetHeight: 0,
              meshClassificationActive: false,
              worldMappingStatus: 'limited',
              relocalizedFromSavedMap: false,
              hasSavedWorldMap: false,
              recognizedPersonName: '',
              gridWidth: 2,
              gridHeight: 2,
              cellSizeM: 0.10,
              originX: -0.10,
              originZ: -0.10,
              gridBytes: gridBytes,
            ),
          )
          // gridBytes を省略した 2 回目イベントでもキャッシュされたグリッドを維持
          ..emit(
            SpatialEventDto(
              trackingState: 'normal',
              lidarMeshActive: true,
              x: 0.15,
              y: 0.2,
              z: -0.35,
              frontYawRad: math.pi,
              rearYawRad: 0,
              floorY: -0.11,
              meshAnchorCount: 4,
              personDetected: false,
              faceDetected: false,
              targetCx: 0.5,
              targetCy: 0.5,
              targetWidth: 0,
              targetHeight: 0,
              meshClassificationActive: false,
              worldMappingStatus: 'limited',
              relocalizedFromSavedMap: false,
              hasSavedWorldMap: false,
              recognizedPersonName: '',
            ),
          );
        await Future<void>.delayed(Duration.zero);

        expect(received.length, 2);
        expect(received.first.grid?.cellAt(1, 1), OccupancyGrid.cellOccupied);
        expect(received.last.pose.x, closeTo(0.15, 1e-6));
        expect(received.last.grid?.cellAt(1, 1), OccupancyGrid.cellOccupied);
        expect(received.last.meshAnchorCount, 4);

        await sub.cancel();
      },
    );

    test(
      'clears stale LiDAR depth, replans on obstacle, and biases backward',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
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

        final callLog = <String>[];
        final fakeCamera = _FakeDualCameraService(callLog);
        final fakeSpatial = _FakeArkitSpatialService(
          callLog,
          supported: true,
          lidarMeshSupported: true,
        );
        final fakeLive = _FakeGeminiLiveService();
        final fakeAudio = _FakeLiveAudioService();
        final fakeBle = _FakeBleRobotService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            dualCameraServiceProvider.overrideWithValue(fakeCamera),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            bleServiceProvider.overrideWithValue(fakeBle),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          await fakeCamera.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          await fakeBle.dispose();
          container.dispose();
        });

        container.read(robotControllerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        final ctrl = container.read(robotControllerProvider.notifier);

        // 1) 通常モード後退で 3 ゾーン LiDAR バイアスが実モーター指令へ反映される
        fakeCamera.emitFace(
          const FaceDetectionResult(
            detected: false,
            centerX: 0.5,
            centerY: 0.5,
            width: 0,
            height: 0,
            dualCameraActive: false,
            activeCamera: 'rear',
            lidarActive: true,
            rearDepthMinMm: 220,
            rearDepthLeftMm: 220,
            rearDepthCenterMm: 900,
            rearDepthRightMm: 1000,
          ),
        );
        await ctrl.updateSettings(
          container
              .read(robotControllerProvider)
              .settings
              .copyWith(
                apiKey: 'dummy',
              ),
        );
        await ctrl.startLiveSession();
        await Future<void>.delayed(Duration.zero);

        fakeBle.motorLog.clear();
        fakeLive.emitToolCall(
          id: 'm1',
          name: 'move_robot',
          args: {'direction': 'backward', 'distance_cm': 20, 'speed': 55},
        );
        await Future<void>.delayed(const Duration(milliseconds: 90));
        expect(
          fakeBle.motorLog.any((m) => m.left != m.right && m.left > m.right),
          isTrue,
        );

        // 2) 探索開始時に古い rearDepth (<200mm) がリセットされストリーム再探索できる
        fakeCamera.emitFace(
          const FaceDetectionResult(
            detected: false,
            centerX: 0.5,
            centerY: 0.5,
            width: 0,
            height: 0,
            dualCameraActive: false,
            activeCamera: 'rear',
            lidarActive: true,
            rearDepthMinMm: 120,
            rearDepthLeftMm: 120,
            rearDepthCenterMm: 120,
            rearDepthRightMm: 900,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        await ctrl.startSpatialExploration(autoTurn180: false);
        expect(
          container.read(robotControllerProvider).face.hasRearLidarDepth,
          isFalse,
        );

        fakeSpatial.emitUpdate(
          ArkitSpatialUpdate(
            pose: const SpatialPose(
              frontYawRad: math.pi,
              trackingState: SpatialTrackingState.normal,
              lidarMeshActive: true,
            ),
            grid: OccupancyGrid.demoLivingRoom(),
            meshAnchorCount: 2,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          container.read(robotControllerProvider).spatial.candidateWaypoints,
          isNotEmpty,
        );

        // 近接障害物（150mm < 200mm）時は停止後に A* 再探索が走り、解消後に前進復帰
        fakeBle.emitTelemetry(
          const BotTelemetry(
            frontMm: 1000,
            rearMm: 150,
            safetyFlags: 0,
            uptime100ms: 0,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        final startedNav = await ctrl.navigateToWorldPoint(0, -1.2);
        expect(startedNav, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 480));
        expect(
          container.read(robotControllerProvider).statusBanner,
          contains('再探索中'),
        );

        fakeBle.motorLog.clear();
        fakeBle.emitTelemetry(
          const BotTelemetry(
            frontMm: 1000,
            rearMm: 900,
            safetyFlags: 0,
            uptime100ms: 0,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(
          fakeBle.motorLog.any((m) => m.left < 0 && m.right < 0),
          isTrue,
        );

        // 3) 並進障害物 150mm でも角度誤差 >35° のその場旋回は許可される
        final spinOnly = PathPlanner.computeWaypointDriveCommand(
          pose: const SpatialPose(
            frontYawRad: math.pi,
            trackingState: SpatialTrackingState.normal,
          ),
          target: const SpatialPoint(1, 0),
          maxSpeedPct: 60,
          rearDistanceMm: 150,
        );
        expect(spinOnly.arrived, isFalse);
        expect(spinOnly.command.leftPct, greaterThan(0));
        expect(spinOnly.command.rightPct, lessThan(0));
      },
    );

    testWidgets(
      'RobotHomeScreen hides SpatialMapOverlay at rest and shows in SLAM',
      (tester) async {
        final callLog = <String>[];
        final fakeCamera = _FakeDualCameraService(callLog);
        final fakeSpatial = _FakeArkitSpatialService(callLog);
        final fakeAudio = _FakeLiveAudioService();
        final fakeLive = _FakeGeminiLiveService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dualCameraServiceProvider.overrideWithValue(fakeCamera),
              arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
              liveAudioServiceProvider.overrideWithValue(fakeAudio),
              geminiLiveServiceProvider.overrideWithValue(fakeLive),
              memoryRepositoryProvider.overrideWithValue(memRepo),
            ],
            child: const MaterialApp(home: RobotHomeScreen()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 80));

        expect(find.byType(SpatialMapOverlay), findsNothing);

        final ctx = tester.element(find.byType(RobotHomeScreen));
        final container = ProviderScope.containerOf(ctx);
        await container
            .read(robotControllerProvider.notifier)
            .startSpatialExploration();
        await tester.pump();

        expect(find.byType(SpatialMapOverlay), findsOneWidget);
        await fakeCamera.dispose();
        await fakeSpatial.dispose();
        await fakeAudio.dispose();
      },
    );

    test(
      'PathPlanner snaps obstacle start, guards bounds & unhealthy sensor',
      () {
        final grid = OccupancyGrid.empty(width: 20, height: 20);
        // 中央 (10,10) 付近に単一障害物セルを置き、start が膨張領域内に入る状況を作る
        grid.cells[10 * grid.width + 10] = OccupancyGrid.cellOccupied;
        final path = PathPlanner.findPath(
          grid,
          start: grid.gridToWorld(10, 10),
          goal: grid.gridToWorld(15, 15),
        );
        expect(path, isNotEmpty);

        // 全周囲が障害物で脱出不能なら空経路
        final trapped = OccupancyGrid.empty(width: 10, height: 10);
        trapped.cells.fillRange(
          0,
          trapped.cells.length,
          OccupancyGrid.cellOccupied,
        );
        expect(
          PathPlanner.findPath(
            trapped,
            start: trapped.gridToWorld(5, 5),
            goal: trapped.gridToWorld(8, 8),
          ),
          isEmpty,
        );

        // センサー不健全時は前方・後方障害物が遠くても fail-closed 停止 (rearYaw=0 -> -Z 方向)
        final drive = PathPlanner.computeWaypointDriveCommand(
          pose: const SpatialPose(
            trackingState: SpatialTrackingState.normal,
          ),
          target: const SpatialPoint(0, -1),
          maxSpeedPct: 60,
          leadingSensorHealthy: false,
        );
        expect(drive.command, MotorCommand.stop);
        expect(drive.arrived, isFalse);
      },
    );

    test(
      'RobotController handles camera interrupt, tool order & unknown dir',
      () async {
        final binding = TestWidgetsFlutterBinding.ensureInitialized();
        const sensorsCh = MethodChannel(
          'dev.fluttercommunity.plus/sensors/method',
        );
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          sensorsCh,
          (_) async => null,
        );
        addTearDown(
          () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
            sensorsCh,
            null,
          ),
        );

        final log = <String>[];
        final fakeCamera = _FakeDualCameraService(log);
        final fakeSpatial = _FakeArkitSpatialService(log);
        final fakeAudio = _FakeLiveAudioService();
        final fakeLive = _FakeGeminiLiveService();
        final fakeBle = _FakeBleRobotService();
        final memRepo = MemoryRepository(InMemoryKeyValueStore());

        final container = ProviderContainer(
          overrides: [
            dualCameraServiceProvider.overrideWithValue(fakeCamera),
            arkitSpatialServiceProvider.overrideWithValue(fakeSpatial),
            liveAudioServiceProvider.overrideWithValue(fakeAudio),
            geminiLiveServiceProvider.overrideWithValue(fakeLive),
            bleServiceProvider.overrideWithValue(fakeBle),
            memoryRepositoryProvider.overrideWithValue(memRepo),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await fakeCamera.dispose();
          await fakeSpatial.dispose();
          await fakeAudio.dispose();
          await fakeLive.dispose();
          await fakeBle.dispose();
        });

        final ctrl = container.read(robotControllerProvider.notifier);
        await Future<void>.delayed(const Duration(milliseconds: 40));

        // 1. 追従中にカメラ中断が起きたら追従OFFかつ即停止指令を送る
        await ctrl.setFollowMode(FollowMode.face);
        expect(
          container.read(robotControllerProvider).followMode,
          FollowMode.face,
        );
        fakeBle.motorLog.clear();
        fakeCamera.emitFace(
          const FaceDetectionResult(
            detected: false,
            centerX: 0.5,
            centerY: 0.5,
            width: 0,
            height: 0,
            dualCameraActive: false,
            activeCamera: 'front',
            sessionInterrupted: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          container.read(robotControllerProvider).followMode,
          FollowMode.off,
        );
        expect(fakeBle.motorLog, isNotEmpty);
        expect(fakeBle.motorLog.last.left, 0);
        expect(fakeBle.motorLog.last.right, 0);

        // 2. 未知 direction は前進せずエラー返却
        fakeBle.motorLog.clear();
        fakeLive.emitToolCall(
          id: 'bad-dir',
          name: 'move_robot',
          args: const {'direction': 'sideways_fly'},
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(
          fakeLive.toolResponses.last.result['queued'],
          isFalse,
        );
        expect(fakeBle.motorLog, isEmpty);

        // 3. 同一イベント内の move_robot -> stop_robot が直列実行され最終状態が停止になる
        fakeLive.emitToolCalls([
          const GeminiToolCall(
            id: 'seq-1',
            name: 'move_robot',
            args: {'direction': 'forward', 'duration_ms': 400},
          ),
          const GeminiToolCall(
            id: 'seq-2',
            name: 'stop_robot',
            args: {},
          ),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(fakeBle.motorLog, isNotEmpty);
        expect(fakeBle.motorLog.last.estop, isTrue);
        expect(fakeBle.motorLog.last.left, 0);
        expect(fakeBle.motorLog.last.right, 0);
      },
    );
  });
}

class _FakeDualCameraService(final List<String> log) extends DualCameraService {
  final _visionCtrl = StreamController<FaceDetectionResult>.broadcast();

  void emitFace(FaceDetectionResult face) => _visionCtrl.add(face);

  @override
  Stream<FaceDetectionResult> get visionStream => _visionCtrl.stream;

  @override
  Future<({bool dualActive, String activeCamera, bool lidarActive})> start({
    bool dualCamera = true,
    String preferredCamera = 'front',
  }) async {
    log.add('camera.start');
    return (
      dualActive: dualCamera,
      activeCamera: preferredCamera,
      lidarActive: false,
    );
  }

  @override
  Future<void> stop() async {
    log.add('camera.stop');
  }

  Future<void> dispose() => _visionCtrl.close();
}

class _FakeArkitSpatialService(
  final List<String> log, {
  final bool supported = false,
  final bool lidarMeshSupported = false,
}) extends ArkitSpatialService {
  final _spatialCtrl = StreamController<ArkitSpatialUpdate>.broadcast();
  int captureCount = 0;

  void emitUpdate(ArkitSpatialUpdate update) => _spatialCtrl.add(update);

  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _spatialCtrl.stream;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> isLiDARMeshSupported() async => lidarMeshSupported;

  @override
  Future<
    ({
      bool started,
      bool lidarMeshActive,
      bool meshClassificationActive,
      bool loadedSavedMap,
    })
  >
  start({bool loadSavedMap = true}) async {
    log.add('spatial.start');
    return (
      started: supported,
      lidarMeshActive: lidarMeshSupported,
      meshClassificationActive: false,
      loadedSavedMap: false,
    );
  }

  @override
  Future<void> stop() async {
    log.add('spatial.stop');
  }

  @override
  Future<Uint8List?> captureAnnotatedJpeg({
    List<SpatialWaypoint> waypoints = const [],
    double quality = 0.70,
  }) async {
    captureCount++;
    return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
  }

  Future<void> dispose() => _spatialCtrl.close();
}

class _FakeLiveAudioService() extends LiveAudioService {
  final _levelCtrl = StreamController<double>.broadcast();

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

  Future<void> dispose() => _levelCtrl.close();
}

class _FakeGeminiLiveService() extends GeminiLiveService {
  final _connCtrl = StreamController<bool>.broadcast();
  final _eventsCtrl = StreamController<GeminiLiveServerEvent>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final List<({String id, String name, Map<String, dynamic> result})>
  toolResponses = <({String id, String name, Map<String, dynamic> result})>[];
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

  void emitToolCalls(List<GeminiToolCall> calls) {
    _eventsCtrl.add(GeminiLiveServerEvent(toolCalls: calls));
  }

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
  void sendToolResponse({
    required String id,
    required String name,
    required Map<String, dynamic> result,
  }) {
    toolResponses.add((id: id, name: name, result: result));
  }

  @override
  Future<void> dispose() async {
    await _connCtrl.close();
    await _eventsCtrl.close();
    await _errCtrl.close();
  }
}

class _FakeBleRobotService() extends BleRobotService {
  final _statusCtrl = StreamController<BleConnectionStatus>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();
  final _telemCtrl = StreamController<BotTelemetry>.broadcast();
  final List<({int left, int right, bool estop, bool bypass})> motorLog =
      <({int left, int right, bool estop, bool bypass})>[];

  void emitTelemetry(BotTelemetry telem) => _telemCtrl.add(telem);

  @override
  Stream<BleConnectionStatus> get statusStream => _statusCtrl.stream;

  @override
  Stream<String> get errorStream => _errCtrl.stream;

  @override
  Stream<BotTelemetry> get telemetryStream => _telemCtrl.stream;

  @override
  void setDemoMode(bool demoMode) {}

  @override
  Future<void> sendMotor({
    required int leftPct,
    required int rightPct,
    bool bypassTofGuard = false,
    bool emergencyStop = false,
  }) async {
    motorLog.add((
      left: leftPct,
      right: rightPct,
      estop: emergencyStop,
      bypass: bypassTofGuard,
    ));
  }

  @override
  Future<void> dispose() async {
    await _statusCtrl.close();
    await _errCtrl.close();
    await _telemCtrl.close();
  }
}
