import 'package:ai_bot_app/domain/haptic_pattern.dart';
import 'package:ai_bot_app/domain/robot_mood.dart';

double? _safeDouble(Object? raw) {
  if (raw is num) {
    final d = raw.toDouble();
    return d.isFinite ? d : null;
  }
  if (raw is String) {
    final d = double.tryParse(raw.trim());
    return (d != null && d.isFinite) ? d : null;
  }
  return null;
}

int? _safeInt(Object? raw) => _safeDouble(raw)?.round();

String _safeText(Object? raw, {required int maxLen, String fallback = ''}) {
  if (raw is! String) {
    return fallback;
  }
  final cleaned = raw
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
      .trim();
  if (cleaned.isEmpty) {
    return fallback;
  }
  if (cleaned.runes.length <= maxLen) {
    return cleaned;
  }
  return String.fromCharCodes(cleaned.runes.take(maxLen));
}

/// AI が動的に作曲するプロシージャル効果音ノート（RobotSoundSynthesizer 互換）。
class const CustomToneNote({
  required final double startHz,
  required final double endHz,
  required final int durationMs,
  final double gain = 0.85,
}) {
  factory fromMap(Map<String, dynamic> raw) {
    final start = _safeDouble(raw['start_hz'] ?? raw['startHz']) ?? 523.25;
    final end = _safeDouble(raw['end_hz'] ?? raw['endHz']) ?? start;
    final dur = _safeInt(raw['duration_ms'] ?? raw['durationMs']) ?? 120;
    final g = _safeDouble(raw['gain']) ?? 0.85;
    // 0Hz は休符として許可、可聴音は 120..2400Hz の安全帯域へクランプ
    final clampedStart = start <= 1.0 ? 0.0 : start.clamp(120.0, 2400.0);
    final clampedEnd = clampedStart <= 1.0 ? 0.0 : end.clamp(120.0, 2400.0);
    return CustomToneNote(
      startHz: clampedStart,
      endHz: clampedEnd,
      durationMs: dur.clamp(25, 1000),
      gain: g.clamp(0.0, 1.0),
    );
  }

  Map<String, dynamic> toJson() => {
    'start_hz': startHz,
    'end_hz': endHz,
    'duration_ms': durationMs,
    'gain': gain,
  };
}

/// 動的アクション合成（compose_custom_behavior）の安全検証済みプリミティブステップ。
sealed class const CustomChoreographyStep() {
  Map<String, dynamic> toJson();

  static CustomChoreographyStep? tryParse(Map<String, dynamic> raw) {
    final type = _safeText(
      raw['type'],
      maxLen: 24,
    ).toLowerCase().replaceAll('-', '_');
    switch (type) {
      case 'drive_arc' || 'drive' || 'move':
        final left = _safeInt(raw['left_pct'] ?? raw['leftPct']) ?? 0;
        final right = _safeInt(raw['right_pct'] ?? raw['rightPct']) ?? 0;
        final dur = _safeInt(raw['duration_ms'] ?? raw['durationMs']) ?? 300;
        final stopMm = _safeInt(
          raw['stop_at_obstacle_mm'] ?? raw['stopAtObstacleMm'],
        );
        return CustomDriveArcStep(
          leftPct: left.clamp(-100, 100),
          rightPct: right.clamp(-100, 100),
          durationMs: dur.clamp(60, 2400),
          stopAtObstacleMm: stopMm?.clamp(150, 1200) ?? 220,
        );
      case 'turn':
        final deg = _safeDouble(raw['degrees']);
        if (deg == null || deg.abs() < 3.0) {
          return null;
        }
        return CustomTurnStep(deg.clamp(-360.0, 360.0));
      case 'wait' || 'pause':
        final dur = _safeInt(raw['duration_ms'] ?? raw['durationMs']) ?? 200;
        return CustomWaitStep(dur.clamp(40, 2000));
      case 'mood' || 'expression':
        final moodStr = _safeText(
          raw['mood'],
          maxLen: 24,
          fallback: 'happy',
        ).toLowerCase();
        final mood = RobotMood.values.firstWhere(
          (m) => m.name == moodStr,
          orElse: () => RobotMood.happy,
        );
        return CustomMoodStep(mood);
      default:
        return null;
    }
  }
}

/// 2輪差動駆動の任意左右出力・曲線・忍び足・振動ステップ。
final class const CustomDriveArcStep({
  required final int leftPct,
  required final int rightPct,
  required final int durationMs,
  final int stopAtObstacleMm = 220,
}) extends CustomChoreographyStep {
  bool get isRearward => (leftPct + rightPct) < 0;

  @override
  Map<String, dynamic> toJson() => {
    'type': 'drive_arc',
    'left_pct': leftPct,
    'right_pct': rightPct,
    'duration_ms': durationMs,
    'stop_at_obstacle_mm': stopAtObstacleMm,
  };
}

/// ジャイロ閉ループ旋回ステップ。
final class const CustomTurnStep(final double degrees)
    extends CustomChoreographyStep {
  @override
  Map<String, dynamic> toJson() => {
    'type': 'turn',
    'degrees': degrees,
  };
}

/// 演出上のタメ・休止ステップ。
final class const CustomWaitStep(final int durationMs)
    extends CustomChoreographyStep {
  @override
  Map<String, dynamic> toJson() => {
    'type': 'wait',
    'duration_ms': durationMs,
  };
}

/// モーション途中での表情切替ステップ。
final class const CustomMoodStep(final RobotMood mood)
    extends CustomChoreographyStep {
  @override
  Map<String, dynamic> toJson() => {
    'type': 'mood',
    'mood': mood.name,
  };
}

/// ハードウェア能力を踏まえて AI が動的合成した振る舞いプラン（安全エンベロープ適用済み）。
class const CustomBehaviorPlan({
  required final String name,
  required final String thoughtEmoji,
  required final String thoughtText,
  required final RobotMood mood,
  required final PetHapticPattern haptic,
  final List<CustomToneNote> soundNotes = const [],
  final List<CustomChoreographyStep> steps = const [],
  final bool saveAsSkill = false,
  final String description = '',
}) {
  /// AI ツール引数または永続化 JSON から安全制約付きでプランを構築する。
  factory fromMap(Map<String, dynamic> raw) {
    final name = _safeText(
      raw['name'],
      maxLen: 48,
      fallback: 'オリジナルアクション',
    );
    final rawEmoji = _safeText(
      raw['thought_emoji'] ?? raw['thoughtEmoji'],
      maxLen: 8,
      fallback: '✨',
    );
    final rawThought = _safeText(
      raw['thought_text'] ?? raw['thoughtText'],
      maxLen: 80,
      fallback: name,
    );
    final moodStr = _safeText(
      raw['mood'],
      maxLen: 24,
      fallback: 'happy',
    ).toLowerCase();
    final mood = RobotMood.values.firstWhere(
      (m) => m.name == moodStr,
      orElse: () => RobotMood.happy,
    );
    final hapticRaw = _safeText(
      raw['haptic'],
      maxLen: 24,
      fallback: 'gentlePulse',
    ).toLowerCase().replaceAll('_', '');
    final haptic = switch (hapticRaw) {
      'purr' => PetHapticPattern.purr,
      'gentlepulse' => PetHapticPattern.gentlePulse,
      'happywag' || 'playfulbounce' || 'bounce' || 'wag' =>
        PetHapticPattern.happyWag,
      'synthchirp' || 'chirp' => PetHapticPattern.synthChirp,
      'smilechime' || 'chime' => PetHapticPattern.smileChime,
      'dance' => PetHapticPattern.dance,
      'heartbeat' => PetHapticPattern.heartbeat,
      'shiver' => PetHapticPattern.shiver,
      _ => PetHapticPattern.gentlePulse,
    };

    final rawNotes = raw['sound_notes'] ?? raw['soundNotes'];
    final notes = <CustomToneNote>[];
    if (rawNotes is List) {
      for (final item in rawNotes) {
        if (notes.length >= maxToneNotes) {
          break;
        }
        if (item is Map) {
          notes.add(
            CustomToneNote.fromMap(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final rawSteps = raw['steps'];
    final validatedSteps = <CustomChoreographyStep>[];
    var totalDurationMs = 0;
    if (rawSteps is List) {
      for (final item in rawSteps) {
        if (validatedSteps.length >= maxSteps) {
          break;
        }
        if (item is! Map) {
          continue;
        }
        final step = CustomChoreographyStep.tryParse(
          Map<String, dynamic>.from(item),
        );
        if (step == null) {
          continue;
        }
        final estMs = _estimateStepDurationMs(step);
        if (totalDurationMs + estMs > maxTotalDurationMs) {
          break;
        }
        totalDurationMs += estMs;
        validatedSteps.add(step);
      }
    }

    final saveFlag = (raw['save_as_skill'] ?? raw['saveAsSkill']) == true;
    final desc = _safeText(raw['description'], maxLen: 160);

    return CustomBehaviorPlan(
      name: name,
      thoughtEmoji: rawEmoji,
      thoughtText: rawThought,
      mood: mood,
      haptic: haptic,
      soundNotes: List.unmodifiable(notes),
      steps: List.unmodifiable(validatedSteps),
      saveAsSkill: saveFlag,
      description: desc,
    );
  }

  static const int maxSteps = 16;
  static const int maxTotalDurationMs = 12000;
  static const int maxToneNotes = 12;

  static int _estimateStepDurationMs(CustomChoreographyStep step) =>
      switch (step) {
        CustomDriveArcStep() => step.durationMs,
        CustomWaitStep() => step.durationMs,
        // _performGyroTurn の実タイムアウト下限/上限 (deg * 22ms, 600..6500ms) に整合させ
        // 小角度連打や 360° 連打で 12 秒エンベロープを突破できないようにする
        CustomTurnStep() => (step.degrees.abs() * 22).round().clamp(600, 6500),
        CustomMoodStep() => 0,
      };

  int get estimatedTotalDurationMs {
    var sum = 0;
    for (final step in steps) {
      sum += _estimateStepDurationMs(step);
    }
    return sum;
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'thought_emoji': thoughtEmoji,
    'thought_text': thoughtText,
    'mood': mood.name,
    'haptic': haptic.name,
    'sound_notes': [for (final n in soundNotes) n.toJson()],
    'steps': [for (final s in steps) s.toJson()],
    'save_as_skill': saveAsSkill,
    'description': description,
  };
}
