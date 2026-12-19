import 'package:ai_bot_app/domain/hide_and_seek.dart';
import 'package:material_ui/material_ui.dart';

/// かくれんぼモード稼働中のみ左上に表示するコンパクト操作・状況 HUD。
class const HideAndSeekOverlay({
  required final HideAndSeekState hideAndSeek,
  required final bool isDemoMode,
  required final bool isSpatialActive,
  required final VoidCallback onReadyNow,
  required final VoidCallback onExtendCountdown,
  required final VoidCallback onSimulateFound,
  required final VoidCallback onReturnHome,
  required final VoidCallback onPlayAgain,
  required final VoidCallback onStop,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (!hideAndSeek.isActive) {
      return const SizedBox.shrink();
    }

    final (accentColor, badgeText) = switch (hideAndSeek.phase) {
      HideAndSeekPhase.counting => (Colors.indigo, '🙈 かくれんぼ待機'),
      HideAndSeekPhase.searching => (Colors.deepOrange, '🔍 鬼が探索中'),
      HideAndSeekPhase.verifyingTarget => (Colors.purple, '🔎 本人確認中'),
      HideAndSeekPhase.celebratingNext => (Colors.pinkAccent, '🎉 次の人を探すよ'),
      HideAndSeekPhase.found =>
        hideAndSeek.foundSource == HideAndSeekFoundSource.none
            ? (Colors.amber.shade800, '⏰ タイムアップ')
            : (Colors.pink, '🎉 みーつけた！'),
      HideAndSeekPhase.returningHome => (Colors.teal, '🏠 ホーム帰還中'),
      HideAndSeekPhase.inactive => (Colors.grey, ''),
    };

    return Container(
      key: const Key('hide_and_seek_overlay'),
      constraints: const BoxConstraints(maxWidth: 236),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.85),
          width: 1.3,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeText,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              GestureDetector(
                key: const Key('hide_and_seek_stop_btn'),
                onTap: onStop,
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close, size: 16, color: Colors.white70),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...switch (hideAndSeek.phase) {
            HideAndSeekPhase.counting => _buildCountingBody(hideAndSeek),
            HideAndSeekPhase.searching ||
            HideAndSeekPhase.verifyingTarget => _buildSearchingBody(
              hideAndSeek,
              isDemoMode: isDemoMode,
            ),
            HideAndSeekPhase.celebratingNext => _buildCelebratingNextBody(
              hideAndSeek,
            ),
            HideAndSeekPhase.found => _buildFoundBody(
              hideAndSeek,
              isSpatialActive: isSpatialActive,
            ),
            HideAndSeekPhase.returningHome => _buildReturningBody(),
            HideAndSeekPhase.inactive => const <Widget>[],
          },
        ],
      ),
    );
  }

  List<Widget> _buildCountingBody(HideAndSeekState hs) {
    final canExtend = hs.extensionCount < HideAndSeekState.maxExtensions;
    return [
      Text(
        hs.waitingForReadyReply
            ? 'もーいいかーい？'
            : 'あと ${hs.countdownRemainingSec} 秒で探しにいくよ',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          _HudChipButton(
            buttonKey: const Key('hide_and_seek_ready_btn'),
            label: 'もういいよ！',
            color: Colors.deepOrange,
            onTap: onReadyNow,
          ),
          if (canExtend)
            _HudChipButton(
              buttonKey: const Key('hide_and_seek_extend_btn'),
              label: '+5秒待つ',
              color: Colors.blueGrey,
              onTap: onExtendCountdown,
            ),
        ],
      ),
    ];
  }

  List<Widget> _buildSearchingBody(
    HideAndSeekState hs, {
    required bool isDemoMode,
  }) {
    final countSuffix = hs.targetCount > 1
        ? ' (${hs.foundCount}/${hs.targetCount}人)'
        : '';
    return [
      Text(
        hs.phase == HideAndSeekPhase.verifyingTarget
            ? '探してる「${hs.targetDescription ?? '人'}」か確認中…'
            : '経過 ${hs.formattedClock}  ・  '
                  '巡回 ${hs.visitedFrontierCount}地点$countSuffix',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      if (hs.targetDescription != null) ...[
        const SizedBox(height: 2),
        Text(
          'ターゲット: ${hs.targetDescription}',
          style: const TextStyle(color: Colors.amberAccent, fontSize: 10),
        ),
      ],
      if (hs.activeFrontierTarget != null) ...[
        const SizedBox(height: 2),
        Text(
          '目標 (${hs.activeFrontierTarget!.x.toStringAsFixed(1)}, '
          '${hs.activeFrontierTarget!.z.toStringAsFixed(1)})m',
          style: const TextStyle(color: Colors.white70, fontSize: 10),
        ),
      ],
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (isDemoMode)
            _HudChipButton(
              buttonKey: const Key('hide_and_seek_demo_found_btn'),
              label: '発見テスト',
              color: Colors.pink,
              onTap: onSimulateFound,
            ),
          _HudChipButton(
            label: 'やめる',
            color: Colors.blueGrey,
            onTap: onStop,
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildCelebratingNextBody(HideAndSeekState hs) {
    return [
      Text(
        '${hs.foundCount}人目みーつけた！次を探しに行くよ！',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (hs.targetCount > 1) ...[
        const SizedBox(height: 2),
        Text(
          '進行状況: ${hs.foundCount}/${hs.targetCount}人 発見',
          style: const TextStyle(color: Colors.white70, fontSize: 10),
        ),
      ],
      const SizedBox(height: 6),
      _HudChipButton(
        label: 'やめる',
        color: Colors.blueGrey,
        onTap: onStop,
      ),
    ];
  }

  List<Widget> _buildFoundBody(
    HideAndSeekState hs, {
    required bool isSpatialActive,
  }) {
    final isTimedOut = hs.foundSource == HideAndSeekFoundSource.none;
    return [
      Text(
        isTimedOut
            ? '見つからなかったよ（${hs.formattedElapsedTime}）'
            : '発見タイム: ${hs.formattedElapsedTime}',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (hs.foundLocationNote != null) ...[
        const SizedBox(height: 2),
        Text(
          '場所: ${hs.foundLocationNote}',
          style: const TextStyle(color: Colors.white70, fontSize: 11),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (isSpatialActive)
            _HudChipButton(
              buttonKey: const Key('hide_and_seek_return_home_btn'),
              label: 'ホーム帰還',
              color: Colors.teal,
              onTap: onReturnHome,
            ),
          _HudChipButton(
            buttonKey: const Key('hide_and_seek_replay_btn'),
            label: 'もう一回',
            color: Colors.deepOrange,
            onTap: onPlayAgain,
          ),
          _HudChipButton(
            label: 'おわる',
            color: Colors.blueGrey,
            onTap: onStop,
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildReturningBody() {
    return [
      const Text(
        'スタート地点へ戻っています...',
        style: TextStyle(color: Colors.white, fontSize: 12),
      ),
    ];
  }
}

class const _HudChipButton({
  required final String label,
  required final Color color,
  required final VoidCallback onTap,
  final Key? buttonKey,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: buttonKey,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
