import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vosk_flutter_2/vosk_flutter_2.dart';
import 'api_service.dart';

Future<void> _extractZipInIsolate(Map args) async {
  final Uint8List bytes = args['bytes'];
  final String destPath = args['destPath'];
  final archive = ZipDecoder().decodeBytes(bytes);
  for (final file in archive) {
    final filePath = '$destPath/${file.name}';
    if (file.isFile) {
      final outFile = File(filePath);
      await outFile.create(recursive: true);
      await outFile.writeAsBytes(file.content as List<int>);
    } else {
      await Directory(filePath).create(recursive: true);
    }
  }
}

class VoiceService {
  static const String _modelUrl =
      'https://alphacephei.com/vosk/models/vosk-model-small-es-0.42.zip';
  static const String _modelFolder = 'vosk-model-small-es-0.42';
  static const String _voicePrefKey = 'orbit_selected_voice';

  static final AudioPlayer _player = AudioPlayer();
  static final FlutterTts _fallbackTts = FlutterTts();
  static final VoskFlutterPlugin _vosk = VoskFlutterPlugin.instance();

  static Model? _model;
  static Recognizer? _recognizer;
  static SpeechService? _speechService;
  static StreamSubscription? _partialSub;
  static StreamSubscription? _resultSub;
  static Future<String?>? _prepareFuture;
  static Function()? _onStopCallback;

  static TtsVoice voice = ttsVoices[2];
  static bool isListening = false;
  static bool _isSpeaking = false;
  static int _speakSession = 0;
  static int _listenSession = 0;

  static int _localStreamSession = 0;
  static bool _localStreamFirstChunk = true;
  static int _localStreamPending = 0;
  static bool _localStreamFinished = false;
  static Function? _localStreamOnStart;
  static Function()? _localStreamOnEnd;
  static Function(String)? _localStreamOnError;

  static Future<void> loadSavedVoice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getString(_voicePrefKey);
      if (savedId == null || savedId.isEmpty) return;
      final all = await ApiService.getAllVoices();
      for (final v in all) {
        if (v.id == savedId) {
          voice = v;
          return;
        }
      }
    } catch (_) {}
  }

  static Future<void> setVoice(TtsVoice v) async {
    voice = v;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_voicePrefKey, v.id);
    } catch (_) {}
  }

  static Future<String?> prepareModel() {
    _prepareFuture ??= _ensureModelReady();
    return _prepareFuture!;
  }

  static Future<String?> _ensureModelReady() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final modelDir = Directory('${supportDir.path}/$_modelFolder');
      final checkFile = File('${modelDir.path}/conf/model.conf');
      if (await checkFile.exists()) {
        return modelDir.path;
      }

      final response = await http.get(Uri.parse(_modelUrl));
      if (response.statusCode != 200) {
        _prepareFuture = null;
        return null;
      }

      await compute(_extractZipInIsolate, {
        'bytes': response.bodyBytes,
        'destPath': supportDir.path,
      });

      if (await checkFile.exists()) {
        return modelDir.path;
      }
      _prepareFuture = null;
      return null;
    } catch (e) {
      _prepareFuture = null;
      return null;
    }
  }

  static Future<bool> _initVosk(Function(String)? onError) async {
    if (_speechService != null) return true;
    final modelPath = await prepareModel();
    if (modelPath == null) {
      onError?.call('Descargando modelo de voz, intenta de nuevo en unos segundos.');
      return false;
    }
    try {
      _model ??= await _vosk.createModel(modelPath);
      _recognizer ??= await _vosk.createRecognizer(
        model: _model!,
        sampleRate: 16000,
      );
      _speechService ??= await _vosk.initSpeechService(_recognizer!);
      return true;
    } catch (e) {
      onError?.call(e.toString());
      return false;
    }
  }

  static Future<bool> startListening({
    required Function(String, bool) onResult,
    Function(String)? onError,
    Function(String)? onStatus,
    Function()? onStop,
  }) async {
    if (isListening) {
      await stopListening();
    }
    await stop();
    final listenSession = ++_listenSession;
    _onStopCallback = onStop;
    onStatus?.call('preparando');

    final ready = await _initVosk(onError);
    if (listenSession != _listenSession) return false;
    if (!ready || _speechService == null) {
      isListening = false;
      onStatus?.call('error');
      _onStopCallback?.call();
      _onStopCallback = null;
      return false;
    }

    await _partialSub?.cancel();
    await _resultSub?.cancel();

    _partialSub = _speechService!.onPartial().listen((raw) {
      if (!isListening || listenSession != _listenSession) return;
      try {
        final decoded = jsonDecode(raw);
        final partial = (decoded['partial'] ?? '').toString().trim();
        if (partial.isNotEmpty) {
          onResult(partial, false);
        }
      } catch (_) {}
    });

    _resultSub = _speechService!.onResult().listen((raw) async {
      if (!isListening || listenSession != _listenSession) return;
      try {
        final decoded = jsonDecode(raw);
        final text = (decoded['text'] ?? '').toString().trim();
        if (text.isNotEmpty) {
          await stopListening();
          onResult(text, true);
        }
      } catch (_) {}
    });

    try {
      await _speechService!.start();
      if (listenSession != _listenSession) {
        await _speechService?.stop();
        return false;
      }
      isListening = true;
      onStatus?.call('listening');
      return true;
    } catch (e) {
      isListening = false;
      onError?.call(e.toString());
      _onStopCallback?.call();
      _onStopCallback = null;
      return false;
    }
  }

  static Future<void> stopListening() async {
    _listenSession++;
    isListening = false;
    await _partialSub?.cancel();
    await _resultSub?.cancel();
    _partialSub = null;
    _resultSub = null;
    try {
      await _speechService?.stop();
    } catch (_) {}
    _onStopCallback?.call();
    _onStopCallback = null;
  }

  static String clean(String text) {
    return text
        .replaceAll(RegExp(r'```[\s\S]*?```'), '')
        .replaceAll(RegExp(r'`[^`]*`'), '')
        .replaceAll(RegExp(r'\[([^\]]+)\]\([^\)]+\)'), r'$1')
        .replaceAll(
          RegExp(
            r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2300}-\u{23FF}\u{2B50}-\u{2B55}\u{FE0E}\u{FE0F}\u{200D}]',
            unicode: true,
          ),
          '',
        )
        .replaceAll(RegExp(r'[*_~#>]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static List<String> _splitChunks(String text, {int maxLen = 220}) {
    final cleaned = clean(text);
    if (cleaned.isEmpty) return [];
    if (cleaned.length <= maxLen) return [cleaned];
    final sentences = cleaned.split(RegExp(r'(?<=[.!?])\s+'));
    final chunks = <String>[];
    var current = '';
    for (final s in sentences) {
      if (current.isEmpty) {
        current = s;
      } else if (current.length + s.length + 1 <= maxLen) {
        current = '$current $s';
      } else {
        chunks.add(current);
        current = s;
      }
    }
    if (current.isNotEmpty) {
      chunks.add(current);
    }
    return chunks;
  }

  static Future<Uint8List?> _fetchTtsSafe(
    String chunk,
    String activeVoiceId,
  ) async {
    try {
      final bytes = await ApiService.textToSpeech(chunk, activeVoiceId);
      if (bytes.isEmpty) return null;
      return Uint8List.fromList(bytes);
    } catch (_) {
      return null;
    }
  }

  static void _invokeOnStart(Function? cb, int ms) {
    if (cb == null) return;
    try {
      (cb as dynamic)(ms);
    } catch (_) {
      try {
        (cb as dynamic)();
      } catch (_) {}
    }
  }

  static void beginLocalStream({
    Function? onStart,
    Function()? onEnd,
    Function(String)? onError,
  }) {
    _speakSession++;
    _localStreamSession = _speakSession;
    _localStreamFirstChunk = true;
    _localStreamPending = 0;
    _localStreamFinished = false;
    _localStreamOnStart = onStart;
    _localStreamOnEnd = onEnd;
    _localStreamOnError = onError;
    _isSpeaking = true;
  }

  static void pushLocalStreamChunk(String rawChunk, {String? voiceId}) {
    final session = _localStreamSession;
    if (session != _speakSession || !_isSpeaking) return;
    final activeVoiceId = voiceId ?? voice.id;
    if (!ApiService.isLocalVoice(activeVoiceId)) return;

    final cleaned = clean(rawChunk);
    if (cleaned.isEmpty) return;

    final isFirst = _localStreamFirstChunk;
    _localStreamFirstChunk = false;
    _localStreamPending++;

    if (isFirst) {
      _invokeOnStart(_localStreamOnStart, cleaned.length * 70);
    }

    ApiService.speakLocal(cleaned, activeVoiceId, queue: !isFirst).catchError((e) {
      if (session == _speakSession) {
        _localStreamOnError?.call(e.toString());
      }
    }).whenComplete(() {
      if (session != _speakSession) return;
      _localStreamPending--;
      if (_localStreamPending <= 0 && _localStreamFinished) {
        _isSpeaking = false;
        final cb = _localStreamOnEnd;
        _localStreamOnStart = null;
        _localStreamOnEnd = null;
        _localStreamOnError = null;
        cb?.call();
      }
    });
  }

  static void finishLocalStream() {
    final session = _localStreamSession;
    if (session != _speakSession) return;
    _localStreamFinished = true;
    if (_localStreamPending <= 0) {
      _isSpeaking = false;
      final cb = _localStreamOnEnd;
      _localStreamOnStart = null;
      _localStreamOnEnd = null;
      _localStreamOnError = null;
      cb?.call();
    }
  }

  static Future<void> speak(
    String text, {
    String? voiceId,
    Function? onStart,
    Function()? onEnd,
    Function(String)? onError,
  }) async {
    if (isListening) {
      await stopListening();
    }
    await stop();

    final cleaned = clean(text);
    if (cleaned.isEmpty) {
      onEnd?.call();
      return;
    }

    final activeVoiceId = voiceId ?? voice.id;
    _isSpeaking = true;
    final session = ++_speakSession;
    _invokeOnStart(onStart, cleaned.length * 70);

    try {
      if (ApiService.isLocalVoice(activeVoiceId)) {
        final localParts = _splitChunks(cleaned, maxLen: 3500);
        for (var i = 0; i < localParts.length; i++) {
          if (!_isSpeaking || session != _speakSession) break;
          await ApiService.speakLocal(
            localParts[i],
            activeVoiceId,
            queue: i > 0,
          );
        }
        return;
      }

      final chunks = _splitChunks(cleaned, maxLen: 220);
      Future<Uint8List?>? nextAudio = _fetchTtsSafe(chunks[0], activeVoiceId);
      for (var i = 0; i < chunks.length; i++) {
        if (!_isSpeaking || session != _speakSession) break;
        final bytes = await nextAudio;
        if (!_isSpeaking || session != _speakSession) break;
        if (i + 1 < chunks.length) {
          nextAudio = _fetchTtsSafe(chunks[i + 1], activeVoiceId);
        }
        if (bytes != null && bytes.isNotEmpty) {
          final completer = Completer<void>();
          late StreamSubscription sub;
          sub = _player.onPlayerComplete.listen((_) {
            if (!completer.isCompleted) completer.complete();
          });
          await _player.play(BytesSource(bytes));
          await completer.future.timeout(
            const Duration(seconds: 45),
            onTimeout: () {},
          );
          await sub.cancel();
        } else {
          await _fallbackTts.setLanguage('es-ES');
          await _fallbackTts.awaitSpeakCompletion(true);
          await _fallbackTts.speak(chunks[i]);
        }
      }
    } catch (e) {
      onError?.call(e.toString());
    } finally {
      if (session == _speakSession) {
        _isSpeaking = false;
        onEnd?.call();
      }
    }
  }

  static Future<void> stop() async {
    _speakSession++;
    _isSpeaking = false;
    _localStreamPending = 0;
    _localStreamFinished = true;
    _localStreamOnStart = null;
    _localStreamOnEnd = null;
    _localStreamOnError = null;
    try {
      await ApiService.stopLocalSpeech();
    } catch (_) {}
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _fallbackTts.stop();
    } catch (_) {}
  }
}
