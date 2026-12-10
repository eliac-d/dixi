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
  static Completer<void>? _playCompleter;
  static VoidCallback? _onStop;
  static bool _sttReady = false;
  static int _token = 0;

  static TtsVoice voice = ttsVoices[2];

  static bool get isListening => _stt.isListening;

  static String clean(String t) {
    var s = t.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
    s = s.replaceAll(RegExp(r'`[^`]*`'), ' ');
    s = s.replaceAll(RegExp(r'https?://\S+'), ' ');
    s = s.replaceAll(RegExp(r'<[^>]*>'), ' ');
    s = s.replaceAll(
      RegExp(
        r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE00}-\u{FE0F}\u{1F1E6}-\u{1F1FF}]',
        unicode: true,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'\b\d{5,}\b'), ' ');
    s = s.replaceAll(RegExp(r'[*_#>|~•■▼►\[\](){}]'), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static List<String> _splitChunks(String text, {int maxLen = 280}) {
    if (text.length <= maxLen) return [text];

    final sentences = text
        .split(RegExp(r'(?<=[.!?\n])\s+'))
        .where((s) => s.trim().isNotEmpty)
        .toList();

    final List<String> chunks = [];
    String current = '';

    for (final sentence in sentences) {
      if (sentence.length > maxLen) {
        if (current.isNotEmpty) {
          chunks.add(current.trim());
          current = '';
        }
        final parts = sentence.split(RegExp(r'(?<=[,;:])\s+'));
        for (final part in parts) {
          if (part.length > maxLen) {
            if (current.isNotEmpty) {
              chunks.add(current.trim());
              current = '';
            }
            int start = 0;
            while (start < part.length) {
              int end = (start + maxLen < part.length) ? start + maxLen : part.length;
              if (end < part.length) {
                final space = part.lastIndexOf(' ', end);
                if (space > start + 80) end = space;
              }
              chunks.add(part.substring(start, end).trim());
              start = end + 1;
            }
          } else if (current.isEmpty) {
            current = part;
          } else if (current.length + 1 + part.length <= maxLen) {
            current = '$current $part';
          } else {
            chunks.add(current.trim());
            current = part;
          }
        }
      } else if (current.isEmpty) {
        current = sentence;
      } else if (current.length + 1 + sentence.length <= maxLen) {
        current = '$current $sentence';
      } else {
        chunks.add(current.trim());
        current = sentence;
      }
    }

    if (current.trim().isNotEmpty) {
      chunks.add(current.trim());
    }

    return chunks;
  }

  static Future<void> speak(
    String text, {
    String? voiceId,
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
    final targetVoice = voiceId ?? voice.id;
    final chunks = _splitChunks(spoken);

    try {
      Future<List<int>>? nextFetch = ApiService.textToSpeech(chunks[0], targetVoice);
      bool started = false;

      for (int i = 0; i < chunks.length; i++) {
        if (my != _token || nextFetch == null) return;

        final bytes = await nextFetch;
        if (my != _token) return;

        Future<List<int>>? upcomingFetch;
        if (i + 1 < chunks.length) {
          upcomingFetch = ApiService.textToSpeech(chunks[i + 1], targetVoice);
        }

        final completer = Completer<void>();
        _playCompleter = completer;

        await _completeSub?.cancel();
        _completeSub = _player.onPlayerComplete.listen((_) {
          if (!completer.isCompleted) {
            completer.complete();
          }
        });

        await _player.play(BytesSource(Uint8List.fromList(bytes)));
        if (my != _token) return;

        if (!started) {
          started = true;
          onStart?.call(spoken.length * 62);
        }

        await completer.future;
        if (my != _token) return;

        nextFetch = upcomingFetch;
      }

      if (my == _token) {
        onEnd?.call();
      }
    } catch (e) {
      if (my == _token) {
        onEnd?.call();
        onError?.call(e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  static Future<void> stop() async {
    _token++;
    if (_playCompleter != null && !_playCompleter!.isCompleted) {
      _playCompleter!.complete();
    }
    _playCompleter = null;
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
