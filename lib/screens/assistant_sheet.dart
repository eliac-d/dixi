import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/api_service.dart';
import '../services/voice_service.dart';
import '../widgets/markdown_view.dart';
import '../widgets/orb_controller.dart';
import '../widgets/orb_widget.dart';

class AssistantSheet extends StatefulWidget {
  const AssistantSheet({super.key});

  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet>
    with SingleTickerProviderStateMixin {
  static const MethodChannel _channel = MethodChannel('orbit/assistant');

  final TextEditingController _controller = TextEditingController();
  final OrbController _orb = OrbController();
  late final AnimationController _spinController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  String? _reply;
  bool _busy = false;
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'onSpeechResult') {
        final args = call.arguments as Map;
        final text = (args['text'] ?? '').toString();
        final done = args['done'] == true;
        _controller.text = text;
        _controller.selection = TextSelection.collapsed(offset: text.length);
        if (done) {
          setState(() => _listening = false);
          if (text.trim().isNotEmpty) {
            _send();
          } else {
            _orb.play('neutral', ms: 100);
          }
        }
      } else if (call.method == 'onSpeechStop') {
        if (_listening) {
          setState(() => _listening = false);
          _orb.play('neutral', ms: 100);
        }
      }
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _spinController.dispose();
    VoiceService.stop();
    _controller.dispose();
    _orb.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    await VoiceService.stop();
    try {
      await _channel.invokeMethod('close');
    } catch (_) {}
  }

  Future<void> _openApp() async {
    await VoiceService.stop();
    try {
      await _channel.invokeMethod('openApp');
    } catch (_) {}
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _busy) return;
    await VoiceService.stop();
    _controller.clear();
    _spinController.repeat();
    setState(() {
      _busy = true;
      _reply = null;
    });
    _orb.bump('nod');
    _orb.play('think', ms: 30000);
    try {
      final res = await ApiService.sendChat([
        {'role': 'user', 'content': text},
      ]);
      if (!mounted) return;
      setState(() => _reply = res);
      _orb.reactToText(res);
      VoiceService.speak(
        res,
        onStart: (ms) {
          if (!mounted) return;
          _orb.setSpeaking(true);
          _orb.reactToText(res, speechMs: ms);
        },
        onEnd: () {
          if (!mounted) return;
          _orb.setSpeaking(false);
        },
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() => _reply = msg);
      _orb.play('sad', ms: 2000);
    } finally {
      _spinController.stop();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      try {
        await _channel.invokeMethod('stopListening');
      } catch (_) {}
      if (mounted) setState(() => _listening = false);
      _orb.play('neutral', ms: 100);
      return;
    }
    await VoiceService.stop();
    _orb.setSpeaking(false);
    try {
      final ok = await _channel.invokeMethod('startListening');
      if (ok == true && mounted) {
        setState(() => _listening = true);
        _orb.play('curious', ms: 30000);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Activa el permiso de micrófono en Orbit primero'),
            backgroundColor: Color(0xFF27272A),
          ),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              child: const SizedBox.expand(),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(
                    color: const Color(0xF0121218),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: Colors.white.withOpacity(0.12),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.55),
                        blurRadius: 28,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          RepaintBoundary(
                            child: OrbWidget(size: 36, controller: _orb),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Orbit',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: _openApp,
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              color: Color(0xFF8A8A96),
                              size: 20,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          IconButton(
                            onPressed: _close,
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Color(0xFF8A8A96),
                              size: 20,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      if (_busy) ...[
                        const SizedBox(height: 10),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            RotationTransition(
                              turns: _spinController,
                              child: const Icon(
                                Icons.auto_awesome,
                                color: Color(0xFF8A8A96),
                                size: 16,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Pensando...',
                              style: TextStyle(
                                color: Color(0xFF8A8A96),
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (!_busy && _reply != null) ...[
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 220),
                          child: SingleChildScrollView(
                            child: AiMarkdown(_reply!),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A1A22),
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              icon: Icon(
                                _listening ? Icons.stop_circle : Icons.mic,
                                color: _listening
                                    ? Colors.white
                                    : const Color(0xFF8A8A96),
                                size: 22,
                              ),
                              onPressed: _toggleMic,
                            ),
                            Expanded(
                              child: TextField(
                                controller: _controller,
                                style: const TextStyle(color: Colors.white),
                                decoration: const InputDecoration(
                                  hintText: 'Pregunta a Orbit...',
                                  hintStyle: TextStyle(color: Color(0xFF8A8A96)),
                                  border: InputBorder.none,
                                  isDense: true,
                                ),
                                onSubmitted: (_) => _send(),
                              ),
                            ),
                            Container(
                              width: 36,
                              height: 36,
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                icon: const Icon(
                                  Icons.arrow_upward,
                                  color: Colors.black,
                                  size: 18,
                                ),
                                onPressed: _send,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
