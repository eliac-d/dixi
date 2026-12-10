import 'dart:convert';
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
  const TtsVoice(this.id, this.name);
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
      for (final k in ['reply', 'response', 'text', 'message', 'answer', 'result', 'content']) {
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
    final lastMessage = messages.isNotEmpty ? (messages.last['content'] ?? '').toString() : '';
    final res = await http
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

  static Future<List<int>> textToSpeech(String text, String voiceId) async {
    final activeToken = await _getToken();
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $activeToken',
    };
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}${ApiConfig.ttsPath}'),
          headers: headers,
          body: jsonEncode({'text': text, 'voice': voiceId}),
        )
        .timeout(ApiConfig.timeout);
    if (res.statusCode != 200) {
      throw Exception('Error ${res.statusCode}');
    }
    final type = res.headers['content-type'] ?? '';
    if (type.contains('json')) {
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      if (d is Map) {
        final b64 = d['audio'] ?? d['base64'];
        if (b64 is String && b64.isNotEmpty) {
          return base64Decode(b64.contains(',') ? b64.split(',').last : b64);
        }
        final url = d['url'] ?? d['audio_url'];
        if (url is String && url.isNotEmpty) {
          final a = await http.get(Uri.parse(url)).timeout(ApiConfig.timeout);
          if (a.statusCode == 200) return a.bodyBytes;
        }
      }
      throw Exception('TTS sin audio');
    }
    return res.bodyBytes;
  }
}
