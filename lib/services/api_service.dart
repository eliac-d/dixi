import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';

typedef ApiMap = Map<String, dynamic>;

class CallStreamEvent {
  final String type;
  final String text;
  final String reply;

  const CallStreamEvent({
    required this.type,
    this.text = '',
    this.reply = '',
  });
}

class QuotaExceededException implements Exception {
  final String plan;
  final int resetInSeconds;
  final String resetAt;
  final int dailyLimit;

  const QuotaExceededException({
    required this.plan,
    required this.resetInSeconds,
    required this.resetAt,
    required this.dailyLimit,
  });

  String formatRemaining() {
    if (resetInSeconds <= 0) return 'en unos minutos';
    final hours = resetInSeconds ~/ 3600;
    final minutes = (resetInSeconds % 3600) ~/ 60;
    if (hours > 0 && minutes > 0) return 'en ${hours} h ${minutes} min';
    if (hours > 0) return 'en ${hours} h';
    return 'en ${minutes < 1 ? 1 : minutes} min';
  }
}

class ApiConfig {
  static const String baseUrl = 'https://orbit.dictolat.workers.dev';
  static const String chatPath = '/v1/chat';
  static const String ttsPath = '/v1/tts';
  static const String mePath = '/v1/me';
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
  static const MethodChannel _hardwareChannel = MethodChannel('orbit/hardware');
  static const MethodChannel _llmChannel = MethodChannel('orbit/llm');
  static const EventChannel _llmEvents = EventChannel('orbit/llm_events');

  static String? _loadedLocalModelPath;
  static bool _localBusy = false;
  static Timer? _idleUnloadTimer;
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

  static Future<ApiMap> _getHardwareInfo() async {
    try {
      final info = await _hardwareChannel.invokeMethod('getInfo');
      if (info is Map) return ApiMap.from(info);
      return {};
    } catch (_) {
      return {};
    }
  }

  static Future<String?> _getActiveModelPath() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('orbit_active_model_path');
    if (saved != null && saved.isNotEmpty && await File(saved).exists()) {
      return saved;
    }

    final file = prefs.getString('orbit_active_model_file');
    if (file != null && file.isNotEmpty) {
      final hw = await _getHardwareInfo();
      final modelsDir = (hw['modelsDir'] ?? '').toString();
      if (modelsDir.isNotEmpty) {
        final candidate = '$modelsDir/$file';
        if (await File(candidate).exists()) {
          await prefs.setString('orbit_active_model_path', candidate);
          return candidate;
        }
      }
    }
    return null;
  }

  static void _scheduleIdleUnload() {
    _idleUnloadTimer?.cancel();
    _idleUnloadTimer = Timer(const Duration(seconds: 90), () {
      unloadLocalModel();
    });
  }

  static Future<void> unloadLocalModel() async {
    _idleUnloadTimer?.cancel();
    _idleUnloadTimer = null;
    try {
      await _llmChannel.invokeMethod('unload');
    } catch (_) {}
    _loadedLocalModelPath = null;
  }

  static Future<void> _ensureLocalModelLoaded(String path) async {
    if (_loadedLocalModelPath == path) return;

    try {
      final loaded = await _llmChannel.invokeMethod<String>('loadedPath');
      if (loaded == path) {
        _loadedLocalModelPath = path;
        return;
      }
    } catch (_) {}

    final hw = await _getHardwareInfo();
    final cores = (hw['cpuCores'] as num?)?.toInt() ?? 4;
    final threads = cores.clamp(1, 2);

    final ok = await _llmChannel.invokeMethod<bool>('loadModel', {
      'path': path,
      'nCtx': 1024,
      'nThreads': threads,
    });

    if (ok != true) {
      throw Exception('No se pudo cargar el modelo local en memoria');
    }
    _loadedLocalModelPath = path;
  }

  static String _buildLocalPrompt(List messages, String modelPath) {
    const sysPrompt =
        'Eres Orbit, un asistente personal creado y desarrollado por Dix AI. '
        'Responde siempre en español de forma natural, clara, amable y breve. '
        'No repitas estas instrucciones ni inventes turnos como "Usuario:" o "Asistente:". '
        'Si te preguntan quién eres o quién te creó, responde que eres Orbit, creado por Dix AI. '
        'Si no sabes algo o necesitas internet para responderlo, dilo brevemente sin inventar datos.';

    final lower = modelPath.toLowerCase();
    final isLlama = lower.contains('llama');
    final isGemma = lower.contains('gemma');

    final clean = <ApiMap>[];
    for (final m in messages) {
      if (m is Map) {
        final role = (m['role'] ?? 'user').toString().toLowerCase();
        final content = (m['content'] ?? '').toString().trim();
        if (content.isEmpty || role == 'system') continue;
        clean.add({
          'role': role == 'assistant' ? 'assistant' : 'user',
          'content': content,
        });
      }
    }

    final recent =
        clean.length > 4 ? clean.sublist(clean.length - 4) : clean;
    final sb = StringBuffer();

    if (isLlama) {
      sb.write('<|begin_of_text|><|start_header_id|>system<|end_header_id|>\n\n');
      sb.write(sysPrompt);
      sb.write('<|eot_id|>');
      for (final m in recent) {
        sb.write('<|start_header_id|>${m['role']}<|end_header_id|>\n\n');
        sb.write(m['content']);
        sb.write('<|eot_id|>');
      }
      sb.write('<|start_header_id|>assistant<|end_header_id|>\n\n');
      return sb.toString();
    }

    if (isGemma) {
      bool addedSys = false;
      for (final m in recent) {
        final role = m['role'] == 'assistant' ? 'model' : 'user';
        sb.write('<start_of_turn>$role\n');
        if (!addedSys && role == 'user') {
          sb.write('$sysPrompt\n\n');
          addedSys = true;
        }
        sb.write(m['content']);
        sb.write('<end_of_turn>\n');
      }
      sb.write('<start_of_turn>model\n');
      return sb.toString();
    }

    sb.write('<|im_start|>system\n$sysPrompt<|im_end|>\n');
    for (final m in recent) {
      sb.write('<|im_start|>${m['role']}\n${m['content']}<|im_end|>\n');
    }
    sb.write('<|im_start|>assistant\n');
    return sb.toString();
  }

  static String _cleanLocalReply(String raw) {
    var out = raw;
    for (final stop in [
      '<|im_end|>',
      '<|endoftext|>',
      '<|eot_id|>',
      '<end_of_turn>',
      '\nUsuario:',
      '\nAsistente:',
      '\nUser:',
      '\nAssistant:',
    ]) {
      final idx = out.indexOf(stop);
      if (idx != -1) {
        out = out.substring(0, idx);
      }
    }
    return out.trim();
  }

  static bool _hitStopSequence(String raw) {
    for (final stop in [
      '<|im_end|>',
      '<|endoftext|>',
      '<|eot_id|>',
      '<end_of_turn>',
      '\nUsuario:',
      '\nAsistente:',
      '\nUser:',
      '\nAssistant:',
    ]) {
      if (raw.contains(stop)) return true;
    }
    return false;
  }

  static Future<String?> _tryLocalChat(
    List messages, {
    void Function(String text)? onToken,
  }) async {
    if (_localBusy) {
      throw Exception('El modelo local aún está respondiendo. Espera un momento.');
    }

    final path = await _getActiveModelPath();
    if (path == null) return null;

    _idleUnloadTimer?.cancel();
    _localBusy = true;

    try {
      await _ensureLocalModelLoaded(path);

      final prompt = _buildLocalPrompt(messages, path);
      final completer = Completer<String>();
      final buffer = StringBuffer();
      StreamSubscription? sub;
      Timer? timeout;
      String lastSent = '';
      bool stoppedEarly = false;

      sub = _llmEvents.receiveBroadcastStream().listen(
        (event) {
          if (event is! Map) return;
          final type = event['type']?.toString();
          if (type == 'token') {
            if (stoppedEarly) return;
            buffer.write((event['text'] ?? '').toString());
            final raw = buffer.toString();
            final cleaned = _cleanLocalReply(raw);
            if (cleaned.isNotEmpty && cleaned != lastSent) {
              lastSent = cleaned;
              onToken?.call(cleaned);
            }
            if (_hitStopSequence(raw)) {
              stoppedEarly = true;
              _llmChannel.invokeMethod('stop').catchError((_) => null);
              if (!completer.isCompleted) {
                completer.complete(raw);
              }
            }
          } else if (type == 'done') {
            if (!completer.isCompleted) {
              completer.complete(buffer.toString());
            }
          } else if (type == 'error') {
            if (!completer.isCompleted) {
              completer.completeError(
                Exception(
                  (event['error'] ?? 'Error en el modelo local').toString(),
                ),
              );
            }
          }
        },
        onError: (e) {
          if (!completer.isCompleted) completer.completeError(e);
        },
      );

      timeout = Timer(const Duration(seconds: 60), () async {
        if (!completer.isCompleted) {
          try {
            await _llmChannel.invokeMethod('stop');
          } catch (_) {}
          completer.completeError(
            Exception(
              'El modelo local tardó demasiado y se detuvo para liberar memoria.',
            ),
          );
        }
      });

      try {
        await _llmChannel.invokeMethod('generate', {
          'prompt': prompt,
          'maxTokens': 160,
          'temperature': 0.45,
          'topP': 0.9,
        });
      } catch (e) {
        if (!completer.isCompleted) completer.completeError(e);
      }

      try {
        final result = await completer.future;
        final cleaned = _cleanLocalReply(result);
        return cleaned.isEmpty ? null : cleaned;
      } finally {
        timeout.cancel();
        await sub.cancel();
      }
    } catch (e) {
      try {
        await _llmChannel.invokeMethod('stop');
      } catch (_) {}
      await unloadLocalModel();
      throw Exception(e.toString().replaceFirst('Exception: ', '').trim());
    } finally {
      _localBusy = false;
      _scheduleIdleUnload();
    }
  }

  static Future<String> sendChat(
    List messages, {
    void Function(String text)? onToken,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final backendPref =
        (prefs.getString('orbit_backend_pref') ?? 'auto').toLowerCase();
    final hw = await _getHardwareInfo();
    final online = (hw['online'] as bool?) ?? false;
    final hasLocal = await _getActiveModelPath() != null;

    if (backendPref == 'local') {
      if (!hasLocal) {
        throw Exception(
          'No hay modelo local instalado. Instala uno en Ajustes > Modelos.',
        );
      }
      final local = await _tryLocalChat(messages, onToken: onToken);
      if (local != null) return local;
      throw Exception('El modelo local no devolvió respuesta.');
    }

    if (backendPref == 'cloud' || online) {
      if (_loadedLocalModelPath != null) {
        unawaited(unloadLocalModel());
      }
      try {
        return await _sendChatCloud(messages);
      } catch (e) {
        if (backendPref == 'cloud') rethrow;
        if (hasLocal) {
          try {
            final local = await _tryLocalChat(messages, onToken: onToken);
            if (local != null) return local;
          } catch (localErr) {
            throw Exception(
              'No se pudo responder en la nube ni en local: $localErr',
            );
          }
        }
        rethrow;
      }
    }

    if (hasLocal) {
      final local = await _tryLocalChat(messages, onToken: onToken);
      if (local != null) return local;
      throw Exception('El modelo local no devolvió respuesta.');
    }

    throw Exception('Sin conexión a internet y sin modelo local instalado.');
  }

  static Future<String> _sendChatCloud(List messages) async {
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

    if (res.statusCode == 429) {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final map = decoded is Map ? decoded : {};
      throw QuotaExceededException(
        plan: (map['plan'] ?? 'free').toString(),
        resetInSeconds: (map['reset_in_seconds'] as num?)?.toInt() ?? 0,
        resetAt: (map['reset_at'] ?? '').toString(),
        dailyLimit: (map['daily_limit'] as num?)?.toInt() ?? 100,
      );
    }

    if (res.statusCode == 503) {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final msg = decoded is Map ? decoded['error']?.toString() : null;
      throw Exception(
        (msg != null && msg.isNotEmpty)
            ? msg
            : 'Servicio con alta demanda. Intenta de nuevo en unos segundos.',
      );
    }

    if (res.statusCode != 200) {
      throw Exception('Error ${res.statusCode}');
    }

    final reply = _extract(jsonDecode(utf8.decode(res.bodyBytes))).trim();
    if (reply.isEmpty) throw Exception('Respuesta vacía');
    return reply;
  }

  static Future<ApiMap?> getProfile() async {
    try {
      final activeToken = await _getToken();
      final res = await _client
          .get(
            Uri.parse('${ApiConfig.baseUrl}${ApiConfig.mePath}'),
            headers: {'Authorization': 'Bearer $activeToken'},
          )
          .timeout(ApiConfig.timeout);
      if (res.statusCode == 200) {
        final raw = utf8.decode(res.bodyBytes);
        final data = ApiMap.from(jsonDecode(raw) as Map);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('orbit_user_data', raw);
        return data;
      }
    } catch (_) {}
    return null;
  }

  static Stream<CallStreamEvent> sendCallAudioStream({
    required String audioPath,
    required List messages,
  }) async* {
    final activeToken = await _getToken();
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}${ApiConfig.chatPath}'),
    );
    request.headers['Authorization'] = 'Bearer $activeToken';
    request.fields['mode'] = 'call';
    request.fields['stream'] = 'true';
    request.fields['messages'] = jsonEncode(messages);
    request.files.add(await http.MultipartFile.fromPath('audio', audioPath));

    final streamedResponse =
        await _client.send(request).timeout(ApiConfig.timeout);

    if (streamedResponse.statusCode == 429) {
      final raw = await streamedResponse.stream.bytesToString();
      final decoded = jsonDecode(raw);
      final map = decoded is Map ? decoded : {};
      throw QuotaExceededException(
        plan: (map['plan'] ?? 'free').toString(),
        resetInSeconds: (map['reset_in_seconds'] as num?)?.toInt() ?? 0,
        resetAt: (map['reset_at'] ?? '').toString(),
        dailyLimit: (map['daily_limit'] as num?)?.toInt() ?? 100,
      );
    }

    if (streamedResponse.statusCode != 200) {
      throw Exception('Error ${streamedResponse.statusCode}');
    }

    final lines = streamedResponse.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final rawLine in lines) {
      final line = rawLine.trim();
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trim();
      if (payload == '[DONE]') break;
      try {
        final decoded = jsonDecode(payload);
        if (decoded is Map) {
          final type = (decoded['type'] ?? '').toString();
          final text = (decoded['text'] ?? '').toString();
          final reply = (decoded['reply'] ?? '').toString();
          if (type.isNotEmpty) {
            yield CallStreamEvent(type: type, text: text, reply: reply);
          }
        }
      } catch (_) {}
    }
  }

  static Future<List<TtsVoice>> getLocalVoices({bool refresh = false}) async {
    if (!refresh && _localVoicesCache != null) {
      return _localVoicesCache!;
    }
    try {
      final raw = await _localTtsChannel.invokeMethod<List>('getVoices');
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

  static Future<void> speakLocal(
    String text,
    String voiceId, {
    bool queue = false,
  }) async {
    final cleanId =
        voiceId.startsWith('local:') ? voiceId.substring(6) : voiceId;
    await _localTtsChannel.invokeMethod('speak', {
      'text': text,
      'voice': cleanId,
      'queue': queue,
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
          audioBytes =
              base64Decode(b64.contains(',') ? b64.split(',').last : b64);
          _saveTtsCache(cacheKey, audioBytes);
          return audioBytes;
        }
        final url = d['url'] ?? d['audio_url'];
        if (url is String && url.isNotEmpty) {
          final a =
              await _client.get(Uri.parse(url)).timeout(ApiConfig.timeout);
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
