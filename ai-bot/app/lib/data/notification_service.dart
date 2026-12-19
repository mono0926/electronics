import 'package:ai_bot_app/src/generated/ai_bot_api.g.dart';
import 'package:flutter/services.dart';

/// iOS ネイティブ (`NotificationPlugin.swift` / Pigeon `NotificationHostApi`) で
/// タイマー・ローカル通知を管理するサービス。
class NotificationService({NotificationHostApi? api}) {
  final NotificationHostApi _api = api ?? NotificationHostApi();

  Future<Map<String, dynamic>> scheduleTimer({
    required String id,
    required String label,
    required int seconds,
  }) async {
    try {
      final res = await _api.scheduleTimer(id, label, seconds);
      return {
        'scheduled': res.scheduled,
        if (res.authorized != null) 'authorized': res.authorized,
        if (res.id != null) 'id': res.id,
        if (res.label != null) 'label': res.label,
        if (res.seconds != null) 'seconds': res.seconds,
        if (res.status != null) 'status': res.status,
        if (res.error != null) 'error': res.error,
      };
    } on MissingPluginException {
      return {'scheduled': false, 'status': 'unavailable'};
    } on PlatformException catch (e) {
      return {
        'scheduled': false,
        'status': e.code == 'channel-error' ? 'unavailable' : 'error',
      };
    }
  }

  Future<Map<String, dynamic>> cancelTimer({
    String? id,
    bool all = false,
  }) async {
    try {
      final res = await _api.cancelTimer(id, all);
      return {
        'cancelled': res.cancelled,
        'count': res.count,
        if (res.error != null) 'error': res.error,
      };
    } on MissingPluginException {
      return {'cancelled': false, 'status': 'unavailable'};
    } on PlatformException catch (e) {
      return {
        'cancelled': false,
        'status': e.code == 'channel-error' ? 'unavailable' : 'error',
      };
    }
  }

  Future<List<Map<String, dynamic>>> listTimers() async {
    try {
      final items = await _api.listTimers();
      return [
        for (final item in items)
          {
            'id': item.id,
            'label': item.label,
            if (item.fireAtIso != null) 'fireAtIso': item.fireAtIso,
          },
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }
}
