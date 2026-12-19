import 'dart:async';

import 'package:ai_bot_app/application/robot_controller.dart';
import 'package:ai_bot_app/data/ble_robot_service.dart';
import 'package:ai_bot_app/domain/ble_protocol.dart';
import 'package:ai_bot_app/domain/robot_state.dart';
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
  bool _showApiKey = false;
  bool _showToken = false;
  bool _showBlePin = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(robotControllerProvider).settings;
    _apiKeyCtrl = TextEditingController(text: s.apiKey);
    _tokenCtrl = TextEditingController(text: s.ephemeralToken);
    _modelCtrl = TextEditingController(text: s.modelName);
    _blePinCtrl = TextEditingController(text: s.blePin);
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _tokenCtrl.dispose();
    _modelCtrl.dispose();
    _blePinCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveTextFields() async {
    final ctrl = ref.read(robotControllerProvider.notifier);
    final current = ref.read(robotControllerProvider).settings;
    final nextPin = _blePinCtrl.text.trim();
    await ctrl.updateSettings(
      current.copyWith(
        apiKey: _apiKeyCtrl.text.trim(),
        ephemeralToken: _tokenCtrl.text.trim(),
        modelName: _modelCtrl.text.trim().isEmpty
            ? 'gemini-4-live'
            : _modelCtrl.text.trim(),
        blePin: nextPin.length >= 4 ? nextPin : BleProtocol.defaultBlePin,
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('設定を保存しました')),
      );
    }
  }

  Future<void> _confirmClearMemories(RobotController ctrl) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('すべての記憶を消去しますか？'),
        content: const Text(
          'AI Bot が覚えているエピソードや好みが端末から完全に削除され、元に戻せません。',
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
                Text(
                  'AI Bot の記憶（端末内暗号化保存: ${memories.length}件）',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (memories.isNotEmpty)
                  TextButton.icon(
                    key: const Key('clear_all_memories_btn'),
                    onPressed: () => unawaited(_confirmClearMemories(ctrl)),
                    icon: const Icon(Icons.delete_sweep),
                    label: const Text('すべて消去'),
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
                Text(
                  'BLE デバイス接続（チャレンジ認証）',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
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
          ],
        ),
      ),
    );
  }
}
