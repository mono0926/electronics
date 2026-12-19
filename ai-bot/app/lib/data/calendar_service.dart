import 'package:flutter/services.dart';

/// iPhone カレンダーから読み取った 1 件分の予定（読み取り専用・最小フィールド）。
class const CalendarEventItem({
  required final String title,
  required final String startIso,
  required final String endIso,
  required final bool isAllDay,
  final String calendarTitle = '',
  final String location = '',
}) {
  factory fromMap(Map<Object?, Object?> map) => CalendarEventItem(
    title: (map['title'] as String?)?.trim() ?? '無題の予定',
    startIso: (map['startIso'] as String?)?.trim() ?? '',
    endIso: (map['endIso'] as String?)?.trim() ?? '',
    isAllDay: map['isAllDay'] == true,
    calendarTitle: (map['calendarTitle'] as String?)?.trim() ?? '',
    location: (map['location'] as String?)?.trim() ?? '',
  );

  Map<String, dynamic> toToolJson() => {
    'title': title,
    'start': startIso,
    'end': endIso,
    'all_day': isAllDay,
    if (calendarTitle.isNotEmpty) 'calendar': calendarTitle,
    if (location.isNotEmpty) 'location': location,
  };
}

/// カレンダー予定取得結果。
class const CalendarEventsResult({
  required final bool authorized,
  final String? status,
  final List<CalendarEventItem> events = const [],
});

/// iOS ネイティブ (`CalendarPlugin.swift` / EventKit) から予定を読み取るサービス。
class CalendarService() {
  static const _channel = MethodChannel('ai_bot/calendar');

  Future<CalendarEventsResult> getEvents({
    required DateTime start,
    required DateTime end,
    int maxEvents = 20,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getEvents',
        {
          'startMs': start.millisecondsSinceEpoch,
          'endMs': end.millisecondsSinceEpoch,
          'maxEvents': maxEvents.clamp(1, 30),
        },
      );
      if (raw == null) {
        return const CalendarEventsResult(
          authorized: false,
          status: 'unavailable',
        );
      }
      final authorized = raw['authorized'] == true;
      final status = raw['status'] as String?;
      final rawEvents = raw['events'];
      final events = <CalendarEventItem>[];
      if (rawEvents is List) {
        for (final item in rawEvents) {
          if (item is Map<Object?, Object?>) {
            events.add(CalendarEventItem.fromMap(item));
          }
        }
      }
      return CalendarEventsResult(
        authorized: authorized,
        status: status,
        events: List.unmodifiable(events),
      );
    } on MissingPluginException {
      return const CalendarEventsResult(
        authorized: false,
        status: 'unavailable',
      );
    } on PlatformException {
      return const CalendarEventsResult(
        authorized: false,
        status: 'error',
      );
    }
  }
}
