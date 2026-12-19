import 'package:flutter/services.dart';

/// iOS ネイティブ (`NotificationPlugin.swift`) でタイマー・ローカル通知を管理するサービス。
class NotificationService() {
  static const _channel = MethodChannel('ai_bot/notifications');

  Future<Map<String, dynamic>> scheduleTimer({
    required String id,
    required String label,
    required int seconds,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'scheduleTimer',
        {
          'id': id,
          'label': label,
          'seconds': seconds,
        },
      );
      return raw?.map((k, v) => MapEntry('$k', v)) ??
          {'scheduled': false, 'status': 'unavailable'};
    } on MissingPluginException {
      return {'scheduled': false, 'status': 'unavailable'};
    } on PlatformException {
      return {'scheduled': false, 'status': 'error'};
    }
  }

  Future<Map<String, dynamic>> cancelTimer({
    String? id,
    bool all = false,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'cancelTimer',
        {
          'id': ?id,
          'all': all,
        },
      );
      return raw?.map((k, v) => MapEntry('$k', v)) ??
          {'cancelled': false, 'status': 'unavailable'};
    } on MissingPluginException {
      return {'cancelled': false, 'status': 'unavailable'};
    } on PlatformException {
      return {'cancelled': false, 'status': 'error'};
    }
  }

  Future<List<Map<String, dynamic>>> listTimers() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'listTimers',
      );
      final items = raw?['timers'];
      if (items is! List) {
        return const [];
      }
      return [
        for (final item in items)
          if (item is Map<Object?, Object?>)
            item.map((k, v) => MapEntry('$k', v)),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }
}
