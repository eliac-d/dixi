import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'action_service.dart';
import 'api_service.dart';
import 'chat_store.dart';
import 'intent_router.dart';
import 'voice_service.dart';

typedef CallMsg = Map<String, String>;

class CallService extends ChangeNotifier {
  static final CallService instance = CallService._();
  CallService._() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const MethodChannel _channel = MethodChannel('orbit/call');
  final AudioPlayer _sfxPlayer = AudioPlayer();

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
  String _conversationId = '';
  final List<CallMsg> _history = [];
  final List<CallMsg> _storedMessages = [];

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
    _history.clear();
    _storedMessages.clear();
    _conversationId = DateTime.now().millisecondsSinceEpoch.toString();
    status = 'Conectando...';
    notifyListeners();

    try {
      await _channel.invokeMethod('startCall');
    } catch (_) {}

    await _playSfx('call_start.wav');
    await IntentRouter.ensureLoaded();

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

  Future<void> _listenLoop() async {
    if (!isInCall || isMuted || isSpeaking || isThinking) return;
    isListening = true;
    _setStatus('Escuchando...');

    final ok = await VoiceService.startListening(
      onResult: (text, isFinal) async {
        if (!isInCall) return;
        transcript = text;
        notifyListeners();
        if (isFinal && text.trim().isNotEmpty) {
          isListening = false;
          notifyListeners();
          await _processUtterance(text.trim());
        }
      },
      onError: (err) {
        if (!isInCall) return;
        isListening = false;
        _setStatus('Error de micrófono');
      },
      onStop: () {
        if (!isInCall) return;
        isListening = false;
        notifyListeners();
      },
    );

    if (!ok && isInCall && !isMuted) {
      await Future.delayed(const Duration(milliseconds: 900));
      if (isInCall && !isMuted && !isSpeaking && !isThinking) {
        await _listenLoop();
      }
    }
  }

  Future<void> _processUtterance(String text) async {
    if (!isInCall) return;
    isThinking = true;
    _setStatus('Pensando...');

    _history.add({'role': 'user', 'content': text});
    _storedMessages.add({'role': 'user', 'text': text});

    String answer = '';
    try {
      final localMatch = await IntentRouter.match(text);
      if (localMatch != null) {
        _setStatus(localMatch.statusLabel);
        final ok = await ActionService.execute(
          localMatch.command,
          localMatch.value,
        );
        answer = ok ? localMatch.successReply : localMatch.errorReply;
      } else {
        final raw = await ApiService.sendChat(_history);
        final parsed = ActionService.parseTag(raw);
        answer = parsed.cleanText;
        if (parsed.command.isNotEmpty) {
          await ActionService.execute(parsed.command, parsed.value);
        }
      }
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      answer = msg.isNotEmpty ? msg : 'No pude responder en este momento.';
    }

    if (!isInCall) return;

    if (answer.trim().isEmpty) {
      answer = 'Listo.';
    }

    reply = answer;
    _history.add({'role': 'assistant', 'content': answer});
    _storedMessages.add({'role': 'assistant', 'text': answer});
    await _saveConversation();

    isThinking = false;
    isSpeaking = true;
    _setStatus('Hablando...');

    await VoiceService.speak(
      answer,
      onEnd: () {
        if (!isInCall) return;
        isSpeaking = false;
        notifyListeners();
        Future.delayed(const Duration(milliseconds: 250), () {
          if (isInCall && !isMuted && !isThinking && !isSpeaking) {
            _listenLoop();
          }
        });
      },
      onError: (_) {
        if (!isInCall) return;
        isSpeaking = false;
        notifyListeners();
        if (!isMuted) {
          _listenLoop();
        }
      },
    );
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
        messages: List<CallMsg>.from(_storedMessages),
      ),
    );
  }

  Future<void> toggleMute() async {
    if (!isInCall) return;
    isMuted = !isMuted;
    if (isMuted) {
      await VoiceService.stopListening();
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
    isListening = false;
    isSpeaking = false;
    isThinking = false;
    _timer?.cancel();
    _timer = null;

    await VoiceService.stopListening();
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
