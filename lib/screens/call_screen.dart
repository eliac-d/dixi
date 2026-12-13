import 'dart:async';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/chat_store.dart';
import '../services/intent_router.dart';
import '../services/voice_service.dart';
import '../widgets/orb_controller.dart';
import '../widgets/orb_widget.dart';

typedef CallMsg = Map<String, String>;

class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final OrbController _orb = OrbController();
  final List<CallMsg> _messages = [];
  String? _chatId;
  Timer? _clockTimer;
  int _seconds = 0;
  bool _callActive = true;
  bool _muted = false;
  bool _processing = false;
  bool _speaking = false;
  String _phase = 'Conectando...';
  String _caption = '';

  @override
  void initState() {
    super.initState();
    _startClock();
    _initCall();
  }

  void _startClock() {
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _callActive) {
        setState(() => _seconds++);
      }
    });
  }

  Future<void> _initCall() async {
    await VoiceService.loadSavedVoice();
    await VoiceService.stop();
    await VoiceService.stopListening();
    if (!mounted || !_callActive) return;
    _listenNext();
  }

  @override
  void dispose() {
    _callActive = false;
    _clockTimer?.cancel();
    VoiceService.stop();
    VoiceService.stopListening();
    _orb.dispose();
    super.dispose();
  }

  String _formatClock(int total) {
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _persist() async {
    if (_messages.isEmpty) return;
    _chatId ??= DateTime.now().millisecondsSinceEpoch.toString();
    final first = _messages.firstWhere(
      (m) => m['role'] == 'user',
      orElse: () => _messages.first,
    )['text'] ?? 'Llamada con Orbit';
    final title = first.length > 40 ? '${first.substring(0, 40)}…' : first;
    await ChatStore.save(
      ChatConversation(
        id: _chatId!,
        title: title,
        updated: DateTime.now().millisecondsSinceEpoch,
        messages: List<CallMsg>.from(_messages),
      ),
    );
  }

  Future<void> _listenNext() async {
    if (!_callActive || _muted || _processing || _speaking) return;
    setState(() {
      _phase = 'Escuchando...';
    });
    _orb.setSpeaking(false);
    _orb.play('curious', ms: 30000);

    final ok = await VoiceService.startListening(
      onResult: (text, done) {
        if (!mounted || !_callActive) return;
        setState(() => _caption = text);
        if (done && text.trim().isNotEmpty) {
          _handleTurn(text.trim());
        }
      },
      onStop: () {
        if (!mounted || !_callActive) return;
        if (!_processing && !_speaking && !_muted) {
          Future.delayed(const Duration(milliseconds: 300), () {
            if (mounted && _callActive && !_muted && !_processing && !_speaking) {
              _listenNext();
            }
          });
        }
      },
      onError: (err) {
        if (!mounted || !_callActive) return;
        setState(() {
          _phase = 'En espera';
          _caption = err;
        });
      },
    );

    if (!ok && mounted && _callActive && !_muted) {
      setState(() => _phase = 'Micrófono no disponible');
      _orb.play('neutral', ms: 100);
    }
  }

  Future<void> _handleTurn(String userText) async {
    if (!_callActive || _processing) return;
    setState(() {
      _processing = true;
      _phase = 'Ejecutando...';
      _caption = userText;
      _messages.add({'role': 'user', 'text': userText});
    });
    _persist();
    _orb.bump('nod');
    _orb.play('think', ms: 30000);

    String reply;
    try {
      final history = _messages
          .map((m) => {
                'role': m['role'] == 'ai' ? 'assistant' : 'user',
                'content': m['text'] ?? '',
              })
          .toList();

      reply = await IntentRouter.process(
        userText: userText,
        history: history,
        onStatus: (status) {
          if (mounted && _callActive) {
            setState(() => _phase = status);
          }
        },
      );
    } on QuotaExceededException catch (q) {
      reply = q.plan.toLowerCase() == 'free'
          ? 'Has alcanzado tu límite gratuito. Se renueva ${q.formatRemaining()}.'
          : 'Has alcanzado tu límite de solicitudes. Se renueva ${q.formatRemaining()}.';
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      reply = msg.isNotEmpty ? msg : 'No pude conectarme en este momento.';
    }

    if (!mounted || !_callActive) return;
    setState(() {
      _processing = false;
      _speaking = true;
      _phase = 'Hablando...';
      _caption = reply;
      _messages.add({'role': 'ai', 'text': reply});
    });
    _persist();
    _orb.reactToText(reply);

    await VoiceService.speak(
      reply,
      onStart: (ms) {
        if (!mounted || !_callActive) return;
        _orb.setSpeaking(true);
        _orb.reactToText(reply, speechMs: ms);
      },
      onEnd: () {
        if (!mounted || !_callActive) return;
        setState(() => _speaking = false);
        _orb.setSpeaking(false);
        if (!_muted) {
          _listenNext();
        } else {
          setState(() => _phase = 'Silenciado');
          _orb.play('neutral', ms: 100);
        }
      },
      onError: (_) {
        if (!mounted || !_callActive) return;
        setState(() => _speaking = false);
        _orb.setSpeaking(false);
        if (!_muted) _listenNext();
      },
    );
  }

  Future<void> _toggleMute() async {
    final nextMuted = !_muted;
    setState(() => _muted = nextMuted);
    if (nextMuted) {
      await VoiceService.stopListening();
      if (!_processing && !_speaking) {
        setState(() => _phase = 'Silenciado');
        _orb.play('neutral', ms: 100);
      }
    } else if (!_processing && !_speaking) {
      _listenNext();
    }
  }

  Future<void> _interrupt() async {
    if (!_speaking) return;
    await VoiceService.stop();
    if (!mounted || !_callActive) return;
    setState(() => _speaking = false);
    _orb.setSpeaking(false);
    if (!_muted) {
      _listenNext();
    } else {
      setState(() => _phase = 'Silenciado');
    }
  }

  Future<void> _hangUp() async {
    _callActive = false;
    await VoiceService.stop();
    await VoiceService.stopListening();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Orbit · Llamada',
                    style: TextStyle(
                      color: Color(0xFF8A8A96),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141417),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF26262C)),
                    ),
                    child: Text(
                      _formatClock(_seconds),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: _interrupt,
              child: OrbWidget(size: 190, controller: _orb),
            ),
            const SizedBox(height: 24),
            Text(
              _phase,
              style: const TextStyle(
                color: Color(0xFF5EEAD4),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54, maxHeight: 110),
                child: SingleChildScrollView(
                  child: Text(
                    _caption.isEmpty
                        ? (_speaking ? '' : 'Habla cuando quieras...')
                        : _caption,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFD4D4D8),
                      fontSize: 14.5,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ),
            if (_speaking)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Toca el orbe para interrumpir',
                  style: TextStyle(color: Color(0xFF8A8A96), fontSize: 12),
                ),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 34),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  GestureDetector(
                    onTap: _toggleMute,
                    child: Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        color: _muted ? Colors.white : const Color(0xFF1C1C21),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFF26262C)),
                      ),
                      child: Icon(
                        _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        color: _muted ? const Color(0xFF09090B) : Colors.white,
                        size: 26,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: _hangUp,
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: const BoxDecoration(
                        color: Color(0xFFEF4444),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.call_end_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
