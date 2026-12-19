// ignore_for_file: use_primary_constructors
// ignore_for_file: unnecessary_type_name_in_constructor

import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/generated/ai_bot_api.g.dart',
    dartOptions: DartOptions(),
    swiftOut: 'ios/Runner/AiBotApi.g.swift',
    swiftOptions: SwiftOptions(),
    dartPackageName: 'ai_bot_app',
  ),
)
class CalendarEventDto {
  CalendarEventDto({
    required this.id,
    required this.title,
    required this.startIso,
    required this.endIso,
    required this.isAllDay,
    required this.calendarTitle,
    this.location,
  });

  final String id;
  final String title;
  final String startIso;
  final String endIso;
  final bool isAllDay;
  final String calendarTitle;
  final String? location;
}

class CalendarEventsResponseDto {
  CalendarEventsResponseDto({
    required this.authorized,
    required this.events,
    this.status,
  });

  final bool authorized;
  final String? status;
  final List<CalendarEventDto> events;
}

class ReminderDto {
  ReminderDto({
    required this.id,
    required this.title,
    required this.completed,
    required this.listTitle,
    this.dueIso,
  });

  final String id;
  final String title;
  final bool completed;
  final String listTitle;
  final String? dueIso;
}

class RemindersResponseDto {
  RemindersResponseDto({
    required this.authorized,
    required this.reminders,
    this.status,
  });

  final bool authorized;
  final String? status;
  final List<ReminderDto> reminders;
}

class ReminderMutationResponseDto {
  ReminderMutationResponseDto({
    required this.authorized,
    required this.succeeded,
    this.id,
    this.title,
    this.listTitle,
    this.error,
  });

  final bool authorized;
  final bool succeeded;
  final String? id;
  final String? title;
  final String? listTitle;
  final String? error;
}

class LocationResponseDto {
  LocationResponseDto({
    required this.authorized,
    this.status,
    this.latitude,
    this.longitude,
    this.accuracyM,
    this.areaName,
    this.country,
  });

  final bool authorized;
  final String? status;
  final double? latitude;
  final double? longitude;
  final double? accuracyM;
  final String? areaName;
  final String? country;
}

class TimerScheduleResponseDto {
  TimerScheduleResponseDto({
    required this.scheduled,
    this.authorized,
    this.id,
    this.label,
    this.seconds,
    this.status,
    this.error,
  });

  final bool scheduled;
  final bool? authorized;
  final String? id;
  final String? label;
  final int? seconds;
  final String? status;
  final String? error;
}

class TimerCancelResponseDto {
  TimerCancelResponseDto({
    required this.cancelled,
    required this.count,
    this.error,
  });

  final bool cancelled;
  final int count;
  final String? error;
}

class ScheduledTimerDto {
  ScheduledTimerDto({
    required this.id,
    required this.label,
    this.fireAtIso,
  });

  final String id;
  final String label;
  final String? fireAtIso;
}

class MusicResponseDto {
  MusicResponseDto({
    required this.ok,
    required this.authorized,
    this.isPlaying,
    this.playbackState,
    this.title,
    this.artist,
    this.status,
    this.error,
  });

  final bool ok;
  final bool authorized;
  final bool? isPlaying;
  final String? playbackState;
  final String? title;
  final String? artist;
  final String? status;
  final String? error;
}

@HostApi()
abstract class CalendarHostApi {
  @async
  bool isEventsAuthorized();

  @async
  CalendarEventsResponseDto getEvents(int startMs, int endMs, int maxEvents);

  @async
  RemindersResponseDto getReminders(bool includeCompleted, int maxItems);

  @async
  ReminderMutationResponseDto addReminder(
    String title,
    int? dueMs,
    String? listTitle,
  );

  @async
  ReminderMutationResponseDto completeReminder(String? id, String? title);
}

@HostApi()
abstract class LocationHostApi {
  @async
  LocationResponseDto getCurrentLocation(bool forceRefresh);
}

@HostApi()
abstract class NotificationHostApi {
  @async
  TimerScheduleResponseDto scheduleTimer(String id, String label, int seconds);

  @async
  TimerCancelResponseDto cancelTimer(String? id, bool cancelAll);

  @async
  List<ScheduledTimerDto> listTimers();
}

@HostApi()
abstract class MusicHostApi {
  @async
  MusicResponseDto control(String action);
}

// =============================================================================
// 既存 6 プラグイン (Haptics / Thermal / WakeWord / LiveAudio / Camera / ARKit)
// =============================================================================

class DeviceEnvironmentDto {
  DeviceEnvironmentDto({
    required this.batteryLevel,
    required this.batteryState,
    required this.screenBrightness,
  });

  final double batteryLevel;
  final String batteryState;
  final double screenBrightness;
}

class WakeWordEventDto {
  WakeWordEventDto({
    required this.type,
    required this.keyword,
    required this.transcript,
    required this.trailingText,
  });

  final String type;
  final String keyword;
  final String transcript;
  final String trailingText;
}

class AmbientSoundEventDto {
  AmbientSoundEventDto({
    required this.identifier,
    required this.category,
    required this.confidence,
  });

  final String identifier;
  final String category;
  final double confidence;
}

class CustomToneNoteDto {
  CustomToneNoteDto({
    required this.startHz,
    required this.endHz,
    required this.durationSec,
    required this.gain,
  });

  final double startHz;
  final double endHz;
  final double durationSec;
  final double gain;
}

class DualCameraStartResponseDto {
  DualCameraStartResponseDto({
    required this.dualActive,
    required this.activeCamera,
    required this.lidarActive,
  });

  final bool dualActive;
  final String activeCamera;
  final bool lidarActive;
}

class TelephotoCaptureResponseDto {
  TelephotoCaptureResponseDto({
    required this.jpeg,
    required this.opticalTelephoto,
  });

  final Uint8List jpeg;
  final bool opticalTelephoto;
}

class OcrResultDto {
  OcrResultDto({
    required this.ok,
    required this.text,
    required this.lines,
    this.source,
    this.error,
  });

  final bool ok;
  final String? source;
  final String text;
  final List<String> lines;
  final String? error;
}

class FaceEnrollResponseDto {
  FaceEnrollResponseDto({
    required this.enrolled,
    required this.sampleCount,
    required this.names,
    this.error,
  });

  final bool enrolled;
  final int sampleCount;
  final List<String> names;
  final String? error;
}

class VisionEventDto {
  VisionEventDto({
    required this.detected,
    required this.cx,
    required this.cy,
    required this.width,
    required this.height,
    required this.personDetected,
    required this.personCx,
    required this.personCy,
    required this.personWidth,
    required this.personHeight,
    required this.dualActive,
    required this.lidarActive,
    required this.rearDepthMinMm,
    required this.rearDepthLeftMm,
    required this.rearDepthCenterMm,
    required this.rearDepthRightMm,
    required this.frontTrueDepthActive,
    required this.frontDepthMm,
    required this.smileScore,
    required this.isLookingAtRobot,
    required this.handGesture,
    required this.handCx,
    required this.handCy,
    required this.handConfidence,
    required this.bodyPose,
    required this.ambientBrightness,
    required this.recognizedPersonName,
    required this.recognizedPersonConfidence,
    required this.activeCamera,
    required this.sourceIsFront,
    this.interrupted,
  });

  final bool detected;
  final double cx;
  final double cy;
  final double width;
  final double height;
  final bool personDetected;
  final double personCx;
  final double personCy;
  final double personWidth;
  final double personHeight;
  final bool dualActive;
  final bool lidarActive;
  final int rearDepthMinMm;
  final int rearDepthLeftMm;
  final int rearDepthCenterMm;
  final int rearDepthRightMm;
  final bool frontTrueDepthActive;
  final int frontDepthMm;
  final double smileScore;
  final bool isLookingAtRobot;
  final String handGesture;
  final double handCx;
  final double handCy;
  final double handConfidence;
  final String bodyPose;
  final double ambientBrightness;
  final String recognizedPersonName;
  final double recognizedPersonConfidence;
  final String activeCamera;
  final bool sourceIsFront;
  final bool? interrupted;
}

class SpatialStartResponseDto {
  SpatialStartResponseDto({
    required this.started,
    required this.lidarMeshActive,
    required this.meshClassificationActive,
    required this.loadedSavedMap,
  });

  final bool started;
  final bool lidarMeshActive;
  final bool meshClassificationActive;
  final bool loadedSavedMap;
}

class SaveWorldMapResponseDto {
  SaveWorldMapResponseDto({
    required this.saved,
    this.reason,
  });

  final bool saved;
  final String? reason;
}

class SpatialWaypointDto {
  SpatialWaypointDto({
    required this.id,
    required this.x,
    required this.z,
  });

  final int id;
  final double x;
  final double z;
}

class SpatialEventDto {
  SpatialEventDto({
    required this.trackingState,
    required this.lidarMeshActive,
    required this.x,
    required this.y,
    required this.z,
    required this.frontYawRad,
    required this.rearYawRad,
    required this.floorY,
    required this.meshAnchorCount,
    required this.personDetected,
    required this.faceDetected,
    required this.targetCx,
    required this.targetCy,
    required this.targetWidth,
    required this.targetHeight,
    required this.meshClassificationActive,
    required this.worldMappingStatus,
    required this.relocalizedFromSavedMap,
    required this.hasSavedWorldMap,
    required this.recognizedPersonName,
    this.faceWidth,
    this.faceHeight,
    this.personWidth,
    this.personHeight,
    this.gridBytes,
    this.semanticGridBytes,
    this.gridWidth,
    this.gridHeight,
    this.cellSizeM,
    this.originX,
    this.originZ,
  });

  final String trackingState;
  final bool lidarMeshActive;
  final double x;
  final double y;
  final double z;
  final double frontYawRad;
  final double rearYawRad;
  final double floorY;
  final int meshAnchorCount;
  final bool personDetected;
  final bool faceDetected;
  final double targetCx;
  final double targetCy;
  final double targetWidth;
  final double targetHeight;
  final double? faceWidth;
  final double? faceHeight;
  final double? personWidth;
  final double? personHeight;
  final bool meshClassificationActive;
  final String worldMappingStatus;
  final bool relocalizedFromSavedMap;
  final bool hasSavedWorldMap;
  final String recognizedPersonName;
  final Uint8List? gridBytes;
  final Uint8List? semanticGridBytes;
  final int? gridWidth;
  final int? gridHeight;
  final double? cellSizeM;
  final double? originX;
  final double? originZ;
}

@HostApi()
abstract class HapticsHostApi {
  @async
  bool isSupported();

  @async
  bool playPattern(String pattern);

  @async
  void stop();
}

@HostApi()
abstract class ThermalHostApi {
  @async
  String getThermalState();

  @async
  DeviceEnvironmentDto getDeviceEnvironment();

  Stream<String> thermalEvents();

  Stream<DeviceEnvironmentDto> deviceEnvEvents();
}

@HostApi()
abstract class WakeWordHostApi {
  @async
  bool isSupported();

  @async
  bool startListening(List<String> keywords, String locale);

  @async
  void stopListening(bool deactivateSession);

  @async
  void setAmbientSoundEnabled(bool enabled);

  Stream<WakeWordEventDto> wakeWordEvents();

  Stream<AmbientSoundEventDto> ambientSoundEvents();
}

@HostApi()
abstract class LiveAudioHostApi {
  @async
  bool startCapture();

  @async
  void stopCapture();

  @async
  void playPcm24k(Uint8List pcmBytes);

  @async
  void clearPlayback();

  @async
  void playSoundEffect(String effect, String persona);

  @async
  void playCustomMelody(List<CustomToneNoteDto> notes, String persona);

  Stream<Uint8List> audioInputEvents();

  Stream<double> audioOutputLevelEvents();
}

@HostApi()
abstract class DualCameraHostApi {
  @async
  bool isMultiCamSupported();

  @async
  bool isLiDARSupported();

  @async
  bool isTelephotoSupported();

  @async
  DualCameraStartResponseDto start(bool dualCamera, String preferredCamera);

  @async
  void stop();

  @async
  void switchCamera(String camera);

  @async
  void setVisionThrottle(double minIntervalSec);

  @async
  void setDepthHeatmapEnabled(bool enabled);

  @async
  Uint8List? captureDepthHeatmapJpeg();

  @async
  TelephotoCaptureResponseDto? captureTelephotoJpeg(
    int maxWidth,
    double quality,
  );

  @async
  Uint8List? captureJpeg(String mode, int maxWidth, double quality);

  @async
  OcrResultDto recognizeText(String source);

  @async
  FaceEnrollResponseDto enrollFace(String name);

  @async
  List<String> listEnrolledFaces();

  @async
  List<String> deleteEnrolledFace(String name);

  @async
  void clearEnrolledFaces();

  Stream<VisionEventDto> visionEvents();
}

@HostApi()
abstract class ArkitSpatialHostApi {
  @async
  bool isSupported();

  @async
  bool isLiDARMeshSupported();

  @async
  SpatialStartResponseDto start(bool loadSavedMap);

  @async
  void stop();

  @async
  void resetMap();

  @async
  void setThrottle(double eventIntervalSec, double gridIntervalSec);

  @async
  void setPersonDetectionEnabled(bool enabled);

  @async
  SaveWorldMapResponseDto saveWorldMap();

  @async
  bool hasSavedWorldMap();

  @async
  void clearSavedWorldMap();

  @async
  Uint8List? captureAnnotatedJpeg(
    List<SpatialWaypointDto> waypoints,
    double quality,
  );

  Stream<SpatialEventDto> spatialEvents();
}
