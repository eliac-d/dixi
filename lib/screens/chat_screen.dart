import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/chat_store.dart';
import '../services/intent_router.dart';
import '../services/model_manager.dart';
import '../services/permission_service.dart';
import '../services/voice_service.dart';
import '../widgets/orb_controller.dart';
import '../widgets/markdown_view.dart';
import '../widgets/orb_widget.dart';
import 'call_screen.dart';
import 'orb_style_screen.dart';
import 'profile_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const String _errorText = 'Error de conexión';
  static final ModelManager _modelManager = ModelManager();
  static bool _modelManagerReady = false;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final OrbController _orb = OrbController();
  final GlobalKey _composerKey = GlobalKey();
  final List _messages = [];
  List<ChatConversation> _history = [];
  Map? _profile;
  String? _chatId;
  bool _isChatMode = false;
  bool _busy = false;
  bool _streaming = false;
  String _statusText = 'Pensando...';
  bool _listening = false;
  bool _transcribing = false;
  bool _autoRead = false;
  bool _overlayOn = false;
  bool _hasText = false;
  bool _cancelPending = false;
  double _amplitude = 0.0;
  int _recordSeconds = 0;
  final List<double> _waveLevels = List<double>.filled(18, 0.12);
  Timer? _recordTimer;
  Timer? _transcribeTimeout;
  Timer? _typingTimer;
  int? _animatingIndex;
  String _animatedText = '';

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    _syncSavedVoice();
    _loadProfile();
    _ensureModelManager();
  }

  void _onTextChanged() {
    final has = _controller.text.trim().isNotEmpty;
    if (has != _hasText && mounted) {
      setState(() => _hasText = has);
    }
  }

  Future<void> _ensureModelManager() async {
    if (_modelManagerReady) return;
    try {
      await _modelManager.init();
    } catch (_) {}
    _modelManagerReady = true;
    if (mounted) setState(() {});
  }

  Future<void> _syncSavedVoice() async {
    await VoiceService.loadSavedVoice();
    if (mounted) setState(() {});
  }

  Future<void> _loadProfile({bool remote = false}) async {
    final local = await AuthService.getSavedUser();
    if (mounted && local != null) {
      setState(() => _profile = local);
    }
    if (remote) {
      final fresh = await ApiService.getProfile();
      if (mounted && fresh != null) {
        setState(() => _profile = fresh);
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _typingTimer?.cancel();
    _recordTimer?.cancel();
    _transcribeTimeout?.cancel();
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
    await _ensureModelManager();
    if (!mounted) return;
    setState(() {
      _history = list;
      _overlayOn = active;
    });
    _loadProfile(remote: true);
  }

  Future<void> _persist() async {
    final savable = _messages
        .where((m) => m['role'] == 'user' || m['role'] == 'ai')
        .toList();
    if (savable.isEmpty) return;
    _chatId ??= DateTime.now().millisecondsSinceEpoch.toString();
    final first = savable.firstWhere(
      (m) => m['role'] == 'user',
      orElse: () => savable.first,
    )['text'].toString();
    final title = first.length > 40 ? '${first.substring(0, 40)}…' : first;
    await ChatStore.save(
      ChatConversation(
        id: _chatId!,
        title: title,
        updated: DateTime.now().millisecondsSinceEpoch,
        messages: savable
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

  int _findStreamCut(String pending, bool isFirst) {
    final sentenceMatch = RegExp(r'[.!?\n]').firstMatch(pending);
    if (sentenceMatch != null) {
      return sentenceMatch.end;
    }
    if (isFirst && pending.length >= 35) {
      final clauseMatch = RegExp(r'[,;:]').firstMatch(pending);
      if (clauseMatch != null && clauseMatch.end >= 12) {
        return clauseMatch.end;
      }
    }
    return -1;
  }

  void _lookAtComposer() {
    final ro = _composerKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.attached && ro.hasSize) {
      _orb.pointerAt(ro.localToGlobal(ro.size.center(Offset.zero)));
    }
  }

  void _resetVoice() {
    _stopTyping();
    _recordTimer?.cancel();
    _recordTimer = null;
    _transcribeTimeout?.cancel();
    _transcribeTimeout = null;
    VoiceService.stop();
    VoiceService.cancelListening();
    _orb.setSpeaking(false);
    _orb.activity();
    _toOverlay({'t': 'stop'});
  }

  Future<void> _openCall() async {
    _resetVoice();
    if (mounted) {
      setState(() {
        _listening = false;
        _transcribing = false;
        _cancelPending = false;
      });
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CallScreen()),
    );
    if (mounted) {
      _loadProfile(remote: true);
    }
  }

  void _openOrbStyle() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const OrbStyleScreen()),
    );
  }

  void _newChat() {
    _resetVoice();
    setState(() {
      _chatId = null;
      _isChatMode = false;
      _listening = false;
      _transcribing = false;
      _cancelPending = false;
      _streaming = false;
      _messages.clear();
    });
  }

  void _openChat(ChatConversation c) {
    _resetVoice();
    setState(() {
      _chatId = c.id;
      _isChatMode = true;
      _listening = false;
      _transcribing = false;
      _cancelPending = false;
      _streaming = false;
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
            backgroundColor: const Color(0xFF18181D),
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
        backgroundColor: Color(0xFF18181D),
      ),
    );
  }

  Future<void> _sendMessage([String? overrideText]) async {
    final text = (overrideText ?? _controller.text).trim();
    if (text.isEmpty || _busy) return;
    await VoiceService.stop();
    _orb.setSpeaking(false);
    _controller.clear();
    _chatId ??= DateTime.now().millisecondsSinceEpoch.toString();
    final sentId = _chatId;
    int? streamIndex;
    int spokenCursor = 0;
    bool localTtsStarted = false;
    bool firstLocalChunk = true;
    final canStreamLocalTts =
        _autoRead && ApiService.isLocalVoice(VoiceService.voice.id);

    setState(() {
      _isChatMode = true;
      _busy = true;
      _streaming = false;
      _hasText = false;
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
          .where((m) =>
              (m['role'] == 'user' || m['role'] == 'ai') &&
              m['text'] != _errorText)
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
        onToken: (partial) {
          if (!mounted || _chatId != sentId) return;
          setState(() {
            _streaming = true;
            if (streamIndex == null) {
              _messages.add({'role': 'ai', 'text': partial});
              streamIndex = _messages.length - 1;
            } else {
              _messages[streamIndex!]['text'] = partial;
            }
          });
          _scrollDown();

          if (canStreamLocalTts) {
            while (spokenCursor < partial.length) {
              final pending = partial.substring(spokenCursor);
              final cut = _findStreamCut(pending, firstLocalChunk);
              if (cut <= 0) break;
              final chunk = pending.substring(0, cut).trim();
              spokenCursor += cut;
              if (chunk.isEmpty) continue;
              if (!localTtsStarted) {
                localTtsStarted = true;
                VoiceService.beginLocalStream(
                  onStart: (ms) {
                    if (!mounted || _chatId != sentId) return;
                    _orb.setSpeaking(true);
                    _toOverlay({'t': 'speak', 'text': chunk, 'ms': ms});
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
                        backgroundColor: const Color(0xFF18181D),
                      ),
                    );
                  },
                );
              }
              firstLocalChunk = false;
              VoiceService.pushLocalStreamChunk(chunk);
            }
          }
        },
      );

      if (!mounted || _chatId != sentId) return;

      if (streamIndex != null) {
        setState(() {
          _messages[streamIndex!]['text'] = reply;
          _streaming = false;
        });
      } else {
        setState(() {
          _messages.add({'role': 'ai', 'text': reply});
        });
        _startTyping(_messages.length - 1, reply);
      }

      _persist();
      _scrollDown();

      if (localTtsStarted) {
        if (spokenCursor < reply.length) {
          final tail = reply.substring(spokenCursor).trim();
          if (tail.isNotEmpty) {
            VoiceService.pushLocalStreamChunk(tail);
          }
        }
        VoiceService.finishLocalStream();
      } else if (_autoRead) {
        _speak(reply);
      } else {
        _orb.play('neutral', ms: 100);
      }
    } on QuotaExceededException catch (q) {
      if (!mounted || _chatId != sentId) return;
      if (localTtsStarted) await VoiceService.stop();
      setState(() {
        _streaming = false;
        _messages.add({
          'role': 'quota',
          'plan': q.plan,
          'reset': q.formatRemaining(),
        });
      });
      _scrollDown();
      _orb.play('sad', ms: 1500);
      _toOverlay({'t': 'play', 'e': 'sad'});
    } catch (e) {
      if (!mounted || _chatId != sentId) return;
      if (localTtsStarted) await VoiceService.stop();
      final errMsg = e.toString().replaceFirst('Exception: ', '');
      final shown = errMsg.isNotEmpty && errMsg != 'null' ? errMsg : _errorText;
      setState(() {
        _streaming = false;
        if (streamIndex != null) {
          _messages[streamIndex!]['text'] = shown;
        } else {
          _messages.add({'role': 'ai', 'text': shown});
        }
      });
      _scrollDown();
      _orb.play('sad', ms: 2000);
      _toOverlay({'t': 'play', 'e': 'sad'});
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _streaming = false;
        });
      }
    }
  }

  Future<void> _startPushToTalk() async {
    if (_busy || _transcribing || _listening) return;
    HapticFeedback.mediumImpact();
    await VoiceService.stop();
    _orb.setSpeaking(false);
    _recordTimer?.cancel();
    _transcribeTimeout?.cancel();

    setState(() {
      _listening = true;
      _transcribing = false;
      _cancelPending = false;
      _recordSeconds = 0;
      _amplitude = 0.0;
      for (int i = 0; i < _waveLevels.length; i++) {
        _waveLevels[i] = 0.12;
      }
    });

    _recordTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !_listening) {
        t.cancel();
        return;
      }
      setState(() => _recordSeconds++);
    });

    _orb.play('curious', ms: 45000);

    final ok = await VoiceService.startListening(
      pushToTalk: true,
      onAmplitude: (level) {
        if (!mounted || !_listening) return;
        final clamped = level.clamp(0.08, 1.0);
        setState(() {
          _amplitude = clamped;
          _waveLevels.removeAt(0);
          _waveLevels.add(clamped);
        });
      },
      onResult: (text, done) {
        if (!mounted) return;
        if (done) {
          _transcribeTimeout?.cancel();
          _recordTimer?.cancel();
          final trimmed = text.trim();
          setState(() {
            _listening = false;
            _transcribing = false;
            _cancelPending = false;
          });
          if (trimmed.isNotEmpty) {
            _sendMessage(trimmed);
          } else {
            _orb.play('neutral', ms: 100);
          }
        }
      },
      onStop: () {
        if (!mounted) return;
        _recordTimer?.cancel();
        if (_listening) {
          setState(() {
            _listening = false;
            _cancelPending = false;
          });
          if (!_transcribing) {
            _orb.play('neutral', ms: 100);
          }
        } else if (_transcribing) {
          _transcribeTimeout?.cancel();
          setState(() => _transcribing = false);
          _orb.play('neutral', ms: 100);
        }
      },
    );

    if (!ok && mounted) {
      _recordTimer?.cancel();
      setState(() {
        _listening = false;
        _transcribing = false;
        _cancelPending = false;
      });
      _orb.play('neutral', ms: 100);
    }
  }

  void _updatePushToTalkMove(LongPressMoveUpdateDetails details) {
    if (!_listening) return;
    final shouldCancel = details.localOffsetFromOrigin.dx < -72;
    if (shouldCancel != _cancelPending) {
      HapticFeedback.selectionClick();
      setState(() => _cancelPending = shouldCancel);
    }
  }

  Future<void> _endPushToTalk() async {
    if (!_listening) return;
    _recordTimer?.cancel();
    if (_cancelPending) {
      HapticFeedback.lightImpact();
      setState(() {
        _listening = false;
        _transcribing = false;
        _cancelPending = false;
      });
      await VoiceService.cancelListening();
      _orb.play('neutral', ms: 100);
      return;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _listening = false;
      _transcribing = true;
      _cancelPending = false;
    });
    _orb.play('think', ms: 20000);

    _transcribeTimeout?.cancel();
    _transcribeTimeout = Timer(const Duration(seconds: 25), () {
      if (mounted && _transcribing) {
        setState(() => _transcribing = false);
        _orb.play('neutral', ms: 100);
      }
    });

    await VoiceService.stopListening();
  }

  Future<void> _cancelPushToTalk() async {
    if (!_listening) return;
    _recordTimer?.cancel();
    setState(() {
      _listening = false;
      _transcribing = false;
      _cancelPending = false;
    });
    await VoiceService.cancelListening();
    _orb.play('neutral', ms: 100);
  }

  void _showHoldToTalkHint() {
    if (_listening || _transcribing || _busy) return;
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Mantén presionado el micrófono para hablar'),
          duration: Duration(milliseconds: 1400),
          backgroundColor: Color(0xFF18181D),
        ),
      );
  }

  String _formatDuration(int totalSeconds) {
    final m = totalSeconds ~/ 60;
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _openProfile() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          initialProfile: _profile,
          modelManager: _modelManager,
        ),
      ),
    ).then((_) {
      if (mounted) _loadProfile(remote: false);
    });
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
            constraints: const BoxConstraints(maxHeight: 360),
            decoration: BoxDecoration(
              color: const Color(0xFF0A0A0D),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF232329)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.55),
                  blurRadius: 28,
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
                        'Voz de Orbit',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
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
                const Divider(color: Color(0xFF232329), height: 1),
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
                                  ? const Color(0xFF16161B)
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
                                  color: selected ? Colors.white : const Color(0xFFD4D4DC),
                                  fontSize: 13.5,
                                  fontWeight:
                                      selected ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                              subtitle: v.isLocal
                                  ? const Text(
                                      'Local del dispositivo',
                                      style: TextStyle(
                                        color: Color(0xFF8A8A96),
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
                                                backgroundColor: const Color(0xFF18181D),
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
                                      color: Colors.white,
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
      backgroundColor: const Color(0xFF000000),
      drawer: _buildDrawer(),
      onDrawerChanged: (open) {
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
                      height: 126,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF000000), Color(0x00000000)],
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
    final p = _profile ?? {};
    final name = (p['name'] ?? 'Mi cuenta').toString();
    final picture = (p['picture'] ?? '').toString();
    final plan = (p['plan'] ?? 'free').toString().toUpperCase();
    final remaining = (p['requests_remaining'] ?? 0).toString();
    final limit = (p['daily_limit'] ?? 100).toString();

    return Drawer(
      backgroundColor: const Color(0xFF070709),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'ORBIT',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2.2,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    _newChat();
                  },
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text(
                    'Nueva conversación',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
              ),
            ),
            ListTile(
              dense: true,
              leading: const Icon(
                Icons.picture_in_picture_alt_rounded,
                color: Color(0xFF8A8A96),
                size: 20,
              ),
              title: const Text(
                'Orbe flotante',
                style: TextStyle(color: Colors.white, fontSize: 14),
              ),
              trailing: Switch(
                value: _overlayOn,
                activeColor: Colors.black,
                activeTrackColor: Colors.white,
                inactiveThumbColor: const Color(0xFF8A8A96),
                inactiveTrackColor: const Color(0xFF18181D),
                onChanged: (_) => _toggleOverlay(),
              ),
              onTap: _toggleOverlay,
            ),
            const Divider(color: Color(0xFF1E1E24), height: 1),
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 14, 18, 6),
              child: Text(
                'HISTORIAL',
                style: TextStyle(
                  color: Color(0xFF8A8A96),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.4,
                ),
              ),
            ),
            Expanded(
              child: _history.isEmpty
                  ? const Center(
                      child: Text(
                        'Sin conversaciones recientes',
                        style: TextStyle(color: Color(0xFF8A8A96), fontSize: 13.5),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemCount: _history.length,
                      itemBuilder: (context, i) {
                        final c = _history[i];
                        final selected = c.id == _chatId;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 2),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFF16161B)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            title: Text(
                              c.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFFD4D4DC),
                                fontSize: 13.5,
                                fontWeight:
                                    selected ? FontWeight.w600 : FontWeight.normal,
                              ),
                            ),
                            subtitle: Text(
                              _ago(c.updated),
                              style: const TextStyle(
                                color: Color(0xFF8A8A96),
                                fontSize: 11.5,
                              ),
                            ),
                            trailing: IconButton(
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFF8A8A96),
                                size: 18,
                              ),
                              onPressed: () => _deleteChat(c),
                            ),
                            onTap: () => _openChat(c),
                          ),
                        );
                      },
                    ),
            ),
            const Divider(color: Color(0xFF1E1E24), height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: InkWell(
                onTap: () {
                  Navigator.pop(context);
                  _openProfile();
                },
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF111115),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF232329)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: const Color(0xFF1C1C22),
                        backgroundImage:
                            picture.isNotEmpty ? NetworkImage(picture) : null,
                        child: picture.isEmpty
                            ? Text(
                                name.isNotEmpty ? name[0].toUpperCase() : 'O',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '$plan · $remaining/$limit hoy',
                              style: const TextStyle(
                                color: Color(0xFF8A8A96),
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.settings_outlined,
                        color: Color(0xFF8A8A96),
                        size: 19,
                      ),
                    ],
                  ),
                ),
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
      alignment: _isChatMode ? Alignment.topCenter : const Alignment(0, -0.34),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: _isChatMode ? 108 : 154),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOutCubic,
        builder: (context, s, _) => OrbWidget(size: s, controller: _orb),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.menu_rounded, color: Colors.white, size: 24),
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xFF0C0C0F),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF232329)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: _toggleAutoRead,
                  borderRadius: BorderRadius.circular(20),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: _autoRead ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(
                      _autoRead ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                      color: _autoRead ? Colors.black : const Color(0xFF8A8A96),
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                InkWell(
                  onTap: _openCall,
                  borderRadius: BorderRadius.circular(20),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    child: Icon(
                      Icons.call_rounded,
                      color: Color(0xFFD4D4DC),
                      size: 18,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Estilo de Orbit',
            icon: const Icon(
              Icons.blur_circular_rounded,
              color: Colors.white,
              size: 23,
            ),
            onPressed: _openOrbStyle,
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyTexts() {
    return Align(
      alignment: const Alignment(0, 0.24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF0E0E12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF232329)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.adjust_rounded,
                  color: Colors.white,
                  size: 13,
                ),
                SizedBox(width: 6),
                Text(
                  'ORBIT',
                  style: TextStyle(
                    color: Color(0xFFD4D4DC),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.8,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            '¿En qué te ayudo?',
            style: TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Tu asistente en órbita, siempre listo',
            style: TextStyle(
              color: Color(0xFF8A8A96),
              fontSize: 14.5,
              letterSpacing: -0.1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuotaCard(String plan, String resetText) {
    final isFree = plan.toLowerCase() == 'free';
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0C0C0F),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF232329)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.hourglass_empty_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Text(
                isFree
                    ? 'Límite gratuito alcanzado'
                    : 'Límite de solicitudes alcanzado',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isFree
                ? 'Tus solicitudes diarias se renuevan $resetText. Puedes mejorar tu plan para continuar al instante.'
                : 'Tu cuota actual se renueva $resetText.',
            style: const TextStyle(color: Color(0xFFD4D4DC), fontSize: 13.5, height: 1.4),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 36,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: _openProfile,
              child: const Text(
                'Ver perfil y plan',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatList() {
    final showLoader = _busy && !_streaming;
    return ListView.builder(
      controller: _scroll,
      itemCount: _messages.length + (showLoader ? 1 : 0),
      padding: const EdgeInsets.fromLTRB(18, 128, 18, 10),
      itemBuilder: (context, index) {
        if (index == _messages.length) {
          return Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: _ThinkingIndicator(text: _statusText),
            ),
          );
        }

        final msg = _messages[index];
        if (msg['role'] == 'quota') {
          return _buildQuotaCard(
            (msg['plan'] ?? 'free').toString(),
            (msg['reset'] ?? 'mañana').toString(),
          );
        }

        final isUser = msg['role'] == 'user';
        final fullText = msg['text'].toString();
        final isAnimating = !isUser && _animatingIndex == index;
        final isStreamingThis = !isUser && _streaming && index == _messages.length - 1;
        final shownText = isAnimating ? _animatedText : fullText;

        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: EdgeInsets.symmetric(
              horizontal: isUser ? 16 : 6,
              vertical: isUser ? 11 : 4,
            ),
            constraints: BoxConstraints(
              maxWidth: isUser ? MediaQuery.of(context).size.width * 0.8 : double.infinity,
            ),
            decoration: BoxDecoration(
              color: isUser ? const Color(0xFF16161B) : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              border: isUser ? Border.all(color: const Color(0xFF26262E)) : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                isUser
                    ? Text(
                        shownText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          height: 1.4,
                        ),
                      )
                    : AiMarkdown(shownText),
                if (!isUser && !isAnimating && !isStreamingThis && fullText != _errorText) ...[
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
                              Icon(Icons.copy_rounded, color: Color(0xFF8A8A96), size: 14.5),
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
                              Icon(Icons.volume_up_rounded, color: Color(0xFF8A8A96), size: 15.5),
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
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
      child: AnimatedContainer(
        key: _composerKey,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
        decoration: BoxDecoration(
          color: const Color(0xFF0D0D10),
          borderRadius: BorderRadius.circular(32),
          border: Border.all(
            color: _listening
                ? (_cancelPending
                    ? const Color(0xFF4A4A54)
                    : Colors.white.withOpacity(0.55))
                : const Color(0xFF232329),
            width: _listening ? 1.2 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.45),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: _listening
                  ? Container(
                      key: const ValueKey('rec_badge'),
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _cancelPending
                            ? const Color(0xFF1C1C22)
                            : const Color(0xFF18181E),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _cancelPending
                            ? Icons.delete_outline_rounded
                            : Icons.mic_rounded,
                        color: _cancelPending
                            ? const Color(0xFF8A8A96)
                            : Colors.white,
                        size: 19,
                      ),
                    )
                  : Material(
                      key: const ValueKey('voice_btn'),
                      color: const Color(0xFF17171C),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _transcribing ? null : _pickVoice,
                        child: const SizedBox(
                          width: 38,
                          height: 38,
                          child: Icon(
                            Icons.graphic_eq_rounded,
                            color: Color(0xFFD4D4DC),
                            size: 19,
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: child,
                ),
                child: _listening
                    ? _buildRecordingBar()
                    : _transcribing
                        ? const _TranscribingBar(key: ValueKey('transcribing'))
                        : TextField(
                            key: const ValueKey('input_field'),
                            controller: _controller,
                            minLines: 1,
                            maxLines: 4,
                            textInputAction: TextInputAction.send,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                            ),
                            decoration: const InputDecoration(
                              hintText: 'Pregúntale a Orbit',
                              hintStyle: TextStyle(
                                color: Color(0xFF8A8A96),
                                fontSize: 15,
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(vertical: 8),
                            ),
                            onChanged: (_) => _lookAtComposer(),
                            onSubmitted: (_) => _sendMessage(),
                          ),
              ),
            ),
            const SizedBox(width: 8),
            _buildRightActionButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordingBar() {
    return Row(
      key: const ValueKey('recording_bar'),
      children: [
        _PulseDot(active: !_cancelPending),
        const SizedBox(width: 8),
        Text(
          _formatDuration(_recordSeconds),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _cancelPending
              ? const Text(
                  'Suelta para cancelar',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xFF8A8A96),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: _waveLevels.map((lvl) {
                    final h = 4.0 + (lvl * 18.0);
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 80),
                      width: 2.4,
                      height: h,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.45 + (lvl * 0.55)),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    );
                  }).toList(),
                ),
        ),
        if (!_cancelPending) ...[
          const SizedBox(width: 8),
          const Icon(
            Icons.chevron_left_rounded,
            color: Color(0xFF6B6B76),
            size: 16,
          ),
        ],
      ],
    );
  }

  Widget _buildRightActionButton() {
    final showSend = _hasText && !_listening && !_transcribing;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) => ScaleTransition(
        scale: Tween<double>(begin: 0.72, end: 1.0).animate(anim),
        child: FadeTransition(
          opacity: anim,
          child: child,
        ),
      ),
      child: showSend
          ? Material(
              key: const ValueKey('send_btn'),
              color: Colors.white,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _busy ? null : () => _sendMessage(),
                child: const SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(
                    Icons.arrow_upward_rounded,
                    color: Colors.black,
                    size: 20,
                  ),
                ),
              ),
            )
          : GestureDetector(
              key: const ValueKey('mic_btn'),
              onTap: _showHoldToTalkHint,
              onLongPressStart: (_) => _startPushToTalk(),
              onLongPressMoveUpdate: _updatePushToTalkMove,
              onLongPressEnd: (_) => _endPushToTalk(),
              onLongPressCancel: _cancelPushToTalk,
              child: AnimatedScale(
                scale: _listening ? 1.14 : 1.0,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _listening
                        ? (_cancelPending
                            ? const Color(0xFF23232A)
                            : Colors.white)
                        : _transcribing
                            ? const Color(0xFF1A1A20)
                            : Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: _listening && !_cancelPending
                        ? [
                            BoxShadow(
                              color: Colors.white.withOpacity(0.18 + (_amplitude * 0.22)),
                              blurRadius: 14,
                              spreadRadius: 2,
                            ),
                          ]
                        : null,
                  ),
                  child: _transcribing
                      ? const Center(
                          child: SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        )
                      : Icon(
                          _cancelPending
                              ? Icons.close_rounded
                              : Icons.mic_rounded,
                          color: _cancelPending
                              ? const Color(0xFFD4D4DC)
                              : Colors.black,
                          size: 20,
                        ),
                ),
              ),
            ),
    );
  }
}

class _PulseDot extends StatefulWidget {
  final bool active;
  const _PulseDot({required this.active});

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1.0).animate(_c),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: widget.active ? Colors.white : const Color(0xFF6B6B76),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _TranscribingBar extends StatefulWidget {
  const _TranscribingBar({super.key});

  @override
  State<_TranscribingBar> createState() => _TranscribingBarState();
}

class _TranscribingBarState extends State<_TranscribingBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(4, (i) {
                final phase = (_c.value * 2 * math.pi) - (i * 0.7);
                final h = 5.0 + ((math.sin(phase) + 1) * 4.5);
                return Container(
                  width: 2.5,
                  height: h,
                  margin: const EdgeInsets.only(right: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.55 + ((math.sin(phase) + 1) * 0.22)),
                    borderRadius: BorderRadius.circular(2),
                  ),
                );
              }),
            );
          },
        ),
        const SizedBox(width: 8),
        const Text(
          'Transcribiendo...',
          style: TextStyle(
            color: Color(0xFFD4D4DC),
            fontSize: 14,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.1,
          ),
        ),
      ],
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
