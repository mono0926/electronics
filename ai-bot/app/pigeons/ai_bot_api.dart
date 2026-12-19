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
