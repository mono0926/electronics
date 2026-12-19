import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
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
  factory fromDto(CalendarEventDto dto) => CalendarEventItem(
    id: dto.id,
    title: dto.title,
    startIso: dto.startIso,
    endIso: dto.endIso,
    isAllDay: dto.isAllDay,
    calendarTitle: dto.calendarTitle,
    location: dto.location ?? '',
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
  factory fromDto(ReminderDto dto) => ReminderItem(
    id: dto.id,
    title: dto.title,
    completed: dto.completed,
    listTitle: dto.listTitle,
    dueIso: dto.dueIso ?? '',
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

/// iOS ネイティブ (`CalendarPlugin.swift` / Pigeon `CalendarHostApi`) から
/// 予定・リマインダーを扱うサービス。
class CalendarService({CalendarHostApi? api}) {
  final CalendarHostApi _api = api ?? CalendarHostApi();

  Future<bool> isEventsAuthorized() async {
    try {
      return await _api.isEventsAuthorized();
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<CalendarEventsResult> getEvents({
    required DateTime start,
    required DateTime end,
    int maxEvents = 20,
  }) async {
    try {
      final res = await _api.getEvents(
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
        maxEvents.clamp(1, 30),
      );
      return CalendarEventsResult(
        authorized: res.authorized,
        status: res.status,
        events: List.unmodifiable(res.events.map(CalendarEventItem.fromDto)),
      );
    } on MissingPluginException {
      return const CalendarEventsResult(
        authorized: false,
        status: 'unavailable',
      );
    } on PlatformException catch (e) {
      return CalendarEventsResult(
        authorized: false,
        status: e.code == 'channel-error' ? 'unavailable' : 'error',
      );
    }
  }

  Future<RemindersResult> getReminders({
    bool includeCompleted = false,
    int maxItems = 20,
  }) async {
    try {
      final res = await _api.getReminders(
        includeCompleted,
        maxItems.clamp(1, 30),
      );
      return RemindersResult(
        authorized: res.authorized,
        status: res.status,
        reminders: List.unmodifiable(res.reminders.map(ReminderItem.fromDto)),
      );
    } on MissingPluginException {
      return const RemindersResult(authorized: false, status: 'unavailable');
    } on PlatformException catch (e) {
      return RemindersResult(
        authorized: false,
        status: e.code == 'channel-error' ? 'unavailable' : 'error',
      );
    }
  }

  Future<Map<String, dynamic>> addReminder({
    required String title,
    DateTime? due,
    String? listTitle,
  }) async {
    try {
      final trimmedList = listTitle?.trim();
      final res = await _api.addReminder(
        title,
        due?.millisecondsSinceEpoch,
        (trimmedList == null || trimmedList.isEmpty) ? null : trimmedList,
      );
      return {
        'authorized': res.authorized,
        'added': res.succeeded,
        if (res.id != null) 'id': res.id,
        if (res.title != null) 'title': res.title,
        if (res.listTitle != null) 'listTitle': res.listTitle,
        if (res.error != null) 'error': res.error,
      };
    } on MissingPluginException {
      return {'authorized': false, 'added': false, 'status': 'unavailable'};
    } on PlatformException catch (e) {
      return {
        'authorized': false,
        'added': false,
        'status': e.code == 'channel-error' ? 'unavailable' : 'error',
      };
    }
  }

  Future<Map<String, dynamic>> completeReminder({
    String? id,
    String? title,
  }) async {
    try {
      final trimmedId = id?.trim();
      final trimmedTitle = title?.trim();
      final res = await _api.completeReminder(
        (trimmedId == null || trimmedId.isEmpty) ? null : trimmedId,
        (trimmedTitle == null || trimmedTitle.isEmpty) ? null : trimmedTitle,
      );
      return {
        'authorized': res.authorized,
        'completed': res.succeeded,
        if (res.id != null) 'id': res.id,
        if (res.title != null) 'title': res.title,
        if (res.error != null) 'error': res.error,
      };
    } on MissingPluginException {
      return {'authorized': false, 'completed': false, 'status': 'unavailable'};
    } on PlatformException catch (e) {
      return {
        'authorized': false,
        'completed': false,
        'status': e.code == 'channel-error' ? 'unavailable' : 'error',
      };
    }
  }
}
