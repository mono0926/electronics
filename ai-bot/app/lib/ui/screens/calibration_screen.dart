import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// センサー校正（崖閾値・壁距離オフセット）とジャイロ直進トリム自動校正画面。
class const CalibrationScreen({super.key}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState() extends ConsumerState<CalibrationScreen> {
  int _wallTargetMm = 100;

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _runCliffCalibration(RobotController ctrl) async {
    final res = await ctrl.calibrateFloorAndCliff();
    _showMessage(res.message);
  }

  Future<void> _runStraightCalibration(RobotController ctrl) async {
    final res = await ctrl.calibrateStraightDriveTrim();
    _showMessage(res.message);
  }

  Future<void> _runWallCalibration(
    RobotController ctrl, {
    required bool isFront,
  }) async {
    final res = await ctrl.calibrateWallDistance(
      isFront: isFront,
      targetMm: _wallTargetMm,
    );
    _showMessage(res.message);
  }

  Future<void> _runReset(RobotController ctrl) async {
    final res = await ctrl.resetHardwareCalibration();
    _showMessage(res.message);
  }

  String _formatMm(int mm) =>
      (mm <= 0 || mm >= BleProtocol.invalidDistanceMm) ? '--' : '${mm}mm';

  String _formatSignedMm(int mm) => mm >= 0 ? '+${mm}mm' : '${mm}mm';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final telem = ref.watch(robotControllerProvider.select((u) => u.telemetry));
    final calib = ref.watch(
      robotControllerProvider.select((u) => u.calibration),
    );
    final supportsHw = ref.watch(
      robotControllerProvider.select((u) => u.supportsHardwareCalibration),
    );
    final running = ref.watch(
      robotControllerProvider.select((u) => u.calibrationRunning),
    );
    final statusText = ref.watch(
      robotControllerProvider.select((u) => u.calibrationStatusText),
    );
    final logs = ref.watch(
      robotControllerProvider.select((u) => u.calibrationLog),
    );
    final settings = ref.watch(
      robotControllerProvider.select((u) => u.settings),
    );
    final ctrl = ref.read(robotControllerProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('センサー・直進キャリブレーション'),
        actions: [
          if (running)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                key: const Key('calib_cancel_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                ),
                onPressed: ctrl.cancelCalibration,
                icon: const Icon(Icons.stop),
                label: const Text('緊急停止 / キャンセル'),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: running
                  ? colors.primaryContainer
                  : colors.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '現在値  F: ${_formatMm(telem.frontMm)}  '
                          'R: ${_formatMm(telem.rearMm)}  '
                          'CF: ${_formatMm(telem.cliffFrontMm)}  '
                          'CR: ${_formatMm(telem.cliffRearMm)}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (!supportsHw)
                          Chip(
                            label: const Text('ESP32 未対応ファーム（書込未保存）'),
                            backgroundColor: colors.errorContainer,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '保存中の校正値  '
                      '崖閾値 CF:${calib.cliffFrontStopMm}mm / '
                      'CR:${calib.cliffRearStopMm}mm  ・  '
                      '壁補正 F:${_formatSignedMm(calib.frontOffsetMm)} / '
                      'R:${_formatSignedMm(calib.rearOffsetMm)}',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (statusText.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (running) ...[
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              statusText,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '1. 水平・下向き崖センサー校正',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '平らな床に置いて実行すると、下向き ToF（CF / CR）の停止閾値と'
                      '端末の姿勢ゼロ点（抱っこ中判定）を同時に校正します。',
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      key: const Key('calib_cliff_btn'),
                      onPressed: running
                          ? null
                          : () => unawaited(_runCliffCalibration(ctrl)),
                      icon: const Icon(Icons.vertical_align_bottom),
                      label: const Text('平らな床で崖センサーを校正'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '2. 直進モータートリム自動校正（ジャイロ）',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '前方に 50cm 以上の空きスペースがある平らな床で実行してください。'
                      '短く前進→後退（最大 3 往復）してジャイロで曲がりを測定し、'
                      '左右トリム（現在 L:${settings.leftTrim.toStringAsFixed(2)} / '
                      'R:${settings.rightTrim.toStringAsFixed(2)}）を自動調整します。',
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      key: const Key('calib_straight_btn'),
                      onPressed: running
                          ? null
                          : () => unawaited(_runStraightCalibration(ctrl)),
                      icon: const Icon(Icons.straighten),
                      label: const Text('直進バランスを自動校正'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '3. 前後 ToF 壁距離オフセット校正（任意）',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '壁から基準距離（10cm 推奨）だけ離して正面に向けて静止させ、'
                      '前面・後面をそれぞれ個別に校正します。',
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('基準距離:'),
                        for (final mm in const [100, 150, 200])
                          ChoiceChip(
                            key: Key('calib_wall_target_$mm'),
                            label: Text('${mm ~/ 10}cm'),
                            selected: _wallTargetMm == mm,
                            onSelected: running
                                ? null
                                : (_) => setState(() => _wallTargetMm = mm),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('calib_front_wall_btn'),
                          onPressed: running
                              ? null
                              : () => unawaited(
                                  _runWallCalibration(ctrl, isFront: true),
                                ),
                          icon: const Icon(Icons.arrow_upward),
                          label: const Text('前面を校正'),
                        ),
                        OutlinedButton.icon(
                          key: const Key('calib_rear_wall_btn'),
                          onPressed: running
                              ? null
                              : () => unawaited(
                                  _runWallCalibration(ctrl, isFront: false),
                                ),
                          icon: const Icon(Icons.arrow_downward),
                          label: const Text('後面を校正'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (logs.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('実行ログ', style: theme.textTheme.labelLarge),
                      const SizedBox(height: 4),
                      for (final line in logs.reversed.take(8))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(line, style: theme.textTheme.bodySmall),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('calib_reset_btn'),
                onPressed: running ? null : () => unawaited(_runReset(ctrl)),
                icon: const Icon(Icons.restart_alt),
                label: const Text('センサー校正を初期値へリセット'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
