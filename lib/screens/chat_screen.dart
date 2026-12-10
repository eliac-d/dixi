import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/orb_controller.dart';
import '../widgets/orb_widget.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final OrbController _orb = OrbController();
  final List<Map<String, String>> _messages = [];
  bool _isChatMode = false;
  Timer? _speakTimer;

  @override
  void dispose() {
    _speakTimer?.cancel();
    _controller.dispose();
    _scroll.dispose();
    _orb.dispose();
    super.dispose();
  }

  void _speakFx(String text) {
    final ms = text.length * 62;
    _speakTimer?.cancel();
    _orb.setSpeaking(true);
    _orb.reactToText(text, speechMs: ms);
    _speakTimer = Timer(Duration(milliseconds: ms), () => _orb.setSpeaking(false));
  }

  void _sendMessage() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    const reply = '¡Hola! Soy Orbit. Esta respuesta es de prueba.';
    setState(() {
      _isChatMode = true;
      _messages.add({'role': 'user', 'text': text});
      _messages.add({'role': 'ai', 'text': reply});
    });
    _controller.clear();
    _orb.activity();
    _speakFx(reply);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: _isChatMode ? _buildChatList() : const SizedBox.shrink(),
                  ),
                  if (!_isChatMode) _buildEmptyTexts(),
                  if (_isChatMode)
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 130,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF09090B), Color(0x0009090B)],
                            ),
                          ),
                        ),
                      ),
                    ),
                  _buildOrb(),
                ],
              ),
            ),
            _buildComposer(),
          ],
        ),
      ),
    );
  }

  Widget _buildOrb() {
    return AnimatedAlign(
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeInOutCubic,
      alignment: _isChatMode ? Alignment.topCenter : const Alignment(0, -0.35),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: _isChatMode ? 92 : 150),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOutCubic,
        builder: (context, s, _) => OrbWidget(size: s, controller: _orb),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.add, color: Colors.white, size: 28),
            onPressed: () {
              _speakTimer?.cancel();
              _orb.setSpeaking(false);
              _orb.activity();
              setState(() {
                _isChatMode = false;
                _messages.clear();
              });
            },
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF141417),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF26262C)),
            ),
            child: const Row(
              children: [
                Text('Orbit Flash', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
                SizedBox(width: 4),
                Icon(Icons.keyboard_arrow_down, color: Colors.white54, size: 18),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.menu, color: Colors.white, size: 28),
            onPressed: () {},
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyTexts() {
    return const Align(
      alignment: Alignment(0, 0.18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '¿En qué te ayudo?',
            style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 8),
          Text(
            'Toca al personaje para hablar o escribe abajo',
            style: TextStyle(color: Color(0xFF8A8A96), fontSize: 15),
          ),
          SizedBox(height: 4),
          Text(
            'toca para hablar',
            style: TextStyle(color: Color(0xFF8A8A96), fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildChatList() {
    return ListView.builder(
      controller: _scroll,
      itemCount: _messages.length,
      padding: const EdgeInsets.fromLTRB(20, 110, 20, 10),
      itemBuilder: (context, index) {
        final msg = _messages[index];
        final isUser = msg['role'] == 'user';
        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isUser ? const Color(0xFF1C1C21) : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              border: isUser ? Border.all(color: const Color(0xFF26262C)) : null,
            ),
            child: Text(
              msg['text']!,
              style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.4),
            ),
          ),
        );
      },
    );
  }

  Widget _buildComposer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF141417),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: const Color(0xFF26262C)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.2),
              blurRadius: 10,
              offset: const Offset(0, 4),
            )
          ],
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.mic, color: Color(0xFF8A8A96)),
              onPressed: () {},
            ),
            Expanded(
              child: TextField(
                controller: _controller,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  hintText: 'Escribe un mensaje',
                  hintStyle: TextStyle(color: Color(0xFF8A8A96)),
                  border: InputBorder.none,
                  isDense: true,
                ),
                onChanged: (_) => _orb.activity(),
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            TextButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.volume_up, color: Color(0xFF8A8A96), size: 18),
              label: const Text('Voz 3', style: TextStyle(color: Color(0xFF8A8A96), fontSize: 13)),
            ),
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(Icons.arrow_upward, color: Colors.black, size: 20),
                onPressed: _sendMessage,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
