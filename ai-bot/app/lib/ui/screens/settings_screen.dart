import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
import 'package:ai_bot_app/ui/screens/calibration_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class const SettingsScreen({super.key}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState() extends ConsumerState<SettingsScreen> {
  late TextEditingController _apiKeyCtrl;
  late TextEditingController _tokenCtrl;
  late TextEditingController _modelCtrl;
  late TextEditingController _blePinCtrl;
  late TextEditingController _enrollFaceNameCtrl;
  late TextEditingController _githubTokenCtrl;
  late TextEditingController _githubRepoCtrl;
  bool _showApiKey = false;
  bool _showToken = false;
  bool _showBlePin = false;
  bool _showGithubToken = false;
  bool _enrollingFace = false;
  bool _testingGitHub = false;
  final Set<String> _filingGapIds = <String>{};
  String? _githubRepoError;
  String? _githubTestMessage;
  bool? _githubTestOk;

  @override
  void initState() {
    super.initState();
    final s = ref.read(robotControllerProvider).settings;
    _apiKeyCtrl = TextEditingController(text: s.apiKey);
    _tokenCtrl = TextEditingController(text: s.ephemeralToken);
    _modelCtrl = TextEditingController(text: s.modelName);
    _blePinCtrl = TextEditingController(text: s.blePin);
    _enrollFaceNameCtrl = TextEditingController();
    _githubTokenCtrl = TextEditingController(text: s.githubToken);
    _githubRepoCtrl = TextEditingController(
      text: s.githubRepo.isEmpty ? 'mono0926/electronics' : s.githubRepo,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(robotControllerProvider.notifier).refreshEnrolledFaces(),
        );
      }
    });
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _tokenCtrl.dispose();
    _modelCtrl.dispose();
    _blePinCtrl.dispose();
    _enrollFaceNameCtrl.dispose();
    _githubTokenCtrl.dispose();
    _githubRepoCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveTextFields() async {
    final ctrl = ref.read(robotControllerProvider.notifier);
    final current = ref.read(robotControllerProvider).settings;
    final nextPin = _blePinCtrl.text.trim();
    final nextRepo = _githubRepoCtrl.text.trim();
    if (nextRepo.isNotEmpty && !RobotSettings.isValidGitHubRepo(nextRepo)) {
      setState(
        () => _githubRepoError = 'owner/repo 形式で入力してください',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('GitHub リポジトリは「owner/repo」形式で入力してください'),
          ),
        );
      }
      return;
    }
    if (_githubRepoError != null) {
      setState(() => _githubRepoError = null);
    }
    await ctrl.updateSettings(
      current.copyWith(
        apiKey: _apiKeyCtrl.text.trim(),
        ephemeralToken: _tokenCtrl.text.trim(),
        modelName: _modelCtrl.text.trim().isEmpty
            ? 'gemini-4-live'
            : _modelCtrl.text.trim(),
        blePin: nextPin.length >= 4 ? nextPin : BleProtocol.defaultBlePin,
        githubToken: _githubTokenCtrl.text.trim(),
        githubRepo: nextRepo.isEmpty ? 'mono0926/electronics' : nextRepo,
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('設定を保存しました')),
      );
    }
  }

  Future<void> _enrollFace(RobotController ctrl) async {
    if (_enrollingFace) {
      return;
    }
    setState(() => _enrollingFace = true);
    try {
      final res = await ctrl.enrollCurrentFace(_enrollFaceNameCtrl.text);
      if (!mounted) {
        return;
      }
      if (res.enrolled) {
        _enrollFaceNameCtrl.clear();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _enrollingFace = false);
      }
    }
  }

  Future<void> _testGitHub(RobotController ctrl) async {
    if (_testingGitHub) {
      return;
    }
    final nextRepo = _githubRepoCtrl.text.trim();
    if (nextRepo.isNotEmpty && !RobotSettings.isValidGitHubRepo(nextRepo)) {
      setState(() {
        _githubRepoError = 'owner/repo 形式で入力してください';
        _githubTestOk = false;
        _githubTestMessage = 'GitHub リポジトリ形式が不正です';
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('GitHub リポジトリは「owner/repo」形式で入力してください'),
          ),
        );
      }
      return;
    }
    setState(() {
      _testingGitHub = true;
      _githubRepoError = null;
      _githubTestMessage = null;
      _githubTestOk = null;
    });
    try {
      final current = ref.read(robotControllerProvider).settings;
      await ctrl.updateSettings(
        current.copyWith(
          githubToken: _githubTokenCtrl.text.trim(),
          githubRepo: nextRepo.isEmpty ? 'mono0926/electronics' : nextRepo,
        ),
      );
      final res = await ctrl.testGitHubConnection();
      if (!mounted) {
        return;
      }
      setState(() {
        _githubTestOk = res.ok;
        _githubTestMessage = res.message;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _testingGitHub = false);
      }
    }
  }

  Future<void> _fileCapabilityGap(RobotController ctrl, String gapId) async {
    if (_filingGapIds.contains(gapId)) {
      return;
    }
    setState(() => _filingGapIds.add(gapId));
    try {
      final res = await ctrl.filePendingCapabilityGap(gapId);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _filingGapIds.remove(gapId));
      }
    }
  }

  Future<void> _confirmClearFacts(RobotController ctrl) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('記憶と会話履歴を消去しますか？'),
        content: const Text(
          '保存された記憶（エピソードや好み）と会話履歴が端末から完全に削除され、元に戻せません。'
          '覚えた特技・お気に入りスポット・思い出日記・絆・登録済みの顔は保持されます。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('消去する'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ctrl.clearFactsOnly();
    }
  }

  Future<void> _confirmFactoryReset(RobotController ctrl) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('全データを初期化しますか？'),
        content: const Text(
          '記憶・会話履歴・特技・お気に入りスポット・思い出日記・絆・登録済みの顔が'
          'すべて端末から完全に削除され、元に戻せません。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogCtx).colorScheme.error,
              foregroundColor: Theme.of(dialogCtx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('全消去する'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ctrl.clearAllMemories();
    }
  }

  Widget _buildSecretField({
    required Key fieldKey,
    required TextEditingController controller,
    required String labelText,
    required bool visible,
    required VoidCallback onToggleVisibility,
    String? helperText,
  }) => TextField(
    key: fieldKey,
    controller: controller,
    obscureText: !visible,
    decoration: InputDecoration(
      labelText: labelText,
      helperText: helperText,
      border: const OutlineInputBorder(),
      suffixIcon: IconButton(
        tooltip: visible ? '隠す' : '表示する',
        icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
        onPressed: onToggleVisibility,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(robotControllerProvider.select((u) => u.settings));
    final memories = ref.watch(
      robotControllerProvider.select((u) => u.memories),
    );
    final places = ref.watch(
      robotControllerProvider.select((u) => u.savedPlaces),
    );
    final bond = ref.watch(
      robotControllerProvider.select((u) => u.bond),
    );
    final bleStatus = ref.watch(
      robotControllerProvider.select((u) => u.bleStatus),
    );
    final bleBanner = ref.watch(
      robotControllerProvider.select(
        (u) => u.statusBanner.startsWith('BLE') ? u.statusBanner : '',
      ),
    );
    final enrolledFaces = ref.watch(
      robotControllerProvider.select((u) => u.enrolledFaceNames),
    );
    final learnedSkills = ref.watch(
      robotControllerProvider.select((u) => u.learnedSkills),
    );
    final diaryEntries = ref.watch(
      robotControllerProvider.select((u) => u.diaryEntries),
    );
    final isReflecting = ref.watch(
      robotControllerProvider.select((u) => u.isReflecting),
    );
    final spatial = ref.watch(
      robotControllerProvider.select((u) => u.spatial),
    );
    final capabilityGaps = ref.watch(
      robotControllerProvider.select((u) => u.capabilityGaps),
    );
    final calibration = ref.watch(
      robotControllerProvider.select((u) => u.calibration),
    );
    final ctrl = ref.read(robotControllerProvider.notifier);
    final ble = ref.read(bleServiceProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Bot 設定'),
        actions: [
          TextButton.icon(
            onPressed: _saveTextFields,
            icon: const Icon(Icons.save),
            label: const Text('保存'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SwitchListTile(
              title: const Text('デモモード（実機なしで動作・UIテスト）'),
              subtitle: const Text('パーツ未接続でも仮の ToF 距離と動作テストが行えます'),
              value: s.demoMode,
              onChanged: (v) =>
                  unawaited(ctrl.updateSettings(s.copyWith(demoMode: v))),
            ),
            SwitchListTile(
              title: const Text('前面＋背面超広角 デュアルカメラ同時利用'),
              subtitle: const Text(
                'iPhone 12 Pro AVCaptureMultiCamSession（発熱時は OFF で省電力）。\n'
                'クレードルには「画面左＝ノッチ、右＝L字Lightning」向きで装着してください。',
              ),
              value: s.dualCameraEnabled,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(dualCameraEnabled: v)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'キャラクター・顔デザイン',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final style in FaceStyle.values)
                          ChoiceChip(
                            label: Text(
                              '${style.profile.avatarEmoji} '
                              '${style.displayLabel}',
                            ),
                            selected: s.faceStyle == style,
                            onSelected: (_) {
                              if (s.faceStyle != style) {
                                unawaited(
                                  ctrl.updateSettings(
                                    s.copyWith(faceStyle: style),
                                  ),
                                );
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '声: ${s.faceStyle.profile.voiceSummary} / '
                    '${s.faceStyle.profile.toneSummary}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Divider(),
            Text(
              '子ども向け安全速度リミッター: ${s.maxSpeedPercent}%',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Slider(
              min: 30,
              max: 100,
              divisions: 14,
              value: s.maxSpeedPercent.toDouble(),
              label: '${s.maxSpeedPercent}%',
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(maxSpeedPercent: v.round())),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '左モータートリム: ${s.leftTrim.toStringAsFixed(2)}  /  '
                    '右モータートリム: ${s.rightTrim.toStringAsFixed(2)}',
                  ),
                ),
                TextButton(
                  key: const Key('reset_motor_trim_btn'),
                  onPressed: (s.leftTrim == 1.0 && s.rightTrim == 1.0)
                      ? null
                      : () => unawaited(
                          ctrl.updateSettings(
                            s.copyWith(leftTrim: 1, rightTrim: 1),
                          ),
                        ),
                  child: const Text('1.00 リセット'),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    min: 0.70,
                    divisions: 30,
                    value: s.leftTrim,
                    label: s.leftTrim.toStringAsFixed(2),
                    onChanged: (v) =>
                        unawaited(ctrl.updateSettings(s.copyWith(leftTrim: v))),
                  ),
                ),
                Expanded(
                  child: Slider(
                    min: 0.70,
                    divisions: 30,
                    value: s.rightTrim,
                    label: s.rightTrim.toStringAsFixed(2),
                    onChanged: (v) => unawaited(
                      ctrl.updateSettings(s.copyWith(rightTrim: v)),
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: OutlinedButton.icon(
                key: const Key('open_calibration_screen_btn'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CalibrationScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.tune),
                label: Text(
                  'センサー・直進キャリブレーション'
                  '（崖 CF:${calibration.cliffFrontStopMm} / '
                  'CR:${calibration.cliffRearStopMm}mm）',
                ),
              ),
            ),
            const Divider(),
            Text(
              'Gemini Live API 設定',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            _buildSecretField(
              fieldKey: const Key('gemini_api_key_field'),
              controller: _apiKeyCtrl,
              labelText: 'Gemini API Key（端末の SecureStorage に暗号化保存）',
              visible: _showApiKey,
              onToggleVisibility: () =>
                  setState(() => _showApiKey = !_showApiKey),
            ),
            const SizedBox(height: 8),
            _buildSecretField(
              fieldKey: const Key('gemini_token_field'),
              controller: _tokenCtrl,
              labelText: 'Ephemeral Token（任意・設定時は優先使用）',
              visible: _showToken,
              onToggleVisibility: () =>
                  setState(() => _showToken = !_showToken),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _modelCtrl,
              decoration: const InputDecoration(
                labelText: 'Live モデル名',
                hintText: 'gemini-4-live',
                border: OutlineInputBorder(),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('ウェイクワード待機（APIコスト ¥0）'),
              subtitle: Text(
                '端末内音声認識で「${s.faceStyle.profile.wakePrimaryWord}」と呼ぶと自動で会話開始',
              ),
              value: s.wakeWordEnabled,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(wakeWordEnabled: v)),
              ),
            ),
            const SizedBox(height: 12),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'AI Bot の記憶（端末内暗号化保存: ${memories.length}件）',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (memories.isNotEmpty)
                  TextButton.icon(
                    key: const Key('clear_all_memories_btn'),
                    onPressed: () => unawaited(_confirmClearFacts(ctrl)),
                    icon: const Icon(Icons.delete_sweep),
                    label: const Text('記憶を消去'),
                  ),
              ],
            ),
            if (memories.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'まだ長期記憶はありません。会話で名前や好きなものを話すと自動で覚えます。',
                ),
              )
            else
              for (final mem in memories)
                ListTile(
                  dense: true,
                  leading: Chip(label: Text(mem.category)),
                  title: Text(mem.content),
                  trailing: IconButton(
                    tooltip: 'この記憶を削除',
                    icon: const Icon(Icons.close),
                    onPressed: () => unawaited(ctrl.deleteMemoryById(mem.id)),
                  ),
                ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  key: const Key('factory_reset_memories_btn'),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () => unawaited(_confirmFactoryReset(ctrl)),
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: const Text(
                    '全データ初期化（記憶・特技・日記・顔登録を全消去）',
                  ),
                ),
              ],
            ),
            const Divider(),
            Text(
              'コンパニオン＆AI表現設定',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SwitchListTile(
              key: const Key('autonomous_life_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('自律ライフモード（生きた振る舞い）'),
              subtitle: const Text(
                '人を見つけた挨拶・きょろきょろ・居眠り・遊びの提案を自発的に行います',
              ),
              value: s.autonomousLifeEnabled,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(autonomousLifeEnabled: v)),
              ),
            ),
            SwitchListTile(
              key: const Key('proactive_video_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Proactive Video（視覚の自発声かけ）'),
              subtitle: const Text(
                '変化があったときだけ映像を送り、笑顔や手振りに自然に反応します',
              ),
              value: s.proactiveVideoEnabled,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(proactiveVideoEnabled: v)),
              ),
            ),
            SwitchListTile(
              key: const Key('sound_effects_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('非言語チャープ効果音'),
              subtitle: const Text(
                'なでなで・発見・ジェスチャー時に可愛い感情サウンドを鳴らします',
              ),
              value: s.soundEffectsEnabled,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(soundEffectsEnabled: v)),
              ),
            ),
            SwitchListTile(
              key: const Key('telemetry_hud_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('センサーHUD常時表示'),
              subtitle: const Text(
                'OFFにすると待機中の距離ピルを隠して顔を大きく見せます（危険時は自動表示）',
              ),
              value: s.showTelemetryHud,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(showTelemetryHud: v)),
              ),
            ),
            SwitchListTile(
              key: const Key('ambient_sound_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('環境音リアクション（拍手・くしゃみ・音楽等）'),
              subtitle: const Text(
                'オンデバイス SoundAnalysis で拍手や笑い声などに反応します',
              ),
              value: s.ambientSoundEnabled,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(ambientSoundEnabled: v)),
              ),
            ),
            SwitchListTile(
              key: const Key('night_mode_auto_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('暗所ナイトモード自動切替'),
              subtitle: const Text(
                'お部屋が暗くなると自動で優しいナイトライト表示と小声トーンに切り替えます',
              ),
              value: s.nightModeAutoEnabled,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(nightModeAutoEnabled: v)),
              ),
            ),
            SwitchListTile(
              key: const Key('reflection_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('熟考脳の思い出日記（Gemini Helium）'),
              subtitle: const Text(
                '会話や遊びを振り返って記憶の整理と今日の思い出日記を作成します',
              ),
              value: s.reflectionEnabled,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(reflectionEnabled: v)),
              ),
            ),
            const Divider(),
            Text(
              '絆＆お気に入りスポット（Lv.${bond.level} / ${bond.rankTitle}）',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: bond.levelProgress),
            const SizedBox(height: 6),
            Text(
              'XP: ${bond.xp}  ・  なでなで ${bond.petCount}回  ・  '
              'あそび ${bond.playCount}回  ・  会話 ${bond.conversationCount}回',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (places.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '覚えたスポットはまだありません。「ここをキッチンって覚えて」と話すか操作パネルから登録できます。',
                ),
              )
            else
              for (final place in places)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.place_outlined),
                  title: Text(place.name),
                  subtitle: Text(
                    '(${place.x.toStringAsFixed(2)}m, '
                    '${place.z.toStringAsFixed(2)}m)'
                    '${place.note.isEmpty ? '' : ' ・ ${place.note}'}',
                  ),
                  trailing: IconButton(
                    tooltip: 'このスポットを削除',
                    icon: const Icon(Icons.close),
                    onPressed: () =>
                        unawaited(ctrl.deleteSavedPlaceById(place.id)),
                  ),
                ),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'BLE デバイス接続（チャレンジ認証）',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed:
                      (s.demoMode ||
                          bleStatus == BleConnectionStatus.scanning ||
                          bleStatus == BleConnectionStatus.connecting)
                      ? null
                      : () {
                          if (bleStatus == BleConnectionStatus.connected) {
                            unawaited(ble.disconnect());
                          } else {
                            unawaited(ble.startScan());
                          }
                        },
                  icon:
                      (bleStatus == BleConnectionStatus.scanning ||
                          bleStatus == BleConnectionStatus.connecting)
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          bleStatus == BleConnectionStatus.connected
                              ? Icons.link_off
                              : Icons.bluetooth_searching,
                        ),
                  label: Text(switch (bleStatus) {
                    BleConnectionStatus.scanning => 'スキャン中...',
                    BleConnectionStatus.connecting => '接続中...',
                    BleConnectionStatus.connected => '切断',
                    BleConnectionStatus.demo ||
                    BleConnectionStatus.disconnected => 'スキャン',
                  }),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _buildSecretField(
              fieldKey: const Key('ble_pin_field'),
              controller: _blePinCtrl,
              labelText: 'BLE 認証 PIN（4〜16文字・初期値 202612）',
              helperText: 'ESP32 シリアルの p<PIN> で変更した値と一致させて保存してください',
              visible: _showBlePin,
              onToggleVisibility: () =>
                  setState(() => _showBlePin = !_showBlePin),
            ),
            StreamBuilder<List<DiscoveredBotDevice>>(
              stream: ble.devicesStream,
              builder: (context, snapshot) {
                final devices = snapshot.data ?? const [];
                if (devices.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      bleBanner.isNotEmpty
                          ? bleBanner
                          : 'デモモードを OFF にして「スキャン」を押すと AI-Bot-ESP32 を検索します',
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final d in devices)
                      ListTile(
                        leading: const Icon(Icons.smart_toy),
                        title: Text(d.name),
                        subtitle: Text('${d.id} (${d.rssi} dBm)'),
                        trailing: FilledButton(
                          onPressed: () {
                            ble.setAuthPin(_blePinCtrl.text.trim());
                            unawaited(ble.connect(d.device));
                          },
                          child: const Text('接続'),
                        ),
                      ),
                  ],
                );
              },
            ),
            const Divider(),
            Text(
              '家族の顔登録（オンデバイス識別）',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              '・オンデバイス Vision の特徴量のみを端末内へ保存します（クラウド送信なし・iCloud バックアップ除外）。\n'
              '・あくまで呼びかけ等のパーソナライズ用途であり、セキュリティ認証機能ではありません。\n'
              '・本名ではなくニックネーム（「パパ」「ママ」など）での登録を推奨します。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('enroll_face_name_field'),
                    controller: _enrollFaceNameCtrl,
                    maxLength: 24,
                    buildCounter:
                        (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                    decoration: const InputDecoration(
                      labelText: '登録する名前',
                      hintText: '例: パパ、ママ',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const Key('enroll_face_btn'),
                  onPressed: _enrollingFace
                      ? null
                      : () => unawaited(_enrollFace(ctrl)),
                  icon: _enrollingFace
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.face_retouching_natural),
                  label: const Text('今の顔を登録'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (enrolledFaces.isEmpty)
              Text(
                '登録済みの顔はまだありません。前面カメラに顔が映る状態で名前を入力して登録できます。',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final name in enrolledFaces)
                    InputChip(
                      avatar: const Icon(Icons.person, size: 16),
                      label: Text(name),
                      onDeleted: () => unawaited(ctrl.deleteEnrolledFace(name)),
                    ),
                ],
              ),
            const Divider(),
            Text(
              '覚えた特技（${learnedSkills.length}件）',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (learnedSkills.isEmpty)
              Text(
                'まだ覚えた特技はありません。会話で新しい動きを教えてあげるとここに並びます。',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final skill in learnedSkills)
                    InputChip(
                      avatar: Text(skill.plan.thoughtEmoji),
                      label: Text(skill.name),
                      tooltip: skill.description.isEmpty
                          ? 'タップして実演'
                          : skill.description,
                      onPressed: () => unawaited(
                        ctrl.performLearnedSkill(skill.name).then((ok) {
                          if (!context.mounted) {
                            return;
                          }
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? '特技「${skill.name}」を実演します'
                                    : '「${skill.name}」を実行できませんでした',
                              ),
                            ),
                          );
                        }),
                      ),
                      onDeleted: () =>
                          unawaited(ctrl.deleteLearnedSkillById(skill.id)),
                    ),
                ],
              ),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '思い出日記（${diaryEntries.length}件）',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: s.reflectionEnabled
                      ? '今日の思い出を振り返って日記を作成します'
                      : '設定で「熟考脳の思い出日記」がオフのため無効です',
                  child: FilledButton.tonalIcon(
                    key: const Key('generate_diary_btn'),
                    onPressed: (!s.reflectionEnabled || isReflecting)
                        ? null
                        : () => unawaited(ctrl.runBackgroundReflection()),
                    icon: isReflecting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.menu_book),
                    label: Text(
                      isReflecting
                          ? '執筆中...'
                          : (s.reflectionEnabled ? '今すぐ日記を書く' : '日記機能オフ'),
                    ),
                  ),
                ),
              ],
            ),
            if (!s.reflectionEnabled) ...[
              const SizedBox(height: 4),
              Text(
                '※「熟考脳の思い出日記」スイッチを ON にすると作成できます。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 6),
            if (diaryEntries.isEmpty)
              Text(
                'まだ日記はありません。「今すぐ日記を書く」で今日の思い出を振り返ります。',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              for (final entry in diaryEntries.reversed)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Text(
                    entry.dateKey,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  title: Text(entry.title),
                  subtitle: Text(
                    entry.summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            const Divider(),
            Text(
              '永続空間マップ（ARWorldMap）& 自己進化・GitHub 自動起票',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  spatial.hasSavedWorldMap ? Icons.map : Icons.map_outlined,
                  size: 18,
                  color: spatial.hasSavedWorldMap ? Colors.green : Colors.grey,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    spatial.hasSavedWorldMap
                        ? (spatial.relocalizedFromSavedMap
                              ? 'お部屋マップ: 保存済み（再ローカライズ済）'
                              : 'お部屋マップ: 保存済み')
                        : 'お部屋マップ: 未保存',
                  ),
                ),
                if (spatial.hasSavedWorldMap)
                  TextButton.icon(
                    onPressed: () => unawaited(ctrl.clearSavedWorldMap()),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('マップを削除'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _buildSecretField(
              fieldKey: const Key('github_token_field'),
              controller: _githubTokenCtrl,
              labelText: 'GitHub PAT（Issues: Read and write）',
              visible: _showGithubToken,
              onToggleVisibility: () =>
                  setState(() => _showGithubToken = !_showGithubToken),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('github_repo_field'),
              controller: _githubRepoCtrl,
              onChanged: (_) {
                if (_githubRepoError != null) {
                  setState(() => _githubRepoError = null);
                }
              },
              decoration: InputDecoration(
                labelText: 'GitHub リポジトリ（owner/repo）',
                hintText: 'mono0926/electronics',
                errorText: _githubRepoError,
                border: const OutlineInputBorder(),
              ),
            ),
            SwitchListTile(
              key: const Key('auto_file_gap_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('未対応アクションを自動起票'),
              subtitle: const Text(
                'できなかった要望を記録し、認証設定済みなら GitHub Issue へ自動起票します',
              ),
              value: s.autoFileCapabilityGap,
              onChanged: (v) => unawaited(
                ctrl.updateSettings(s.copyWith(autoFileCapabilityGap: v)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '※ ON にすると公開リポジトリへ自動起票されます（10分あたり最大2件）。家族名・トークンは自動伏せ字化されます。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Row(
              children: [
                OutlinedButton.icon(
                  key: const Key('github_test_btn'),
                  onPressed: _testingGitHub
                      ? null
                      : () => unawaited(_testGitHub(ctrl)),
                  icon: _testingGitHub
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.verified_outlined),
                  label: const Text('接続テスト'),
                ),
                if (_githubTestMessage != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _githubTestMessage!,
                      style: TextStyle(
                        fontSize: 12,
                        color: _githubTestOk == true
                            ? Colors.green
                            : Colors.redAccent,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            if (capabilityGaps.isEmpty)
              Text(
                '未対応アクションの進化メモはまだありません。',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              for (final gap in capabilityGaps.reversed)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: gap.isFiled
                      ? Chip(
                          label: Text('#${gap.issueNumber ?? 0}'),
                          visualDensity: VisualDensity.compact,
                        )
                      : const Icon(Icons.pending_actions_outlined),
                  title: Text(gap.title),
                  subtitle: gap.userRequest.isEmpty
                      ? null
                      : Text(
                          gap.userRequest,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!gap.isFiled)
                        TextButton(
                          onPressed: _filingGapIds.contains(gap.id)
                              ? null
                              : () => unawaited(
                                  _fileCapabilityGap(ctrl, gap.id),
                                ),
                          child: Text(
                            _filingGapIds.contains(gap.id) ? '起票中...' : '起票',
                          ),
                        ),
                      IconButton(
                        tooltip: '削除',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () =>
                            unawaited(ctrl.deleteCapabilityGapById(gap.id)),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
