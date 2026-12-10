import 'dart:async';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'api_service.dart';
import 'permission_service.dart';

class VoiceService {
  static final AudioPlayer _player = AudioPlayer();
  static final SpeechToText _stt = SpeechToText();
  static StreamSubscription<void>? _completeSub;
  static VoidCallback? _onStop;
  static bool _sttReady = false;
  static int _token = 0;

  static TtsVoice voice = ttsVoices[2];

  static bool get isListening => _stt.isListening;

  static String clean(String t) {
    var s = t.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
    s = s.replaceAll(RegExp(r'`[^`]*`'), ' ');
    s = s.replaceAll(RegExp(r'https?://\S+'), ' ');
    s = s.replaceAll(RegExp(r'\d{6,}'), ' ');
    s = s.replaceAll(RegExp(r'[*_#>|~]+'), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static Future<void> speak(
    String text, {
    void Function(int ms)? onStart,
    VoidCallback? onEnd,
    void Function(String error)? onError,
  }) async {
    final spoken = clean(text);
    if (spoken.isEmpty) {
      onEnd?.call();
      return;
    }
    await stop();
    final my = ++_token;
    try {
      final bytes = await ApiService.textToSpeech(spoken, voice.id);
      if (my != _token) return;
      _completeSub = _player.onPlayerComplete.listen((_) {
        if (my == _token) onEnd?.call();
      });
      await _player.play(
        BytesSource(Uint8List.fromList(bytes), mimeType: 'audio/mpeg'),
      );
      if (my != _token) return;
      onStart?.call(spoken.length * 62);
    } catch (e) {
      if (my == _token) {
        onEnd?.call();
        onError?.call(e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  static Future<void> stop() async {
    _token++;
    await _completeSub?.cancel();
    _completeSub = null;
    try {
      await _player.stop();
    } catch (_) {}
  }

  static Future<bool> startListening({
    required void Function(String text, bool done) onResult,
    VoidCallback? onStop,
  }) async {
    if (!await PermissionService.ensureMicrophone()) return false;
    _onStop = onStop;
    if (!_sttReady) {
      _sttReady = await _stt.initialize(
        onStatus: (s) {
          if (s == 'done' || s == 'notListening') _onStop?.call();
        },
        onError: (_) => _onStop?.call(),
      );
    }
    if (!_sttReady) return false;
    await _stt.listen(
      onResult: (r) => onResult(r.recognizedWords, r.finalResult),
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
    );
    return true;
  }

  static Future<void> stopListening() async {
    try {
      await _stt.stop();
    } catch (_) {}
  }
}
