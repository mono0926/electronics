/// iOS `ProcessInfo.thermalState` に対応する端末の発熱段階。
enum DeviceThermalLevel() {
  nominal,
  fair,
  serious,
  critical,
}

/// 発熱段階ごとに Vision・ARKit SLAM・Live 映像送信の負荷を適応制御するプロファイル。
class const ThermalAdaptationProfile({
  required final DeviceThermalLevel level,
  required final double visionFps,
  required final double spatialEventIntervalSec,
  required final double spatialGridIntervalSec,
  required final int liveVideoIntervalSec,
  required final int liveSpatialVideoIntervalSec,
  required final int liveJpegMaxWidth,
  required final double liveJpegQuality,
  required final bool forceSingleCamera,
  required final bool pauseSpatialExploration,
  required final bool pauseAmbientSound,
  required final bool showThermalPill,
}) {
  double get visionMinIntervalSec => 1.0 / visionFps;

  int effectiveLiveVideoIntervalSec({required bool spatialActive}) =>
      spatialActive ? liveSpatialVideoIntervalSec : liveVideoIntervalSec;
}

/// 3D プリント筐体内の連続稼働を想定したサーマル自動適応ポリシー。
class const ThermalPolicy._() {
  static DeviceThermalLevel parseLevel(String? raw) => switch (raw) {
    'fair' => DeviceThermalLevel.fair,
    'serious' => DeviceThermalLevel.serious,
    'critical' => DeviceThermalLevel.critical,
    _ => DeviceThermalLevel.nominal,
  };

  static ThermalAdaptationProfile forLevel(DeviceThermalLevel level) =>
      switch (level) {
        DeviceThermalLevel.nominal => const ThermalAdaptationProfile(
          level: DeviceThermalLevel.nominal,
          visionFps: 15,
          spatialEventIntervalSec: 0.12,
          spatialGridIntervalSec: 0.45,
          liveVideoIntervalSec: 2,
          liveSpatialVideoIntervalSec: 1,
          liveJpegMaxWidth: 768,
          liveJpegQuality: 0.70,
          forceSingleCamera: false,
          pauseSpatialExploration: false,
          pauseAmbientSound: false,
          showThermalPill: false,
        ),
        DeviceThermalLevel.fair => const ThermalAdaptationProfile(
          level: DeviceThermalLevel.fair,
          visionFps: 10,
          spatialEventIntervalSec: 0.16,
          spatialGridIntervalSec: 0.60,
          liveVideoIntervalSec: 2,
          liveSpatialVideoIntervalSec: 1,
          liveJpegMaxWidth: 640,
          liveJpegQuality: 0.65,
          forceSingleCamera: false,
          pauseSpatialExploration: false,
          pauseAmbientSound: false,
          showThermalPill: false,
        ),
        DeviceThermalLevel.serious => const ThermalAdaptationProfile(
          level: DeviceThermalLevel.serious,
          visionFps: 4,
          spatialEventIntervalSec: 0.25,
          spatialGridIntervalSec: 0.90,
          liveVideoIntervalSec: 3,
          liveSpatialVideoIntervalSec: 2,
          liveJpegMaxWidth: 480,
          liveJpegQuality: 0.55,
          forceSingleCamera: false,
          pauseSpatialExploration: false,
          pauseAmbientSound: true,
          showThermalPill: true,
        ),
        DeviceThermalLevel.critical => const ThermalAdaptationProfile(
          level: DeviceThermalLevel.critical,
          visionFps: 2,
          spatialEventIntervalSec: 0.50,
          spatialGridIntervalSec: 1.50,
          liveVideoIntervalSec: 4,
          liveSpatialVideoIntervalSec: 4,
          liveJpegMaxWidth: 384,
          liveJpegQuality: 0.45,
          forceSingleCamera: true,
          pauseSpatialExploration: true,
          pauseAmbientSound: true,
          showThermalPill: true,
        ),
      };
}
