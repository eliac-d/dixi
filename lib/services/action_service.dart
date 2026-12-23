import 'package:flutter/services.dart';

class ActionService {
  static const MethodChannel _channel = MethodChannel('orbit/actions');
  static final RegExp _actRegex = RegExp(r'\[ACT:([a-zA-Z0-9_]+)\|([^\]]*)\]');
  static String? lastPhotoPath;

  static ({String command, String value})? extractTag(String text) {
    final match = _actRegex.firstMatch(text);
    if (match == null) return null;
    final command = (match.group(1) ?? '').trim();
    final value = (match.group(2) ?? '').trim();
    if (command.isEmpty) return null;
    return (command: command, value: value);
  }

  static String stripTags(String text) {
    return text.replaceAll(_actRegex, '').replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  static Future<String?> getBattery() async {
    try {
      return await _channel.invokeMethod<String>('getBattery');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> execute(
    String action, {
    Map<String, dynamic>? params,
    String? target,
  }) async {
    try {
      switch (action) {
        case 'openApp':
          final app = (params?['app'] ?? target ?? '').toString().trim();
          if (app.isEmpty) return false;
          return await _channel.invokeMethod<bool>('openApp', {'app': app}) ?? false;
        case 'openSettings':
          final section = (params?['section'] ?? target ?? '').toString().trim();
          return await _channel.invokeMethod<bool>('openSettings', {'section': section}) ?? false;
        case 'flashlight':
          final enabled = params?['enabled'];
          return await _channel.invokeMethod<bool>('flashlight', {
            if (enabled is bool) 'enabled': enabled,
          }) ?? false;
        case 'mediaControl':
          final ctrl = (params?['action'] ?? target ?? 'toggle').toString().trim();
          return await _channel.invokeMethod<bool>('mediaControl', {'action': ctrl}) ?? false;
        case 'playMusic':
          final query = (params?['query'] ?? target ?? '').toString().trim();
          if (query.isEmpty) return false;
          return await _channel.invokeMethod<bool>('playMusic', {'query': query}) ?? false;
        case 'openYouTube':
          final query = (params?['query'] ?? target ?? '').toString().trim();
          if (query.isEmpty) return false;
          return await _channel.invokeMethod<bool>('openYouTube', {'query': query}) ?? false;
        case 'setVolume':
          return await _channel.invokeMethod<bool>('setVolume', {
            if (params?['direction'] != null) 'direction': params!['direction'],
            if (params?['level'] != null) 'level': params!['level'],
            if (target != null && target.isNotEmpty && params?['direction'] == null)
              'direction': target,
          }) ?? false;
        case 'setTimer':
          final seconds = params?['seconds'] is int
              ? params!['seconds'] as int
              : int.tryParse((target ?? '').replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
          if (seconds <= 0) return false;
          return await _channel.invokeMethod<bool>('setTimer', {
            'seconds': seconds,
            'label': (params?['label'] ?? 'Orbit').toString(),
          }) ?? false;
        case 'setAlarm':
          int? hour = params?['hour'] as int?;
          int? minute = params?['minute'] as int?;
          if ((hour == null || minute == null) && target != null) {
            final parts = target.split(':');
            if (parts.length == 2) {
              hour = int.tryParse(parts[0].trim());
              minute = int.tryParse(parts[1].trim());
            }
          }
          if (hour == null || minute == null) return false;
          return await _channel.invokeMethod<bool>('setAlarm', {
            'hour': hour,
            'minute': minute,
            'label': (params?['label'] ?? 'Orbit').toString(),
          }) ?? false;
        case 'openCalendar':
          return await _channel.invokeMethod<bool>('openCalendar', {
            'query': (params?['query'] ?? target ?? '').toString(),
          }) ?? false;
        case 'dialPhone':
          final number = (params?['number'] ?? target ?? '').toString().trim();
          if (number.isEmpty) return false;
          return await _channel.invokeMethod<bool>('dialPhone', {'number': number}) ?? false;
        case 'dialPhoneDirect':
          final number = (params?['number'] ?? target ?? '').toString().trim();
          if (number.isEmpty) return false;
          return await _channel.invokeMethod<bool>('callPhoneDirect', {'number': number}) ?? false;
        case 'takePhoto':
          lastPhotoPath = null;
          final savedPath = await _channel.invokeMethod<String>('takePhotoWithPath', {
            'lens': (params?['lens'] ?? 'back').toString(),
            'flash': params?['flash'] == true,
          });
          if (savedPath != null && savedPath.isNotEmpty) {
            lastPhotoPath = savedPath;
            return true;
          }
          return false;
        case 'toggleWifi':
          return await _channel.invokeMethod<bool>('toggleWifi', {
            if (params?['enabled'] is bool) 'enabled': params!['enabled'],
          }) ?? false;
        case 'toggleBluetooth':
          return await _channel.invokeMethod<bool>('toggleBluetooth', {
            if (params?['enabled'] is bool) 'enabled': params!['enabled'],
          }) ?? false;
        case 'toggleAirplane':
          return await _channel.invokeMethod<bool>('toggleAirplane', {
            if (params?['enabled'] is bool) 'enabled': params!['enabled'],
          }) ?? false;
        case 'setBrightness':
          return await _channel.invokeMethod<bool>('setBrightness', {
            if (params?['direction'] != null) 'direction': params!['direction'],
            if (params?['level'] != null) 'level': params!['level'],
          }) ?? false;
        case 'openWhatsApp':
          return await _channel.invokeMethod<bool>('openWhatsApp', {
            'phone': (params?['phone'] ?? '').toString(),
            'text': (params?['text'] ?? target ?? '').toString(),
          }) ?? false;
        case 'openMaps':
          final query = (params?['query'] ?? target ?? '').toString().trim();
          return await _channel.invokeMethod<bool>('openMaps', {'query': query}) ?? false;
        case 'openUrl':
          final url = (params?['url'] ?? target ?? '').toString().trim();
          if (url.isEmpty) return false;
          return await _channel.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
        default:
          return false;
      }
    } catch (_) {
      return false;
    }
  }
}
