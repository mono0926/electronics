import 'package:ai_bot_app/domain/play_activity.dart';
import 'package:material_ui/material_ui.dart';

/// 遊びアクティビティ稼働中のみ左上に表示するコンパクト HUD。
class const PlayActivityOverlay({
  required final PlayActivityState playActivity,
  required final void Function(RpsHand hand) onPlayRps,
  required final VoidCallback onDarumaTouch,
  required final VoidCallback onCaptureShowAndTell,
  required final VoidCallback onStop,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (!playActivity.isActive) {
      return const SizedBox.shrink();
    }

    final (accent, emoji) = switch (playActivity.type) {
      PlayActivityType.rockPaperScissors => (Colors.amber.shade800, '✊'),
      PlayActivityType.redLightGreenLight => (Colors.deepOrange, '🙈'),
      PlayActivityType.showAndTell => (Colors.teal, '🔍'),
      PlayActivityType.danceParty => (Colors.pink, '🎵'),
      PlayActivityType.none => (Colors.grey, ''),
    };

    return Container(
      key: const Key('play_activity_overlay'),
      constraints: const BoxConstraints(maxWidth: 248),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.85), width: 1.3),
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
                  color: accent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$emoji ${playActivity.type.displayLabel}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              GestureDetector(
                key: const Key('play_activity_stop_btn'),
                onTap: onStop,
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close, size: 16, color: Colors.white70),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...switch (playActivity.type) {
            PlayActivityType.rockPaperScissors => _buildRpsBody(playActivity),
            PlayActivityType.redLightGreenLight => _buildDarumaBody(
              playActivity,
            ),
            PlayActivityType.showAndTell => _buildShowBody(playActivity),
            PlayActivityType.danceParty => _buildDanceBody(playActivity),
            PlayActivityType.none => const <Widget>[],
          },
        ],
      ),
    );
  }

  List<Widget> _buildRpsBody(PlayActivityState st) {
    return [
      Text(
        'あなた ${st.playerWins}勝 - ${st.botWins}勝 ロボ'
        '（あいこ${st.draws}）',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
      if (st.roundSummary != null) ...[
        const SizedBox(height: 3),
        Text(
          st.roundSummary!,
          style: const TextStyle(color: Colors.amberAccent, fontSize: 11),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          _PlayActionBtn(
            buttonKey: const Key('rps_btn_rock'),
            label: '✊ グー',
            color: Colors.orange.shade800,
            onTap: () => onPlayRps(RpsHand.rock),
          ),
          _PlayActionBtn(
            buttonKey: const Key('rps_btn_scissors'),
            label: '✌️ チョキ',
            color: Colors.indigo,
            onTap: () => onPlayRps(RpsHand.scissors),
          ),
          _PlayActionBtn(
            buttonKey: const Key('rps_btn_paper'),
            label: '🖐️ パー',
            color: Colors.teal,
            onTap: () => onPlayRps(RpsHand.paper),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildDarumaBody(PlayActivityState st) {
    final status = switch (st.redLightPhase) {
      RedLightPhase.countingBackTurned =>
        'あと ${st.countdownSec}秒！近づいて〜',
      RedLightPhase.watchingStillness => 'ころんだ！動かないで！',
      RedLightPhase.caughtMoving => 'みーっけ！動いたね！',
      RedLightPhase.playerWon => 'タッチされた！あなたのかち🎉',
      RedLightPhase.none => 'じゅんび中…',
    };
    return [
      Text(
        status,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (st.redLightPhase != RedLightPhase.playerWon)
            _PlayActionBtn(
              buttonKey: const Key('daruma_touch_btn'),
              label: 'タッチ！（勝利）',
              color: Colors.pink,
              onTap: onDarumaTouch,
            ),
          _PlayActionBtn(
            label: 'おわる',
            color: Colors.blueGrey,
            onTap: onStop,
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildShowBody(PlayActivityState st) {
    return [
      Text(
        '見たもの: ${st.itemsAdmired}個'
        '${st.focusPrompt != null ? ' / ${st.focusPrompt}' : ''}',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          _PlayActionBtn(
            buttonKey: const Key('show_and_tell_snap_btn'),
            label: '📸 もう1つ見せる',
            color: Colors.teal,
            onTap: onCaptureShowAndTell,
          ),
          _PlayActionBtn(
            label: 'おわる',
            color: Colors.blueGrey,
            onTap: onStop,
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildDanceBody(PlayActivityState st) {
    return [
      Text(
        st.roundSummary ?? 'ノリノリでダンス中〜♪',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 6),
      _PlayActionBtn(
        label: 'おわる',
        color: Colors.blueGrey,
        onTap: onStop,
      ),
    ];
  }
}

class const _PlayActionBtn({
  final Key? buttonKey,
  required final String label,
  required final Color color,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: buttonKey,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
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
