import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/api_service.dart';
import '../services/chat_store.dart';
import '../services/intent_router.dart';
import '../services/voice_service.dart';
import '../widgets/markdown_view.dart';
import '../widgets/orb_controller.dart';
import '../widgets/orb_widget.dart';

typedef SheetMessage = Map<String, String>;

class AssistantSheet extends StatefulWidget {
  const AssistantSheet({super.key});

  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet>
    with SingleTickerProviderStateMixin {
  static const MethodChannel _channel = MethodChannel('orbit/assistant');

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final OrbController _orb = OrbController();
  late final AnimationController _spinController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  final List<SheetMessage> _sessionMessages = [];
  String? _chatId;
  String? _reply;
  QuotaExceededException? _quotaError;
  String _screenContext = '';
  bool _useScreenContext = true;
  bool _busy = false;
  String _statusText = 'Ejecutando...';
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    VoiceService.loadSavedVoice();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'onScreenContext') {
        final ctx = (call.arguments ?? '').toString().trim();
        setState(() {
          _screenContext = ctx;
          _useScreenContext = ctx.isNotEmpty;
        });
      } else if (call.method == 'onBack') {
        _handleBack();
      } else if (call.method == 'onHide') {
        await VoiceService.stopListening();
        await VoiceService.stop();
        _focusNode.unfocus();
        if (mounted) {
          setState(() {
            _listening = false;
            _screenContext = '';
            _quotaError = null;
            _chatId = null;
            _sessionMessages.clear();
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _spinController.dispose();
    VoiceService.stopListening();
    VoiceService.stop();
    _focusNode.dispose();
    _controller.dispose();
    _orb.dispose();
    super.dispose();
  }

  Future<void> _persist() async {
    if (_sessionMessages.isEmpty) return;
    _chatId ??= DateTime.now().millisecondsSinceEpoch.toString();
    final first = _sessionMessages.firstWhere(
      (m) => m['role'] == 'user',
      orElse: () => _sessionMessages.first,
    )['text'] ?? 'Chat';
    final title = first.length > 40 ? '${first.substring(0, 40)}…' : first;
    await ChatStore.save(
      ChatConversation(
        id: _chatId!,
        title: title,
        updated: DateTime.now().millisecondsSinceEpoch,
        messages: List<SheetMessage>.from(_sessionMessages),
      ),
    );
  }

  void _handleBack() {
    final keyboardOpen =
        MediaQuery.viewInsetsOf(context).bottom > 0 || _focusNode.hasFocus;
    if (keyboardOpen) {
      _focusNode.unfocus();
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    _close();
  }

  Future<void> _close() async {
    _focusNode.unfocus();
    await VoiceService.stopListening();
    await VoiceService.stop();
    try {
      await _channel.invokeMethod('close');
    } catch (_) {}
  }

  Future<void> _openApp() async {
    _focusNode.unfocus();
    await VoiceService.stopListening();
    await VoiceService.stop();
    try {
      await _channel.invokeMethod('openApp');
    } catch (_) {}
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _busy) return;
    await VoiceService.loadSavedVoice();
    if (_listening) {
      await VoiceService.stopListening();
      if (mounted) setState(() => _listening = false);
    }
    await VoiceService.stop();
    _focusNode.unfocus();
    _controller.clear();
    _spinController.repeat();
    setState(() {
      _busy = true;
      _statusText = 'Ejecutando...';
      _reply = null;
      _quotaError = null;
      _sessionMessages.add({'role': 'user', 'text': text});
    });
    _persist();
    _orb.bump('nod');
    _orb.play('think', ms: 30000);

    final hasScreen = _useScreenContext && _screenContext.isNotEmpty;
    final payload = hasScreen
        ? 'Contenido visible en pantalla:\n$_screenContext\n\nPregunta del usuario:\n$text'
        : text;

    try {
      final apiHistory = _sessionMessages
          .take(_sessionMessages.length - 1)
          .map((m) => {
                'role': m['role'] == 'ai' ? 'assistant' : 'user',
                'content': m['text'] ?? '',
              })
          .toList();
      apiHistory.add({'role': 'user', 'content': payload});

      final res = await IntentRouter.process(
        userText: text,
        history: apiHistory,
        onStatus: (status) {
          if (mounted) setState(() => _statusText = status);
        },
      );
      if (!mounted) return;
      setState(() {
        _reply = res;
        _sessionMessages.add({'role': 'ai', 'text': res});
      });
      _persist();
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
    } on QuotaExceededException catch (q) {
      if (!mounted) return;
      setState(() => _quotaError = q);
      _orb.play('sad', ms: 1500);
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
      await VoiceService.stopListening();
      if (mounted) setState(() => _listening = false);
      _orb.play('neutral', ms: 100);
      return;
    }
    _focusNode.unfocus();
    await VoiceService.stop();
    _orb.setSpeaking(false);
    if (mounted) {
      setState(() => _listening = true);
      _orb.play('curious', ms: 30000);
    }

    final ok = await VoiceService.startListening(
      onResult: (text, done) {
        if (!mounted) return;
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
      },
      onStop: () {
        if (!mounted) return;
        if (_listening) {
          setState(() => _listening = false);
          _orb.play('neutral', ms: 100);
        }
      },
      onError: (err) {
        if (!mounted) return;
        setState(() => _listening = false);
        _orb.play('neutral', ms: 100);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err),
            backgroundColor: const Color(0xFF27272A),
          ),
        );
      },
    );

    if (!ok && mounted) {
      setState(() => _listening = false);
      _orb.play('neutral', ms: 100);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: true,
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
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: RepaintBoundary(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      decoration: BoxDecoration(
                        color: const Color(0xF5121218),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.12),
                          width: 1,
                        ),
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
                              if (_screenContext.isNotEmpty)
                                GestureDetector(
                                  onTap: () => setState(
                                    () => _useScreenContext = !_useScreenContext,
                                  ),
                                  child: Container(
                                    margin: const EdgeInsets.only(right: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _useScreenContext
                                          ? Colors.white.withOpacity(0.14)
                                          : Colors.white.withOpacity(0.05),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _useScreenContext
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          color: _useScreenContext
                                              ? Colors.white
                                              : const Color(0xFF8A8A96),
                                          size: 14,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Pantalla',
                                          style: TextStyle(
                                            color: _useScreenContext
                                                ? Colors.white
                                                : const Color(0xFF8A8A96),
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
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
                                Text(
                                  _statusText,
                                  style: const TextStyle(
                                    color: Color(0xFF8A8A96),
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (!_busy && _quotaError != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1A1A22),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: const Color(0xFF26262C)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _quotaError!.plan.toLowerCase() == 'free'
                                        ? 'Has alcanzado tu límite gratuito'
                                        : 'Límite de solicitudes alcanzado',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Se renueva ${_quotaError!.formatRemaining()}.',
                                    style: const TextStyle(
                                      color: Color(0xFFD4D4D8),
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (!_busy && _quotaError == null && _reply != null) ...[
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
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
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
                                    focusNode: _focusNode,
                                    style: const TextStyle(color: Colors.white),
                                    decoration: const InputDecoration(
                                      hintText: 'Pregunta a Orbit...',
                                      hintStyle: TextStyle(
                                        color: Color(0xFF8A8A96),
                                      ),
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
            ),
          ],
        ),
      ),
    );
  }
}
