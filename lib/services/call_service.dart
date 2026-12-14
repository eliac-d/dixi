import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'api_service.dart';
import 'chat_store.dart';
import 'voice_service.dart';

typedef CallMessage = Map<String, String>;

class CallService extends ChangeNotifier {
  static final CallService instance = CallService._();
  CallService._() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const MethodChannel _channel = MethodChannel('orbit/call');
  final AudioPlayer _sfxPlayer = AudioPlayer();
  final AudioRecorder _recorder = AudioRecorder();

  bool isInCall = false;
  bool isMuted = false;
  bool isListening = false;
  bool isSpeaking = false;
  bool isThinking = false;
  int seconds = 0;
  String status = 'Conectando...';
  String transcript = '';
  String reply = '';

  Timer? _timer;
  Timer? _vadTimer;
  int _turnEpoch = 0;
  String _conversationId = '';
  final List<CallMessage> _history = [];
  final List<CallMessage> _storedMessages = [];
  final List<String> _speechQueue = [];
  bool _isDrainingSpeech = false;
  bool _streamDone = false;

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onHangUp') {
      await endCall(playEndSound: true);
    }
  }

  Future<void> _playSfx(String assetName) async {
    try {
      await _sfxPlayer.stop();
      await _sfxPlayer.play(AssetSource(assetName));
    } catch (_) {}
  }

  void _setStatus(String text) {
    status = text;
    notifyListeners();
    if (isInCall) {
      _channel.invokeMethod('updateStatus', {'text': text}).catchError((_) {});
    }
  }

  Future<void> startCall() async {
    if (isInCall) return;
    isInCall = true;
    isMuted = false;
    isListening = false;
    isSpeaking = false;
    isThinking = false;
    seconds = 0;
    transcript = '';
    reply = '';
    _turnEpoch++;
    _history.clear();
    _storedMessages.clear();
    _speechQueue.clear();
    _isDrainingSpeech = false;
    _streamDone = false;
    _conversationId = DateTime.now().millisecondsSinceEpoch.toString();
    status = 'Conectando...';
    notifyListeners();

    try {
      await _channel.invokeMethod('startCall');
    } catch (_) {}

    await _playSfx('call_start.wav');

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!isInCall) return;
      seconds++;
      notifyListeners();
    });

    await Future.delayed(const Duration(milliseconds: 450));
    if (isInCall) {
      await _listenLoop();
    }
  }

  Future<void> _stopRecorderSafely({bool deleteFile = false}) async {
    _vadTimer?.cancel();
    _vadTimer = null;
    try {
      if (await _recorder.isRecording()) {
        final path = await _recorder.stop();
        if (deleteFile && path != null && path.isNotEmpty) {
          final file = File(path);
          if (await file.exists()) {
            await file.delete();
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _listenLoop() async {
    if (!isInCall || isMuted || isSpeaking || isThinking) return;

    final hasPermission = await _recorder.hasPermission();
    if (!hasPermission) {
      isListening = false;
      _setStatus('Sin permiso de micrófono');
      return;
    }

    await _stopRecorderSafely(deleteFile: true);
    if (!isInCall || isMuted || isSpeaking || isThinking) return;

    final dir = await getTemporaryDirectory();
    final epoch = _turnEpoch;
    final audioPath =
        '${dir.path}/orbit_call_${DateTime.now().millisecondsSinceEpoch}.wav';

    try {
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
          autoGain: true,
          echoCancel: true,
          noiseSuppress: true,
        ),
        path: audioPath,
      );
    } catch (_) {
      isListening = false;
      _setStatus('Error de micrófono');
      await Future.delayed(const Duration(milliseconds: 900));
      if (isInCall && !isMuted && !isSpeaking && !isThinking) {
        await _listenLoop();
      }
      return;
    }

    isListening = true;
    _setStatus('Escuchando...');

    bool hasSpeech = false;
    int silenceMs = 0;
    int elapsedMs = 0;
    bool finishing = false;

    _vadTimer?.cancel();
    _vadTimer = Timer.periodic(const Duration(milliseconds: 120), (timer) async {
      if (finishing) return;
      if (!isInCall || isMuted || epoch != _turnEpoch) {
        finishing = true;
        timer.cancel();
        await _stopRecorderSafely(deleteFile: true);
        return;
      }

      elapsedMs += 120;
      double db = -160.0;
      try {
        final amp = await _recorder.getAmplitude();
        db = amp.current;
      } catch (_) {}

      if (db > -34.0) {
        hasSpeech = true;
        silenceMs = 0;
      } else if (hasSpeech) {
        silenceMs += 120;
      }

      if (hasSpeech && (silenceMs >= 750 || elapsedMs >= 15000)) {
        finishing = true;
        timer.cancel();
        isListening = false;
        notifyListeners();
        final recordedPath = await _recorder.stop();
        if (recordedPath != null &&
            recordedPath.isNotEmpty &&
            isInCall &&
            !isMuted &&
            epoch == _turnEpoch) {
          await _processAudioTurn(recordedPath, epoch);
        }
      } else if (!hasSpeech && elapsedMs >= 12000) {
        finishing = true;
        timer.cancel();
        isListening = false;
        await _stopRecorderSafely(deleteFile: true);
        if (isInCall && !isMuted && !isSpeaking && !isThinking && epoch == _turnEpoch) {
          await _listenLoop();
        }
      }
    });
  }

  Future<void> _processAudioTurn(String audioPath, int epoch) async {
    if (!isInCall || epoch != _turnEpoch) return;
    isThinking = true;
    _streamDone = false;
    _speechQueue.clear();
    reply = '';
    _setStatus('Pensando...');

    final sentenceBuffer = StringBuffer();
    String detectedTranscript = '';
    String fullReply = '';

    try {
      await for (final event in ApiService.sendCallAudioStream(
        audioPath: audioPath,
        messages: List<CallMessage>.from(_history),
      )) {
        if (!isInCall || epoch != _turnEpoch) break;

        if (event.type == 'transcript' && event.text.trim().isNotEmpty) {
          detectedTranscript = event.text.trim();
          transcript = detectedTranscript;
          _history.add({'role': 'user', 'content': detectedTranscript});
          _storedMessages.add({'role': 'user', 'text': detectedTranscript});
          _setStatus('Respondiendo...');
        } else if (event.type == 'delta' && event.text.isNotEmpty) {
          isThinking = false;
          fullReply += event.text;
          reply = fullReply;
          notifyListeners();

          sentenceBuffer.write(event.text);
          _flushCompletedSentences(sentenceBuffer, epoch);
        } else if (event.type == 'done') {
          if (event.reply.trim().isNotEmpty) {
            fullReply = event.reply.trim();
            reply = fullReply;
          }
        }
      }
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      if (fullReply.isEmpty) {
        fullReply = msg.isNotEmpty ? msg : 'No pude responder en este momento.';
        reply = fullReply;
        sentenceBuffer.write(fullReply);
      }
    } finally {
      try {
        final file = File(audioPath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }

    if (!isInCall || epoch != _turnEpoch) return;

    isThinking = false;
    final remaining = sentenceBuffer.toString().trim();
    if (remaining.isNotEmpty) {
      _enqueueSpeech(remaining, epoch);
    }
    _streamDone = true;

    if (fullReply.trim().isNotEmpty) {
      _history.add({'role': 'assistant', 'content': fullReply.trim()});
      _storedMessages.add({'role': 'assistant', 'text': fullReply.trim()});
      await _saveConversation();
    }

    if (!_isDrainingSpeech && _speechQueue.isEmpty) {
      isSpeaking = false;
      notifyListeners();
      if (!isMuted && epoch == _turnEpoch) {
        await _listenLoop();
      }
    }
  }

  void _flushCompletedSentences(StringBuffer buffer, int epoch) {
    final text = buffer.toString();
    final match = RegExp(r'^([\s\S]{10,}?[.!?\n]+)\s*').firstMatch(text);
    if (match != null) {
      final sentence = match.group(1)!.trim();
      final rest = text.substring(match.end);
      buffer.clear();
      buffer.write(rest);
      if (sentence.isNotEmpty) {
        _enqueueSpeech(sentence, epoch);
      }
    }
  }

  void _enqueueSpeech(String sentence, int epoch) {
    if (!isInCall || epoch != _turnEpoch) return;
    final clean = sentence.replaceAll(RegExp(r'\[ACT:[^\]]+\]'), '').trim();
    if (clean.isEmpty) return;
    _speechQueue.add(clean);
    if (!_isDrainingSpeech) {
      _drainSpeechQueue(epoch);
    }
  }

  Future<void> _drainSpeechQueue(int epoch) async {
    if (_isDrainingSpeech) return;
    _isDrainingSpeech = true;
    isSpeaking = true;
    _setStatus('Hablando...');

    while (isInCall && epoch == _turnEpoch && _speechQueue.isNotEmpty) {
      final nextSentence = _speechQueue.removeAt(0);
      final completer = Completer<void>();

      VoiceService.speak(
        nextSentence,
        onEnd: () {
          if (!completer.isCompleted) completer.complete();
        },
        onError: (_) {
          if (!completer.isCompleted) completer.complete();
        },
      );

      await completer.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {},
      );
    }

    _isDrainingSpeech = false;
    if (!isInCall || epoch != _turnEpoch) return;

    if (_streamDone && _speechQueue.isEmpty) {
      isSpeaking = false;
      notifyListeners();
      Future.delayed(const Duration(milliseconds: 250), () {
        if (isInCall && !isMuted && !isThinking && !isSpeaking && epoch == _turnEpoch) {
          _listenLoop();
        }
      });
    }
  }

  Future<void> _saveConversation() async {
    if (_storedMessages.isEmpty) return;
    final first = _storedMessages.first['text'] ?? 'Llamada con Orbit';
    final title = first.length > 36 ? '${first.substring(0, 36)}...' : first;
    await ChatStore.save(
      ChatConversation(
        id: _conversationId,
        title: title,
        updated: DateTime.now().millisecondsSinceEpoch,
        messages: List<CallMessage>.from(_storedMessages),
      ),
    );
  }

  Future<void> toggleMute() async {
    if (!isInCall) return;
    isMuted = !isMuted;
    if (isMuted) {
      _turnEpoch++;
      await _stopRecorderSafely(deleteFile: true);
      isListening = false;
      _setStatus('Silenciado');
    } else {
      _setStatus('Escuchando...');
      if (!isSpeaking && !isThinking) {
        await _listenLoop();
      }
    }
    notifyListeners();
  }

  Future<void> interrupt() async {
    if (!isInCall) return;
    _turnEpoch++;
    _speechQueue.clear();
    _isDrainingSpeech = false;
    _streamDone = true;
    await VoiceService.stop();
    isSpeaking = false;
    isThinking = false;
    if (!isMuted) {
      await _listenLoop();
    } else {
      _setStatus('Silenciado');
    }
  }

  Future<void> endCall({bool playEndSound = true}) async {
    if (!isInCall) return;
    isInCall = false;
    _turnEpoch++;
    isListening = false;
    isSpeaking = false;
    isThinking = false;
    _speechQueue.clear();
    _isDrainingSpeech = false;
    _timer?.cancel();
    _timer = null;

    await _stopRecorderSafely(deleteFile: true);
    await VoiceService.stop();

    if (playEndSound) {
      await _playSfx('call_end.wav');
    }

    try {
      await _channel.invokeMethod('endCall');
    } catch (_) {}

    notifyListeners();
  }
}
