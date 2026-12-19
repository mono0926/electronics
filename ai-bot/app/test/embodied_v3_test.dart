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
import 'package:ai_bot_app/ui/screens/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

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
      'ReflectionBrain builds Gemini 4 Hydrogen payload without deprecated '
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
          contains('models/gemini-4-hydrogen:generateContent'),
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
  });

  group('V3 platform channel contracts & SettingsRepository', () {
    test(
      'AmbientSoundService setEnabled & soundStream event parsing',
      () async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const methodCh = MethodChannel('ai_bot/wake_word');
        const eventCh = EventChannel('ai_bot/ambient_sound_events');
        final calls = <MethodCall>[];
        messenger
          ..setMockMethodCallHandler(methodCh, (call) async {
            calls.add(call);
            return null;
          })
          ..setMockStreamHandler(
            eventCh,
            MockStreamHandler.inline(
              onListen: (args, events) {
                events.success({
                  'identifier': 'finger_snapping',
                  'category': '',
                  'confidence': 0.88,
                });
              },
            ),
          );
      addTearDown(() {
        messenger
          ..setMockMethodCallHandler(methodCh, null)
          ..setMockStreamHandler(eventCh, null);
      });

      final svc = AmbientSoundService();
      await svc.setEnabled(enabled: true);
      expect(calls.length, 1);
      expect(calls.first.method, 'setAmbientSoundEnabled');
      expect(calls.first.arguments, {'enabled': true});

      final ev = await svc.soundStream.first;
      expect(ev.category, AmbientSoundCategory.snap);
      expect(ev.rawIdentifier, 'finger_snapping');
      expect(ev.confidence, closeTo(0.88, 0.001));
    });

    test('DeviceEnvService currentEnvironment & envStream parsing', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const methodCh = MethodChannel('ai_bot/thermal');
      const eventCh = EventChannel('ai_bot/device_env_events');
      messenger
        ..setMockMethodCallHandler(methodCh, (call) async {
          if (call.method == 'getDeviceEnvironment') {
            return {
              'batteryLevel': 0.72,
              'batteryState': 'charging',
              'screenBrightness': 0.4,
            };
          }
          return null;
        })
        ..setMockStreamHandler(
          eventCh,
          MockStreamHandler.inline(
            onListen: (args, events) {
              events.success({
                'batteryLevel': 0.15,
                'batteryState': 'unplugged',
                'screenBrightness': 0.2,
              });
            },
          ),
        );
      addTearDown(() {
        messenger
          ..setMockMethodCallHandler(methodCh, null)
          ..setMockStreamHandler(eventCh, null);
      });

      final svc = DeviceEnvService();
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
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const methodCh = MethodChannel('ai_bot/spatial');
        const eventCh = EventChannel('ai_bot/spatial_events');
        final calls = <MethodCall>[];
        messenger
          ..setMockMethodCallHandler(methodCh, (call) async {
            calls.add(call);
            return switch (call.method) {
              'saveWorldMap' => {'saved': true, 'reason': null},
              'hasSavedWorldMap' => true,
              _ => null,
            };
          })
          ..setMockStreamHandler(
            eventCh,
            MockStreamHandler.inline(
              onListen: (args, events) {
                events
                  ..success({
                    'trackingState': 'normal',
                    'lidarMeshActive': true,
                    'gridWidth': 2,
                    'gridHeight': 2,
                    'cellSizeM': 0.1,
                    'originX': -0.1,
                    'originZ': -0.1,
                    'gridBytes': Uint8List.fromList([1, 2, 1, 2]),
                    'semanticGridBytes': Uint8List.fromList([1, 3, 1, 4]),
                    'worldMappingStatus': 'mapped',
                    'relocalizedFromSavedMap': true,
                    'hasSavedWorldMap': true,
                    'recognizedPersonName': 'タロウ',
                  })
                  ..success({
                    'trackingState': 'normal',
                    'worldMappingStatus': 'extending',
                  });
              },
            ),
          );
        addTearDown(() {
          messenger
            ..setMockMethodCallHandler(methodCh, null)
            ..setMockStreamHandler(eventCh, null);
        });

        final svc = ArkitSpatialService();
        final updates = await svc.spatialStream.take(2).toList();
        expect(updates[0].gridUpdated, isTrue);
        expect(updates[0].grid?.semanticAt(1, 0), SemanticCellType.table);
        expect(updates[0].grid?.semanticAt(1, 1), SemanticCellType.seat);
        expect(updates[0].worldMappingStatus, WorldMappingStatus.mapped);
        expect(updates[0].relocalizedFromSavedMap, isTrue);
        expect(updates[0].hasSavedWorldMap, isTrue);
        expect(updates[0].recognizedPersonName, 'タロウ');

        expect(updates[1].gridUpdated, isFalse);
        expect(updates[1].grid, isNotNull);
        expect(updates[1].worldMappingStatus, WorldMappingStatus.extending);

        expect((await svc.saveWorldMap()).saved, isTrue);
        expect(await svc.hasSavedWorldMap(), isTrue);
        await svc.clearSavedWorldMap();
        expect(
          calls.map((c) => c.method),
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
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const methodCh = MethodChannel('ai_bot/camera');
        const eventCh = EventChannel('ai_bot/vision_events');
        final calls = <MethodCall>[];
        messenger
          ..setMockMethodCallHandler(methodCh, (call) async {
            calls.add(call);
            return switch (call.method) {
              'enrollFace' => {
                'enrolled': true,
                'sampleCount': 2,
                'names': ['タロウ'],
              },
              'listEnrolledFaces' => ['タロウ'],
              'deleteEnrolledFace' => <String>[],
              _ => null,
            };
          })
          ..setMockStreamHandler(
            eventCh,
            MockStreamHandler.inline(
              onListen: (args, events) {
                events.success({
                  'detected': true,
                  'cx': 0.4,
                  'cy': 0.5,
                  'width': 0.25,
                  'height': 0.3,
                  'ambientBrightness': 0.12,
                  'bodyPose': 'arms_raised',
                  'recognizedPersonName': 'タロウ',
                  'recognizedPersonConfidence': 0.91,
                });
              },
            ),
          );
        addTearDown(() {
          messenger
            ..setMockMethodCallHandler(methodCh, null)
            ..setMockStreamHandler(eventCh, null);
        });

        final svc = DualCameraService();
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
          calls.map((c) => c.method),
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
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const methodCh = MethodChannel('ai_bot/audio');
      MethodCall? captured;
      messenger.setMockMethodCallHandler(methodCh, (call) async {
        captured = call;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(methodCh, null));

      final svc = LiveAudioService();
      await svc.playCustomMelody(
        notes: const [
          CustomToneNote(startHz: 440, endHz: 660, durationMs: 250, gain: 0.7),
        ],
        persona: 'cat',
      );
      expect(captured?.method, 'playCustomMelody');
      final args = captured?.arguments as Map<Object?, Object?>;
      expect(args['persona'], 'cat');
      final notes = args['notes']! as List<Object?>;
      expect(notes.length, 1);
      final note = notes.first! as Map<Object?, Object?>;
      expect(note['startHz'], 440.0);
      expect(note['endHz'], 660.0);
      expect(note['durationSec'], closeTo(0.25, 0.001));
      expect(note['gain'], closeTo(0.7, 0.001));
    });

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
      'recognized person greeting, and cliff-blocked timed drive safety',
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

        // 6. 段差検知時は _performTimedDrive が非ゼロのモーター指令を 1 件も送らない
        ble.motorLog.clear();
        ble.emitTelemetry(
          const BotTelemetry(
            frontMm: 900,
            rearMm: 900,
            safetyFlags: BleProtocol.flagCliffFront,
            uptime100ms: 10,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await ctrl.performCustomBehavior(
          CustomBehaviorPlan.fromMap({
            'name': '段差テスト走行',
            'steps': [
              {
                'type': 'drive_arc',
                'left_pct': 50,
                'right_pct': 50,
                'duration_ms': 250,
              },
            ],
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(
          ble.motorLog.where((m) => m.leftPct != 0 || m.rightPct != 0),
          isEmpty,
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
  bool hasSaved = false;

  @override
  Stream<ArkitSpatialUpdate> get spatialStream => _ctrl.stream;
  @override
  Future<bool> isSupported() async => true;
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
    loadedSavedMap: false,
  );
  @override
  Future<({bool saved, String? reason})> saveWorldMap() async {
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
    return ReflectionBrainService.generateOfflineDiary(
      assistantName: assistantName,
      memory: memory,
      enrolledFamilyNames: enrolledFamilyNames,
      now: now,
    );
  }
}
