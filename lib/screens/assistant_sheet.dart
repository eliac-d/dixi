import 'dart:math' as math;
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

class _QuickPrompt {
  final IconData icon;
  final String label;
  final String prompt;
  final Color accent;

  const _QuickPrompt({
    required this.icon,
    required this.label,
    required this.prompt,
    required this.accent,
  });
}

class AssistantSheet extends StatefulWidget {
  const AssistantSheet({super.key});

  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet>
    with TickerProviderStateMixin {
  static const MethodChannel _channel = MethodChannel('orbit/assistant');

  static const _orbitViolet = Color(0xFF7C6BFF);
  static const _orbitCyan = Color(0xFF22D3EE);
  static const _orbitMagenta = Color(0xFFC084FC);
  static const _surfaceDark = Color(0xF20D0E1B);
  static const _surfaceDeep = Color(0xF5121426);

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final OrbController _orb = OrbController();

  late final AnimationController _spinController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  late final AnimationController _orbitRingController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  )..repeat();

  final List<SheetMessage> _sessionMessages = [];
  String? _chatId;
  String? _reply;
  QuotaExceededException? _quotaError;

  String _screenContext = '';
  bool _useScreenContext = true;
  bool _screenContextConsumed = false;
  bool _autoListenPending = true;

  bool _busy = false;
  String _statusText = 'Ejecutando...';
  bool _listening = false;

  bool get _isInitialState => _sessionMessages.isEmpty;
  bool get _canShowScreenButton =>
      !_screenContextConsumed && _screenContext.isNotEmpty;

  List<_QuickPrompt> get _suggestions {
    return <_QuickPrompt>[
      if (_canShowScreenButton)
        const _QuickPrompt(
          icon: Icons.auto_awesome_rounded,
          label: 'Resume esta pantalla',
          prompt: 'Resume brevemente lo que se ve en esta pantalla',
          accent: _orbitCyan,
        ),
      const _QuickPrompt(
        icon: Icons.explore_rounded,
        label: '¿Qué puedes hacer?',
        prompt: '¿Qué puedes hacer?',
        accent: _orbitViolet,
      ),
      const _QuickPrompt(
        icon: Icons.face_retouching_natural_rounded,
        label: '¿Cómo te llamas?',
        prompt: '¿Cómo te llamas?',
        accent: _orbitMagenta,
      ),
      const _QuickPrompt(
        icon: Icons.flashlight_on_rounded,
        label: 'Enciende la linterna',
        prompt: 'Enciende la linterna',
        accent: Color(0xFF38BDF8),
      ),
      const _QuickPrompt(
        icon: Icons.schedule_rounded,
        label: '¿Qué hora es?',
        prompt: '¿Qué hora es?',
        accent: Color(0xFF818CF8),
      ),
      const _QuickPrompt(
        icon: Icons.battery_charging_full_rounded,
        label: 'Nivel de batería',
        prompt: '¿Cuánta batería me queda?',
        accent: Color(0xFF34D399),
      ),
    ];
  }

  @override
  void initState() {
    super.initState();
    VoiceService.loadSavedVoice();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'onScreenContext') {
        if (_screenContextConsumed) return;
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
            _busy = false;
            _screenContext = '';
            _useScreenContext = true;
            _screenContextConsumed = false;
            _autoListenPending = true;
            _reply = null;
            _quotaError = null;
            _chatId = null;
            _sessionMessages.clear();
          });
        }
      }
    });
    _scheduleAutoListen();
  }

  void _scheduleAutoListen() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 280));
      if (!mounted) return;
      if (_autoListenPending &&
          _isInitialState &&
          !_busy &&
          !_listening &&
          !_focusNode.hasFocus) {
        _autoListenPending = false;
        await _startListeningInternal();
      }
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _spinController.dispose();
    _orbitRingController.dispose();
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
        )['text'] ??
        'Chat';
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

  Future<void> _send({String? customText}) async {
    final text = (customText ?? _controller.text).trim();
    if (text.isEmpty || _busy) return;
    _autoListenPending = false;
    await VoiceService.loadSavedVoice();
    if (_listening) {
      await VoiceService.stopListening();
      if (mounted) setState(() => _listening = false);
    }
    await VoiceService.stop();
    _focusNode.unfocus();
    _controller.clear();
    _spinController.repeat();

    final hasScreen =
        !_screenContextConsumed && _useScreenContext && _screenContext.isNotEmpty;
    final payload = hasScreen
        ? 'Contenido visible en pantalla:\n$_screenContext\n\nPregunta del usuario:\n$text'
        : text;

    setState(() {
      _busy = true;
      _statusText = hasScreen ? 'Analizando pantalla...' : 'Pensando...';
      _reply = null;
      _quotaError = null;
      _screenContextConsumed = true;
      _useScreenContext = false;
      _screenContext = '';
      _sessionMessages.add({'role': 'user', 'text': text});
    });

    _persist();
    _orb.bump('nod');
    _orb.play('think', ms: 30000);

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

  Future<void> _startListeningInternal() async {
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
            backgroundColor: const Color(0xFF1F2036),
          ),
        );
      },
    );

    if (!ok && mounted) {
      setState(() => _listening = false);
      _orb.play('neutral', ms: 100);
    }
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await VoiceService.stopListening();
      if (mounted) setState(() => _listening = false);
      _orb.play('neutral', ms: 100);
      return;
    }
    await _startListeningInternal();
  }

  Widget _buildScreenToggleChip() {
    return GestureDetector(
      onTap: () => setState(() => _useScreenContext = !_useScreenContext),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          gradient: _useScreenContext
              ? LinearGradient(
                  colors: [
                    _orbitViolet.withOpacity(0.32),
                    _orbitCyan.withOpacity(0.24),
                  ],
                )
              : null,
          color: _useScreenContext ? null : Colors.white.withOpacity(0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _useScreenContext
                ? _orbitCyan.withOpacity(0.55)
                : Colors.white.withOpacity(0.14),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _useScreenContext
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              color: _useScreenContext ? _orbitCyan : const Color(0xFF9498B2),
              size: 14,
            ),
            const SizedBox(width: 5),
            Text(
              'Pantalla',
              style: TextStyle(
                color: _useScreenContext
                    ? Colors.white
                    : const Color(0xFF9498B2),
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionIconButton({
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return Material(
      color: Colors.white.withOpacity(0.07),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(
            icon,
            color: const Color(0xFFB4B8D4),
            size: 17,
          ),
        ),
      ),
    );
  }

  Widget _buildHeroOrbSection() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (_canShowScreenButton)
              _buildScreenToggleChip()
            else
              const SizedBox(width: 1),
            const Spacer(),
            _buildActionIconButton(
              icon: Icons.open_in_new_rounded,
              onPressed: _openApp,
            ),
            const SizedBox(width: 8),
            _buildActionIconButton(
              icon: Icons.close_rounded,
              onPressed: _close,
            ),
          ],
        ),
        const SizedBox(height: 2),
        SizedBox(
          width: 118,
          height: 118,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      _orbitViolet.withOpacity(_listening ? 0.45 : 0.30),
                      _orbitCyan.withOpacity(_listening ? 0.25 : 0.12),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: _orbitRingController,
                builder: (context, _) {
                  return CustomPaint(
                    size: const Size(116, 116),
                    painter: _OrbitRingPainter(
                      progress: _orbitRingController.value,
                      primary: _orbitCyan,
                      secondary: _orbitViolet,
                      accent: _orbitMagenta,
                    ),
                  );
                },
              ),
              RepaintBoundary(
                child: OrbWidget(size: 74, controller: _orb),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            colors: [Colors.white, Color(0xFFC4B5FD), _orbitCyan],
          ).createShader(bounds),
          child: Text(
            _listening ? 'Te escucho...' : '¿En qué te ayudo?',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: _suggestions.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final item = _suggestions[i];
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _send(customText: item.prompt),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          item.accent.withOpacity(0.18),
                          const Color(0xFF1A1D35).withOpacity(0.88),
                        ],
                      ),
                      border: Border.all(
                        color: item.accent.withOpacity(0.42),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: item.accent.withOpacity(0.12),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(item.icon, size: 15, color: item.accent),
                        const SizedBox(width: 6),
                        Text(
                          item.label,
                          style: const TextStyle(
                            color: Color(0xFFF0F2FF),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildActiveHeader() {
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                _orbitViolet.withOpacity(0.32),
                Colors.transparent,
              ],
            ),
          ),
          alignment: Alignment.center,
          child: RepaintBoundary(
            child: OrbWidget(size: 38, controller: _orb),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              colors: [Colors.white, Color(0xFFC4B5FD), _orbitCyan],
            ).createShader(bounds),
            child: const Text(
              'Orbit',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ),
        _buildActionIconButton(
          icon: Icons.open_in_new_rounded,
          onPressed: _openApp,
        ),
        const SizedBox(width: 8),
        _buildActionIconButton(
          icon: Icons.close_rounded,
          onPressed: _close,
        ),
      ],
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.all(1.2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          colors: _listening
              ? [_orbitCyan, _orbitMagenta, _orbitViolet]
              : [
                  _orbitViolet.withOpacity(0.45),
                  Colors.white.withOpacity(0.10),
                  _orbitCyan.withOpacity(0.35),
                ],
        ),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF14162A),
          borderRadius: BorderRadius.circular(27),
        ),
        child: Row(
          children: [
            Material(
              color: _listening
                  ? _orbitCyan.withOpacity(0.22)
                  : Colors.transparent,
              shape: const CircleBorder(),
              child: IconButton(
                icon: Icon(
                  _listening ? Icons.stop_rounded : Icons.mic_rounded,
                  color: _listening ? _orbitCyan : const Color(0xFFA0A6C8),
                  size: 22,
                ),
                onPressed: _toggleMic,
              ),
            ),
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                style: const TextStyle(color: Colors.white, fontSize: 14.5),
                decoration: InputDecoration(
                  hintText: _listening ? 'Escuchando...' : 'Pregunta a Orbit...',
                  hintStyle: TextStyle(
                    color: _listening
                        ? _orbitCyan.withOpacity(0.85)
                        : const Color(0xFF8C92B5),
                  ),
                  border: InputBorder.none,
                  isDense: true,
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            GestureDetector(
              onTap: _send,
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [_orbitViolet, _orbitCyan],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: _orbitCyan.withOpacity(0.32),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.arrow_upward_rounded,
                  color: Colors.white,
                  size: 19,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lastUserText = _sessionMessages
            .lastWhere(
              (m) => m['role'] == 'user',
              orElse: () => const {'text': ''},
            )['text'] ??
        '';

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
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        const Color(0xFF0A0B1A).withOpacity(0.42),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                  child: RepaintBoundary(
                    child: Container(
                      padding: const EdgeInsets.all(1.4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            _orbitViolet.withOpacity(0.75),
                            _orbitCyan.withOpacity(0.55),
                            _orbitMagenta.withOpacity(0.45),
                            _orbitViolet.withOpacity(0.28),
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: _orbitViolet.withOpacity(0.28),
                            blurRadius: 28,
                            offset: const Offset(0, 8),
                          ),
                          BoxShadow(
                            color: _orbitCyan.withOpacity(0.16),
                            blurRadius: 22,
                            offset: const Offset(0, -2),
                          ),
                        ],
                      ),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(29),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              _surfaceDeep,
                              _surfaceDark,
                              Color(0xF50A0C18),
                            ],
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 280),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              child: _isInitialState
                                  ? KeyedSubtree(
                                      key: const ValueKey('hero_state'),
                                      child: _buildHeroOrbSection(),
                                    )
                                  : KeyedSubtree(
                                      key: const ValueKey('active_state'),
                                      child: _buildActiveHeader(),
                                    ),
                            ),
                            if (!_isInitialState && lastUserText.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Container(
                                  constraints:
                                      const BoxConstraints(maxWidth: 280),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        _orbitViolet.withOpacity(0.32),
                                        _orbitCyan.withOpacity(0.20),
                                      ],
                                    ),
                                    borderRadius: const BorderRadius.only(
                                      topLeft: Radius.circular(16),
                                      topRight: Radius.circular(16),
                                      bottomLeft: Radius.circular(16),
                                      bottomRight: Radius.circular(5),
                                    ),
                                    border: Border.all(
                                      color: _orbitViolet.withOpacity(0.35),
                                    ),
                                  ),
                                  child: Text(
                                    lastUserText,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            if (_busy) ...[
                              const SizedBox(height: 12),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  RotationTransition(
                                    turns: _spinController,
                                    child: const Icon(
                                      Icons.auto_awesome,
                                      color: _orbitCyan,
                                      size: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _statusText,
                                    style: const TextStyle(
                                      color: Color(0xFFB7BCE0),
                                      fontSize: 13.5,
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
                                  color: const Color(0xFF1A1C33),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: _orbitMagenta.withOpacity(0.35),
                                  ),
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
                                        color: Color(0xFFD4D7EC),
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (!_busy &&
                                _quotaError == null &&
                                _reply != null) ...[
                              const SizedBox(height: 10),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxHeight: 240),
                                child: SingleChildScrollView(
                                  child: AiMarkdown(_reply!),
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            _buildInputBar(),
                          ],
                        ),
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

class _OrbitRingPainter extends CustomPainter {
  final double progress;
  final Color primary;
  final Color secondary;
  final Color accent;

  const _OrbitRingPainter({
    required this.progress,
    required this.primary,
    required this.secondary,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final angle = progress * 2 * math.pi;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.35);
    final rect1 = Rect.fromCenter(center: Offset.zero, width: 106, height: 44);
    final paint1 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: 2 * math.pi,
        colors: [
          primary.withOpacity(0.75),
          secondary.withOpacity(0.25),
          accent.withOpacity(0.65),
          primary.withOpacity(0.75),
        ],
        transform: GradientRotation(angle),
      ).createShader(rect1);
    canvas.drawOval(rect1, paint1);

    final px1 = (rect1.width / 2) * math.cos(angle);
    final py1 = (rect1.height / 2) * math.sin(angle);
    canvas.drawCircle(
      Offset(px1, py1),
      2.6,
      Paint()..color = primary,
    );
    canvas.restore();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(0.62);
    final rect2 = Rect.fromCenter(center: Offset.zero, width: 98, height: 34);
    final paint2 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = secondary.withOpacity(0.32);
    canvas.drawOval(rect2, paint2);

    final px2 = (rect2.width / 2) * math.cos(-angle + 1.4);
    final py2 = (rect2.height / 2) * math.sin(-angle + 1.4);
    canvas.drawCircle(
      Offset(px2, py2),
      2.0,
      Paint()..color = accent.withOpacity(0.9),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrbitRingPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
