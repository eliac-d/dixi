import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'auth_service.dart';

class ApiConfig {
  static const String baseUrl = 'https://orbit.dictolat.workers.dev';
  static const String chatPath = '/v1/chat';
  static const String ttsPath = '/v1/tts';
  static const Duration timeout = Duration(seconds: 60);
}

class TtsVoice {
  final String id;
  final String name;
  final String locale;
  final bool isLocal;
  const TtsVoice(
    this.id,
    this.name, {
    this.locale = 'es',
    this.isLocal = false,
  });
}

const List<TtsVoice> ttsVoices = [
  TtsVoice('1', 'Dalia (MX)'),
  TtsVoice('2', 'Jorge (MX)'),
  TtsVoice('3', 'Gonzalo (CO)'),
  TtsVoice('4', 'Salomé (CO)'),
  TtsVoice('5', 'Álvaro (ES)'),
  TtsVoice('6', 'Elvira (ES)'),
  TtsVoice('7', 'Tomás (AR)'),
  TtsVoice('8', 'Elena (AR)'),
  TtsVoice('9', 'Alonso (US)'),
  TtsVoice('10', 'Paloma (US)'),
  TtsVoice('11', 'Catalina (CL)'),
  TtsVoice('12', 'Alex (PE)'),
];

class ApiService {
  static String? token;
  static final http.Client _client = http.Client();
  static const MethodChannel _localTtsChannel = MethodChannel('orbit/tts');
  static final Map<String, List<int>> _ttsCache = {};
  static List<TtsVoice>? _localVoicesCache;

  static Future<String> _getToken() async {
    final activeToken = token ?? await AuthService.getToken();
    if (activeToken == null || activeToken.isEmpty) {
      throw Exception('Usuario no autenticado');
    }
    token = activeToken;
    return activeToken;
  }

  static String _extract(dynamic d) {
    if (d is String) return d;
    if (d is Map) {
      for (final k in [
        'reply',
        'response',
        'text',
        'message',
        'answer',
        'result',
        'content',
      ]) {
        final v = d[k];
        if (v is String && v.isNotEmpty) return v;
        if (v is Map) {
          final r = _extract(v);
          if (r.isNotEmpty) return r;
        }
      }
      final choices = d['choices'];
      if (choices is List && choices.isNotEmpty) {
        final r = _extract(choices.first);
        if (r.isNotEmpty) return r;
      }
      final data = d['data'];
      if (data != null) return _extract(data);
    }
    return '';
  }

  static Future<String> sendChat(List messages) async {
    final activeToken = await _getToken();
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $activeToken',
    };
    final lastMessage =
        messages.isNotEmpty ? (messages.last['content'] ?? '').toString() : '';
    final res = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}${ApiConfig.chatPath}'),
          headers: headers,
          body: jsonEncode({'message': lastMessage, 'messages': messages}),
        )
        .timeout(ApiConfig.timeout);
    if (res.statusCode != 200) {
      throw Exception('Error ${res.statusCode}');
    }
    final reply = _extract(jsonDecode(utf8.decode(res.bodyBytes))).trim();
    if (reply.isEmpty) throw Exception('Respuesta vacía');
    return reply;
  }

  static Future<List<TtsVoice>> getLocalVoices({bool refresh = false}) async {
    if (!refresh && _localVoicesCache != null) {
      return _localVoicesCache!;
    }
    try {
      final raw = await _localTtsChannel.invokeMethod<List<dynamic>>('getVoices');
      if (raw == null) return [];
      final seen = <String>{};
      final voices = <TtsVoice>[];
      for (final item in raw) {
        if (item is Map) {
          final id = (item['id'] ?? item['name'] ?? '').toString().trim();
          final name = (item['name'] ?? item['label'] ?? id).toString().trim();
          final locale = (item['locale'] ?? 'es').toString().trim();
          if (id.isNotEmpty && seen.add(id)) {
            voices.add(
              TtsVoice(
                'local:$id',
                '$name (Dispositivo)',
                locale: locale,
                isLocal: true,
              ),
            );
          }
        } else if (item is String && item.trim().isNotEmpty) {
          final id = item.trim();
          if (seen.add(id)) {
            voices.add(
              TtsVoice(
                'local:$id',
                '$id (Dispositivo)',
                isLocal: true,
              ),
            );
          }
        }
      }
      _localVoicesCache = voices;
      return voices;
    } catch (_) {
      return [];
    }
  }

  static Future<List<TtsVoice>> getAllVoices({bool refreshLocal = false}) async {
    final local = await getLocalVoices(refresh: refreshLocal);
    return [...ttsVoices, ...local];
  }

  static bool isLocalVoice(String voiceId) => voiceId.startsWith('local:');

  static Future<void> speakLocal(String text, String voiceId) async {
    final cleanId =
        voiceId.startsWith('local:') ? voiceId.substring(6) : voiceId;
    await _localTtsChannel.invokeMethod('speak', {
      'text': text,
      'voice': cleanId,
    });
  }

  static Future<void> stopLocalSpeech() async {
    try {
      await _localTtsChannel.invokeMethod('stop');
    } catch (_) {}
  }

  static Future<List<int>> textToSpeech(String text, String voiceId) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) throw Exception('Texto vacío');
    final cacheKey = '$voiceId|$cleanText';
    final cached = _ttsCache[cacheKey];
    if (cached != null) return cached;

    final activeToken = await _getToken();
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $activeToken',
    };
    final res = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}${ApiConfig.ttsPath}'),
          headers: headers,
          body: jsonEncode({'text': cleanText, 'voice': voiceId}),
        )
        .timeout(ApiConfig.timeout);
    if (res.statusCode != 200) {
      throw Exception('Error ${res.statusCode}');
    }
    List<int> audioBytes;
    final type = res.headers['content-type'] ?? '';
    if (type.contains('json')) {
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      if (d is Map) {
        final b64 = d['audio'] ?? d['base64'];
        if (b64 is String && b64.isNotEmpty) {
          audioBytes = base64Decode(b64.contains(',') ? b64.split(',').last : b64);
          _saveTtsCache(cacheKey, audioBytes);
          return audioBytes;
        }
        final url = d['url'] ?? d['audio_url'];
        if (url is String && url.isNotEmpty) {
          final a = await _client.get(Uri.parse(url)).timeout(ApiConfig.timeout);
          if (a.statusCode == 200) {
            audioBytes = a.bodyBytes;
            _saveTtsCache(cacheKey, audioBytes);
            return audioBytes;
          }
        }
      }
      throw Exception('TTS sin audio');
    }
    audioBytes = res.bodyBytes;
    _saveTtsCache(cacheKey, audioBytes);
    return audioBytes;
  }

  static Stream<List<int>> textToSpeechStream(
    String text,
    String voiceId,
  ) async* {
    final chunks = _splitChunks(text);
    if (chunks.isEmpty) return;
    final futures = chunks.map((c) => textToSpeech(c, voiceId)).toList();
    for (final future in futures) {
      yield await future;
    }
  }

  static List<String> _splitChunks(String text) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return [];
    final parts = cleaned.split(RegExp(r'(?<=[.!?])\s+'));
    final chunks = <String>[];
    final buffer = StringBuffer();
    for (final part in parts) {
      final p = part.trim();
      if (p.isEmpty) continue;
      if (buffer.isNotEmpty && buffer.length + p.length > 160) {
        chunks.add(buffer.toString().trim());
        buffer.clear();
      }
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(p);
    }
    if (buffer.isNotEmpty) {
      chunks.add(buffer.toString().trim());
    }
    return chunks;
  }

  static void _saveTtsCache(String key, List<int> bytes) {
    if (_ttsCache.length >= 24) {
      _ttsCache.remove(_ttsCache.keys.first);
    }
    _ttsCache[key] = bytes;
  }
}
