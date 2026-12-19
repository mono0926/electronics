import 'package:flutter/services.dart';

/// iPhone カレンダーから読み取った 1 件分の予定（読み取り専用・最小フィールド）。
class const CalendarEventItem({
  final String id = '',
  required final String title,
  required final String startIso,
  required final String endIso,
  required final bool isAllDay,
  final String calendarTitle = '',
  final String location = '',
}) {
  factory fromMap(Map<Object?, Object?> map) => CalendarEventItem(
    id: (map['id'] as String?)?.trim() ?? '',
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

/// iPhone リマインダー 1 件分。
class const ReminderItem({
  required final String id,
  required final String title,
  required final bool completed,
  final String listTitle = '',
  final String dueIso = '',
}) {
  factory fromMap(Map<Object?, Object?> map) => ReminderItem(
    id: (map['id'] as String?)?.trim() ?? '',
    title: (map['title'] as String?)?.trim() ?? '無題のリマインダー',
    completed: map['completed'] == true,
    listTitle: (map['listTitle'] as String?)?.trim() ?? '',
    dueIso: (map['dueIso'] as String?)?.trim() ?? '',
  );

  Map<String, dynamic> toToolJson() => {
    'id': id,
    'title': title,
    'completed': completed,
    if (listTitle.isNotEmpty) 'list': listTitle,
    if (dueIso.isNotEmpty) 'due': dueIso,
  };
}

/// リマインダー取得結果。
class const RemindersResult({
  required final bool authorized,
  final String? status,
  final List<ReminderItem> reminders = const [],
});

/// iOS ネイティブ (`CalendarPlugin.swift` / EventKit) から予定・リマインダーを扱うサービス。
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

  Future<RemindersResult> getReminders({
    bool includeCompleted = false,
    int maxItems = 20,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getReminders',
        {
          'includeCompleted': includeCompleted,
          'maxItems': maxItems.clamp(1, 30),
        },
      );
      if (raw == null) {
        return const RemindersResult(authorized: false, status: 'unavailable');
      }
      final rawItems = raw['reminders'];
      final items = <ReminderItem>[];
      if (rawItems is List) {
        for (final item in rawItems) {
          if (item is Map<Object?, Object?>) {
            items.add(ReminderItem.fromMap(item));
          }
        }
      }
      return RemindersResult(
        authorized: raw['authorized'] == true,
        status: raw['status'] as String?,
        reminders: List.unmodifiable(items),
      );
    } on MissingPluginException {
      return const RemindersResult(authorized: false, status: 'unavailable');
    } on PlatformException {
      return const RemindersResult(authorized: false, status: 'error');
    }
  }

  Future<Map<String, dynamic>> addReminder({
    required String title,
    DateTime? due,
    String? listTitle,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'addReminder',
        {
          'title': title,
          if (due != null) 'dueMs': due.millisecondsSinceEpoch,
          if (listTitle != null && listTitle.trim().isNotEmpty)
            'listTitle': listTitle.trim(),
        },
      );
      return raw?.map((k, v) => MapEntry('$k', v)) ??
          {'authorized': false, 'added': false, 'status': 'unavailable'};
    } on MissingPluginException {
      return {'authorized': false, 'added': false, 'status': 'unavailable'};
    } on PlatformException {
      return {'authorized': false, 'added': false, 'status': 'error'};
    }
  }

  Future<Map<String, dynamic>> completeReminder({
    String? id,
    String? title,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'completeReminder',
        {
          if (id != null && id.trim().isNotEmpty) 'id': id.trim(),
          if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
        },
      );
      return raw?.map((k, v) => MapEntry('$k', v)) ??
          {'authorized': false, 'completed': false, 'status': 'unavailable'};
    } on MissingPluginException {
      return {'authorized': false, 'completed': false, 'status': 'unavailable'};
    } on PlatformException {
      return {'authorized': false, 'completed': false, 'status': 'error'};
    }
  }
}
