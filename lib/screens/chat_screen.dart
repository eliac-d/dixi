import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import '../services/api_service.dart';
import '../services/chat_store.dart';
import '../services/intent_router.dart';
import '../services/permission_service.dart';
import '../services/voice_service.dart';
import '../widgets/orb_controller.dart';
import '../widgets/markdown_view.dart';
import '../widgets/orb_widget.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const String _errorText = 'Error de conexión';

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final OrbController _orb = OrbController();
  final GlobalKey _composerKey = GlobalKey();
  final List _messages = [];
  List<ChatConversation> _history = [];
  String? _chatId;
  bool _isChatMode = false;
  bool _busy = false;
  String _statusText = 'Pensando...';
  bool _listening = false;
  bool _autoRead = false;
  bool _overlayOn = false;
  Timer? _typingTimer;
  int? _animatingIndex;
  String _animatedText = '';

  @override
  void initState() {
    super.initState();
    _syncSavedVoice();
  }

  Future<void> _syncSavedVoice() async {
    await VoiceService.loadSavedVoice();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    VoiceService.stop();
    VoiceService.stopListening();
    _controller.dispose();
    _scroll.dispose();
    _orb.dispose();
    super.dispose();
  }

  Future<void> _toOverlay(Map data) async {
    try {
      if (await FlutterOverlayWindow.isActive()) {
        await FlutterOverlayWindow.shareData(data);
      }
    } catch (_) {}
  }

  Future<void> _toggleOverlay() async {
    try {
      if (await FlutterOverlayWindow.isActive()) {
        await FlutterOverlayWindow.closeOverlay();
        if (mounted) setState(() => _overlayOn = false);
        return;
      }
      if (!await PermissionService.ensureOverlay()) return;
      await FlutterOverlayWindow.showOverlay(
        height: 240,
        width: 240,
        alignment: OverlayAlignment.centerRight,
        enableDrag: true,
        flag: OverlayFlag.defaultFlag,
        overlayTitle: 'Orbit',
        overlayContent: 'Orbit activo',
        visibility: NotificationVisibility.visibilityPublic,
        positionGravity: PositionGravity.auto,
      );
      if (mounted) setState(() => _overlayOn = true);
    } catch (_) {}
  }

  Future<void> _refreshDrawer() async {
    final list = await ChatStore.loadAll();
    bool active = false;
    try {
      active = await FlutterOverlayWindow.isActive();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _history = list;
      _overlayOn = active;
    });
  }

  Future<void> _persist() async {
    if (_messages.isEmpty) return;
    _chatId ??= DateTime.now().millisecondsSinceEpoch.toString();
    final first = _messages.firstWhere(
      (m) => m['role'] == 'user',
      orElse: () => _messages.first,
    )['text'].toString();
    final title = first.length > 40 ? '${first.substring(0, 40)}…' : first;
    await ChatStore.save(
      ChatConversation(
        id: _chatId!,
        title: title,
        updated: DateTime.now().millisecondsSinceEpoch,
        messages: _messages
            .map((m) => {
                  'role': (m['role'] ?? '').toString(),
                  'text': (m['text'] ?? '').toString(),
                })
            .toList(),
      ),
    );
  }

  void _stopTyping() {
    _typingTimer?.cancel();
    _typingTimer = null;
    _animatingIndex = null;
    _animatedText = '';
  }

  void _startTyping(int index, String fullText) {
    _stopTyping();
    _animatingIndex = index;
    _animatedText = '';
    int pos = 0;
    _typingTimer = Timer.periodic(const Duration(milliseconds: 30), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      pos += 4;
      if (pos >= fullText.length) {
        timer.cancel();
        setState(() {
          _animatingIndex = null;
          _animatedText = '';
        });
        _scrollDown();
        return;
      }
      setState(() {
        _animatedText = fullText.substring(0, pos);
      });
      if (pos % 20 == 0) {
        _scrollDown();
      }
    });
  }

  void _lookAtComposer() {
    final ro = _composerKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.attached && ro.hasSize) {
      _orb.pointerAt(ro.localToGlobal(ro.size.center(Offset.zero)));
    }
  }

  void _resetVoice() {
    _stopTyping();
    VoiceService.stop();
    VoiceService.stopListening();
    _orb.setSpeaking(false);
    _orb.activity();
    _toOverlay({'t': 'stop'});
  }

  void _newChat() {
    _resetVoice();
    setState(() {
      _chatId = null;
      _isChatMode = false;
      _listening = false;
      _messages.clear();
    });
  }

  void _openChat(ChatConversation c) {
    _resetVoice();
    setState(() {
      _chatId = c.id;
      _isChatMode = true;
      _listening = false;
      _messages
        ..clear()
        ..addAll(
          c.messages.map((m) => {
                'role': (m['role'] ?? '').toString(),
                'text': (m['text'] ?? '').toString(),
              }),
        );
    });
    Navigator.pop(context);
    _scrollDown();
  }

  Future<void> _deleteChat(ChatConversation c) async {
    await ChatStore.delete(c.id);
    if (_chatId == c.id) _newChat();
    await _refreshDrawer();
  }

  void _scrollDown() {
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

  void _speak(String reply) {
    _orb.reactToText(reply);
    VoiceService.speak(
      reply,
      onStart: (ms) {
        if (!mounted) return;
        _orb.setSpeaking(true);
        _orb.reactToText(reply, speechMs: ms);
        _toOverlay({'t': 'speak', 'text': reply, 'ms': ms});
      },
      onEnd: () {
        if (!mounted) return;
        _orb.setSpeaking(false);
        _toOverlay({'t': 'stop'});
      },
      onError: (err) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err),
            backgroundColor: const Color(0xFF27272A),
          ),
        );
      },
    );
  }

  void _toggleAutoRead() {
    setState(() => _autoRead = !_autoRead);
    if (!_autoRead) {
      VoiceService.stop();
      _orb.setSpeaking(false);
      _toOverlay({'t': 'stop'});
    }
  }

  Future<void> _copyMessage(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Texto copiado'),
        duration: Duration(seconds: 1),
        backgroundColor: Color(0xFF1C1C21),
      ),
    );
  }

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _busy) return;
    await VoiceService.stop();
    _orb.setSpeaking(false);
    _controller.clear();
    _chatId ??= DateTime.now().millisecondsSinceEpoch.toString();
    final sentId = _chatId;
    setState(() {
      _isChatMode = true;
      _busy = true;
      _statusText = 'Ejecutando...';
      _messages.add({'role': 'user', 'text': text});
    });
    _persist();
    _scrollDown();
    _orb.bump('nod');
    _orb.play('think', ms: 30000);
    _toOverlay({'t': 'play', 'e': 'think'});
    try {
      final history = _messages
          .where((m) => m['text'] != _errorText)
          .map((m) => {
                'role': m['role'] == 'ai' ? 'assistant' : 'user',
                'content': m['text'].toString(),
              })
          .toList();
      final reply = await IntentRouter.process(
        userText: text,
        history: history,
        onStatus: (status) {
          if (mounted && _chatId == sentId) {
            setState(() => _statusText = status);
          }
        },
      );
      if (!mounted || _chatId != sentId) return;
      setState(() {
        _messages.add({'role': 'ai', 'text': reply});
      });
      _startTyping(_messages.length - 1, reply);
      _persist();
      _scrollDown();
      if (_autoRead) {
        _speak(reply);
      } else {
        _orb.play('neutral', ms: 100);
      }
    } catch (_) {
      if (!mounted || _chatId != sentId) return;
      setState(() => _messages.add({'role': 'ai', 'text': _errorText}));
      _scrollDown();
      _orb.play('sad', ms: 2000);
      _toOverlay({'t': 'play', 'e': 'sad'});
    } finally {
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
    await VoiceService.stop();
    _orb.setSpeaking(false);
    final ok = await VoiceService.startListening(
      onResult: (text, done) {
        if (!mounted) return;
        _controller.text = text;
        _controller.selection = TextSelection.collapsed(offset: text.length);
        if (done) {
          setState(() => _listening = false);
          _sendMessage();
        }
      },
      onStop: () {
        if (mounted && _listening) {
          setState(() => _listening = false);
          _orb.play('neutral', ms: 100);
        }
      },
    );
    if (ok && mounted) {
      setState(() => _listening = true);
      _orb.play('curious', ms: 30000);
    }
  }

  void _pickVoice() {
    String? previewingId;
    bool loadingPreview = false;
    final voicesFuture = ApiService.getAllVoices();

    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Container(
            width: 300,
            constraints: const BoxConstraints(maxHeight: 340),
            decoration: BoxDecoration(
              color: const Color(0xFF141417),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF26262C)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.45),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
                  child: Row(
                    children: [
                      const Text(
                        'Voces de Orbit',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Color(0xFF8A8A96),
                          size: 20,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        onPressed: () {
                          VoiceService.stop();
                          Navigator.pop(ctx);
                        },
                      ),
                    ],
                  ),
                ),
                const Divider(color: Color(0xFF26262C), height: 1),
                Flexible(
                  child: FutureBuilder<List<TtsVoice>>(
                    future: voicesFuture,
                    initialData: ttsVoices,
                    builder: (context, snapshot) {
                      final voices = snapshot.data ?? ttsVoices;
                      return ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        itemCount: voices.length,
                        itemBuilder: (context, i) {
                          final v = voices[i];
                          final selected = v.id == VoiceService.voice.id;
                          final isPreview = previewingId == v.id;
                          return Container(
                            margin: const EdgeInsets.symmetric(vertical: 2),
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFF1C1C21)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 2,
                              ),
                              title: Text(
                                v.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: selected ? Colors.white : const Color(0xFFD4D4D8),
                                  fontSize: 13.5,
                                  fontWeight:
                                      selected ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                              subtitle: v.isLocal
                                  ? const Text(
                                      'Local del dispositivo',
                                      style: TextStyle(
                                        color: Color(0xFF5EEAD4),
                                        fontSize: 11,
                                      ),
                                    )
                                  : null,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
                                    icon: isPreview && loadingPreview
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : Icon(
                                            isPreview
                                                ? Icons.stop_rounded
                                                : Icons.play_arrow_rounded,
                                            color: Colors.white70,
                                            size: 20,
                                          ),
                                    onPressed: () async {
                                      if (previewingId == v.id) {
                                        await VoiceService.stop();
                                        if (ctx.mounted) {
                                          setModalState(() {
                                            previewingId = null;
                                            loadingPreview = false;
                                          });
                                        }
                                        return;
                                      }
                                      setModalState(() {
                                        previewingId = v.id;
                                        loadingPreview = true;
                                      });
                                      final firstName = v.name.split(' ').first;
                                      await VoiceService.speak(
                                        'Hola, soy $firstName, así suena mi voz en Orbit.',
                                        voiceId: v.id,
                                        onStart: (_) {
                                          if (ctx.mounted) {
                                            setModalState(() => loadingPreview = false);
                                          }
                                        },
                                        onEnd: () {
                                          if (ctx.mounted) {
                                            setModalState(() {
                                              previewingId = null;
                                              loadingPreview = false;
                                            });
                                          }
                                        },
                                        onError: (err) {
                                          if (ctx.mounted) {
                                            setModalState(() {
                                              previewingId = null;
                                              loadingPreview = false;
                                            });
                                          }
                                          if (mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(err),
                                                backgroundColor: const Color(0xFF27272A),
                                              ),
                                            );
                                          }
                                        },
                                      );
                                    },
                                  ),
                                  if (selected)
                                    const Icon(
                                      Icons.check_rounded,
                                      color: Color(0xFF5EEAD4),
                                      size: 18,
                                    ),
                                ],
                              ),
                              onTap: () async {
                                await VoiceService.stop();
                                await VoiceService.setVoice(v);
                                if (mounted) setState(() {});
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() => VoiceService.stop());
  }

  String _ago(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 1) return 'Ahora';
    if (d.inMinutes < 60) return 'Hace ${d.inMinutes} min';
    if (d.inHours < 24) return 'Hace ${d.inHours} h';
    return 'Hace ${d.inDays} d';
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _orb.pointerAt(e.position, down: true),
      onPointerMove: (e) => _orb.pointerAt(e.position),
      child: _buildScaffold(),
    );
  }

  Widget _buildScaffold() {
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: const Color(0xFF09090B),
      endDrawer: _buildDrawer(),
      onEndDrawerChanged: (open) {
        if (open) _refreshDrawer();
      },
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

  Widget _buildDrawer() {
    return Drawer(
      backgroundColor: const Color(0xFF0E0E11),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Text(
                'Chats',
                style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.picture_in_picture_alt, color: Color(0xFF8A8A96)),
              title: const Text('Orbe flotante', style: TextStyle(color: Colors.white)),
              trailing: Switch(
                value: _overlayOn,
                onChanged: (_) => _toggleOverlay(),
              ),
              onTap: _toggleOverlay,
            ),
            const Divider(color: Color(0xFF26262C), height: 1),
            Expanded(
              child: _history.isEmpty
                  ? const Center(
                      child: Text(
                        'Aún no hay chats',
                        style: TextStyle(color: Color(0xFF8A8A96), fontSize: 15),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _history.length,
                      itemBuilder: (context, i) {
                        final c = _history[i];
                        return ListTile(
                          selected: c.id == _chatId,
                          selectedTileColor: const Color(0xFF1C1C21),
                          title: Text(
                            c.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white),
                          ),
                          subtitle: Text(
                            _ago(c.updated),
                            style: const TextStyle(color: Color(0xFF8A8A96), fontSize: 12),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, color: Color(0xFF8A8A96), size: 20),
                            onPressed: () => _deleteChat(c),
                          ),
                          onTap: () => _openChat(c),
                        );
                      },
                    ),
            ),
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
        tween: Tween<double>(end: _isChatMode ? 112 : 150),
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
            onPressed: _newChat,
          ),
          InkWell(
            onTap: _toggleAutoRead,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: _autoRead ? const Color(0xFF1C1C21) : const Color(0xFF141417),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _autoRead ? Colors.white54 : const Color(0xFF26262C),
                ),
              ),
              child: Icon(
                _autoRead ? Icons.mic : Icons.mic_off,
                color: _autoRead ? Colors.white : const Color(0xFF8A8A96),
                size: 20,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.menu, color: Colors.white, size: 28),
            onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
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
            'Toca al personaje para jugar o escribe abajo',
            style: TextStyle(color: Color(0xFF8A8A96), fontSize: 15),
          ),
        ],
      ),
    );
  }

  Widget _buildChatList() {
    return ListView.builder(
      controller: _scroll,
      itemCount: _messages.length + (_busy ? 1 : 0),
      padding: const EdgeInsets.fromLTRB(20, 132, 20, 10),
      itemBuilder: (context, index) {
        if (index == _messages.length) {
          return Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: _ThinkingIndicator(text: _statusText),
            ),
          );
        }

        final msg = _messages[index];
        final isUser = msg['role'] == 'user';
        final fullText = msg['text'].toString();
        final isAnimating = !isUser && _animatingIndex == index;
        final shownText = isAnimating ? _animatedText : fullText;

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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                isUser
                    ? Text(
                        shownText,
                        style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.4),
                      )
                    : AiMarkdown(shownText),
                if (!isUser && !isAnimating && fullText != _errorText) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        onTap: () => _copyMessage(fullText),
                        borderRadius: BorderRadius.circular(8),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.copy_rounded, color: Color(0xFF8A8A96), size: 15),
                              SizedBox(width: 4),
                              Text(
                                'Copiar',
                                style: TextStyle(color: Color(0xFF8A8A96), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      InkWell(
                        onTap: () => _speak(fullText),
                        borderRadius: BorderRadius.circular(8),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.volume_up_rounded, color: Color(0xFF8A8A96), size: 16),
                              SizedBox(width: 4),
                              Text(
                                'Escuchar',
                                style: TextStyle(color: Color(0xFF8A8A96), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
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
        key: _composerKey,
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
              icon: Icon(
                _listening ? Icons.stop_circle : Icons.mic,
                color: _listening ? Colors.white : const Color(0xFF8A8A96),
              ),
              onPressed: _toggleMic,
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
                onChanged: (_) => _lookAtComposer(),
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: TextButton.icon(
                onPressed: _pickVoice,
                icon: const Icon(Icons.volume_up, color: Color(0xFF8A8A96), size: 18),
                label: Text(
                  VoiceService.voice.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF8A8A96), fontSize: 13),
                ),
              ),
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

class _ThinkingIndicator extends StatefulWidget {
  final String text;
  const _ThinkingIndicator({required this.text});

  @override
  State<_ThinkingIndicator> createState() => _ThinkingIndicatorState();
}

class _ThinkingIndicatorState extends State<_ThinkingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RotationTransition(
          turns: _controller,
          child: const Icon(
            Icons.auto_awesome,
            color: Color(0xFF8A8A96),
            size: 16,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          widget.text,
          style: const TextStyle(
            color: Color(0xFF8A8A96),
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
