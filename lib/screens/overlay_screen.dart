import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/action_service.dart';
import '../widgets/orb_controller.dart';
import '../widgets/orb_widget.dart';

class OverlayScreen extends StatefulWidget {
  const OverlayScreen({super.key});

  @override
  State<OverlayScreen> createState() => _OverlayScreenState();
}

class _OverlayScreenState extends State<OverlayScreen> {
  final OrbController _orb = OrbController();
  final math.Random _rng = math.Random();

  StreamSubscription<dynamic>? _sub;
  Timer? _bubbleTimer;
  Timer? _idleTimer;
  Timer? _batteryTimer;
  Timer? _comboTimer;
  Timer? _breathTimer;
  Timer? _sparkTimer;

  String? _bubble;
  String _lastBubble = '';
  bool _muted = false;
  bool _showTools = false;

  int? _batteryPct;
  bool _charging = false;
  bool _wasCharging = false;
  bool _batteryChecked = false;

  int _tapCombo = 0;
  int _petCount = 0;

  bool _breathing = false;
  int _breathStep = 0;
  int _breathTick = 0;

  bool _gameActive = false;
  int _gameScore = 0;
  Offset _sparkPos = const Offset(0.5, 0.5);

  static const List _expressions = [
    'happy',
    'wink',
    'love',
    'surprised',
    'dizzy',
    'sleepy',
    'curious',
    'blush',
    'laugh',
    'cool',
  ];

  @override
  void initState() {
    super.initState();
    _syncStyle();
    _sub = FlutterOverlayWindow.overlayListener.listen(_onData);
    _pollBattery(announce: false);
    _batteryTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _pollBattery(announce: true);
    });
    _scheduleIdle();
    Future.delayed(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      _orb.play('wink');
      _say(_generateMessage('boot'));
    });
  }

  Future<void> _syncStyle() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await OrbStyleStore.init();
      if (mounted) {
        setState(() {});
      }
    } catch (_) {}
  }

  void _onData(dynamic d) {
    if (d is! Map) return;
    final t = d['t'];
    if (t == 'speak') {
      final ms = d['ms'];
      _orb.setSpeaking(true);
      _orb.reactToText(
        (d['text'] ?? '').toString(),
        speechMs: ms is num ? ms.toInt() : null,
      );
    } else if (t == 'stop') {
      _orb.setSpeaking(false);
    } else if (t == 'play') {
      _orb.play((d['e'] ?? 'happy').toString());
    } else if (t == 'style') {
      _syncStyle();
      _orb.play('surprised');
      _say('¡Nuevo look listo!');
    } else if (t == 'battery') {
      final pct = d['pct'];
      final ch = d['charging'];
      if (pct is num) {
        _applyBattery(pct.toInt().clamp(0, 100), ch == true, announce: true);
      }
    } else if (t == 'msg') {
      final text = (d['text'] ?? '').toString().trim();
      if (text.isNotEmpty) {
        _say(text, force: true);
      }
    } else if (t == 'mood') {
      final e = (d['e'] ?? 'happy').toString();
      _orb.play(e);
      _say(_generateMessage('idle'));
    }
  }

  Future<void> _pollBattery({required bool announce}) async {
    try {
      final raw = await ActionService.getBattery();
      if (raw == null || raw.isEmpty) return;
      final match = RegExp(r'(\d{1,3})\s*%').firstMatch(raw);
      if (match == null) return;
      final pct = int.tryParse(match.group(1) ?? '');
      if (pct == null) return;
      final lower = raw.toLowerCase();
      final charging = lower.contains('cargando') || lower.contains('charging');
      _applyBattery(pct.clamp(0, 100), charging, announce: announce);
    } catch (_) {}
  }

  void _applyBattery(int pct, bool charging, {required bool announce}) {
    final prevCharging = _wasCharging;
    final prevChecked = _batteryChecked;
    _batteryPct = pct;
    _charging = charging;
    _wasCharging = charging;
    _batteryChecked = true;
    if (mounted) {
      setState(() {});
    }
    if (!announce) {
      _playBatteryMood();
      return;
    }
    if (prevChecked && charging && !prevCharging) {
      _orb.play('love');
      _say(_generateMessage('charging'));
      return;
    }
    if (prevChecked && !charging && prevCharging && pct >= 95) {
      _orb.play('happy');
      _say('¡Al $pct%! Energía completa, listo para rodar.');
      return;
    }
    if (pct <= 15 && !charging) {
      _orb.play('sad');
      _say(_generateMessage('batteryLow'));
    }
  }

  void _playBatteryMood() {
    final pct = _batteryPct;
    if (_charging) {
      _orb.play('happy');
      return;
    }
    if (pct == null) return;
    if (pct <= 15) {
      _orb.play('sad');
    } else if (pct <= 30) {
      _orb.play('sleepy');
    } else if (pct >= 85) {
      _orb.play('wink');
    }
  }

  void _scheduleIdle() {
    _idleTimer?.cancel();
    final seconds = 42 + _rng.nextInt(48);
    _idleTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted) return;
      if (!_breathing && !_gameActive) {
        _playBatteryMood();
        _say(_generateMessage('idle'));
      }
      _scheduleIdle();
    });
  }

  String _generateMessage(String event) {
    final pct = _batteryPct;
    final hour = DateTime.now().hour;

    final openers = _charging
        ? ['¡Mmm energía!', 'Cargando pilas:', '¡Chispitas ricas!']
        : (pct != null && pct <= 20)
            ? ['Me apago poquito...', 'Batería bajita:', '¡Ay, necesito cable!']
            : hour < 12
                ? ['Buenos días.', '¡Arriba ese ánimo!', 'Mañana lista.']
                : hour < 19
                    ? ['Ey, sigo aquí.', '¡Qué onda!', 'Todo tranqui.']
                    : ['Modo noche.', 'Ya es tarde...', 'Sigo de guardia.'];

    final cores = <String>[];
    if (event == 'boot') {
      cores.addAll([
        'Ya vine a hacerte compañía.',
        'Orbit en modo bolsillo.',
        'Listo para distraerte un rato.',
        'Si te aburres, tócame.',
      ]);
    } else if (event == 'charging') {
      cores.addAll([
        'Gracias por enchufarme al $pct%.',
        'Subiendo energía al $pct%.',
        'Esto sabe a turbo ($pct%).',
      ]);
    } else if (event == 'batteryLow') {
      cores.addAll([
        'Queda $pct%, búscame un cargador.',
        'Solo $pct% y me da sueño.',
        'Estoy en $pct%, modo ahorro mental.',
      ]);
    } else if (event == 'tap') {
      if (pct != null && pct <= 19 && !_charging) {
        cores.addAll([
          '¡Hey! casi no tengo fuerzas.',
          'Despacito, estoy al $pct%.',
          'Dame cargador y te bailo.',
        ]);
      } else {
        cores.addAll([
          '¡Ey! eso hizo cosquillas.',
          '¿Me llamabas o solo juegas?',
          'Aquí estoy, vigilando todo.',
          'Doble toque para herramientas.',
          'Un toque más y giro.',
        ]);
      }
    } else if (event == 'combo') {
      cores.addAll([
        '¡Paraa! me mareo.',
        '¡Combo x$_tapCombo! qué energía.',
        '¡Basta de cosquillas!',
        'Ok ya, tú ganas el torneo.',
      ]);
    } else if (event == 'pet') {
      cores.addAll([
        'Aww, eso se sintió bien.',
        'Gracias por el cariño.',
        'Prometo no romper tus apps.',
        'Modo consentido activado.',
      ]);
    } else {
      if (pct != null && pct <= 25 && !_charging) {
        cores.addAll([
          'Mi batería anda en $pct%.',
          'Bostezo digital al $pct%.',
        ]);
      } else if (hour >= 22 || hour < 6) {
        cores.addAll([
          'Descansa los ojos un poco.',
          'Buena hora para dormir.',
          '¿Qué hacemos despiertos todavía?',
        ]);
      } else {
        cores.addAll([
          'Toma un traguito de agua.',
          'Estira los hombros dos segundos.',
          '¿Probamos un minijuego?',
          'Todo bajo control por aquí.',
          'A veces solo floto y ya.',
        ]);
      }
    }

    final closers = [
      '',
      '',
      ' ✨',
      ' :)',
      ' 👀',
      ' ⚡',
    ];

    String candidate = '';
    for (int i = 0; i < 6; i++) {
      final useOpener = event == 'idle' || event == 'boot' || _rng.nextBool();
      final o = useOpener ? '${openers[_rng.nextInt(openers.length)]} ' : '';
      final c = cores[_rng.nextInt(cores.length)];
      final e = closers[_rng.nextInt(closers.length)];
      candidate = '$o$c$e'.trim();
      if (candidate != _lastBubble) break;
    }
    _lastBubble = candidate;
    return candidate;
  }

  void _say(String text, {bool force = false, int seconds = 4}) {
    if (_muted && !force) return;
    _bubbleTimer?.cancel();
    if (!mounted) return;
    setState(() => _bubble = text);
    _bubbleTimer = Timer(Duration(seconds: seconds), () {
      if (mounted) {
        setState(() => _bubble = null);
      }
    });
  }

  void _onOrbTap() {
    if (_gameActive) return;
    _orb.poke();
    _tapCombo += 1;
    _comboTimer?.cancel();
    _comboTimer = Timer(const Duration(milliseconds: 1100), () {
      _tapCombo = 0;
    });
    if (_tapCombo >= 4) {
      _orb.play('dizzy');
      _say(_generateMessage('combo'), seconds: 3);
      _tapCombo = 0;
      return;
    }
    if (_tapCombo == 2) {
      _orb.play('surprised');
      return;
    }
    _playBatteryMood();
    _say(_generateMessage('tap'), seconds: 3);
  }

  void _onOrbDoubleTap() {
    if (!mounted) return;
    setState(() => _showTools = !_showTools);
    _orb.play(_showTools ? 'curious' : 'happy');
  }

  void _onOrbLongPress() {
    _petCount += 1;
    _orb.play(_petCount.isEven ? 'blush' : 'love');
    _say(_generateMessage('pet'), seconds: 3);
  }

  void _randomTrick() {
    final e = _expressions[_rng.nextInt(_expressions.length)].toString();
    _orb.play(e);
    _say('Expresión: $e', seconds: 2);
  }

  void _toggleBreathing() {
    if (_breathing) {
      _breathTimer?.cancel();
      setState(() {
        _breathing = false;
        _bubble = null;
      });
      _orb.play('happy');
      return;
    }
    _stopGame();
    setState(() {
      _breathing = true;
      _showTools = false;
      _breathStep = 0;
      _breathTick = 4;
    });
    _orb.play('curious');
    _say('Inhala... 4', force: true, seconds: 5);
    _breathTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_breathing) return;
      _breathTick -= 1;
      if (_breathTick <= 0) {
        _breathStep = (_breathStep + 1) % 3;
        _breathTick = 4;
        if (_breathStep == 0) {
          _orb.play('curious');
        } else if (_breathStep == 1) {
          _orb.play('blush');
        } else {
          _orb.play('sleepy');
        }
      }
      final label = _breathStep == 0
          ? 'Inhala'
          : _breathStep == 1
              ? 'Sostén'
              : 'Exhala';
      _say('$label... $_breathTick', force: true, seconds: 2);
    });
  }

  void _toggleGame() {
    if (_gameActive) {
      _stopGame();
      return;
    }
    _breathTimer?.cancel();
    setState(() {
      _breathing = false;
      _gameActive = true;
      _gameScore = 0;
      _showTools = false;
    });
    _moveSpark();
    _orb.play('happy');
    _say('¡Atrapa las chispas!', force: true, seconds: 2);
    _sparkTimer?.cancel();
    _sparkTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted && _gameActive) {
        _moveSpark();
      }
    });
  }

  void _stopGame() {
    _sparkTimer?.cancel();
    if (!mounted) return;
    if (_gameActive) {
      final score = _gameScore;
      setState(() => _gameActive = false);
      _orb.play(score >= 5 ? 'love' : 'wink');
      _say('Puntaje: $score chispas ✨', force: true, seconds: 3);
    }
  }

  void _moveSpark() {
    if (!mounted) return;
    setState(() {
      _sparkPos = Offset(
        0.16 + _rng.nextDouble() * 0.68,
        0.18 + _rng.nextDouble() * 0.56,
      );
    });
  }

  void _hitSpark() {
    _gameScore += 1;
    _orb.play(_gameScore % 3 == 0 ? 'surprised' : 'happy');
    _moveSpark();
    _say('$_gameScore ✨', force: true, seconds: 1);
  }

  Future<void> _toggleFlashlight() async {
    final ok = await ActionService.execute('flashlight');
    _orb.play(ok ? 'wink' : 'sad');
    _say(ok ? 'Linterna alternada' : 'Sin acceso aquí', force: true, seconds: 2);
  }

  Future<void> _toggleMedia() async {
    final ok = await ActionService.execute('mediaControl', target: 'toggle');
    _orb.play(ok ? 'happy' : 'curious');
    _say(ok ? 'Play / Pausa' : 'Sin música activa', force: true, seconds: 2);
  }

  Color _batteryColor() {
    if (_charging) return const Color(0xFF4ADE80);
    final pct = _batteryPct;
    if (pct == null) return const Color(0xFF8E8E98);
    if (pct <= 19) return const Color(0xFFF87171);
    if (pct <= 39) return const Color(0xFFFBBF24);
    return const Color(0xFFD4D4DC);
  }

  Widget _toolButton({
    required IconData icon,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: active ? Colors.white : const Color(0xE615151A),
          shape: BoxShape.circle,
          border: Border.all(
            color: active ? Colors.white : const Color(0xFF2E2E38),
          ),
        ),
        child: Icon(
          icon,
          size: 15,
          color: active ? Colors.black : Colors.white,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _bubbleTimer?.cancel();
    _idleTimer?.cancel();
    _batteryTimer?.cancel();
    _comboTimer?.cancel();
    _breathTimer?.cancel();
    _sparkTimer?.cancel();
    _orb.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showBatteryBadge =
        _batteryPct != null && (_showTools || _charging || _batteryPct! <= 20);

    return Material(
      color: Colors.transparent,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) {
                final s = math.min(box.maxWidth, box.maxHeight) * 0.86;
                return Stack(
                  children: [
                    Center(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _onOrbTap,
                        onDoubleTap: _onOrbDoubleTap,
                        onLongPress: _onOrbLongPress,
                        child: AnimatedScale(
                          scale: _breathing
                              ? (_breathStep == 0
                                  ? 1.08
                                  : _breathStep == 1
                                      ? 1.08
                                      : 0.90)
                              : 1.0,
                          duration: const Duration(milliseconds: 900),
                          curve: Curves.easeInOut,
                          child: OrbWidget(
                            size: s,
                            controller: _orb,
                            interactive: false,
                          ),
                        ),
                      ),
                    ),
                    if (_gameActive)
                      Positioned(
                        left: box.maxWidth * _sparkPos.dx - 16,
                        top: box.maxHeight * _sparkPos.dy - 16,
                        child: GestureDetector(
                          onTap: _hitSpark,
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x99FFFFFF),
                                  blurRadius: 12,
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          if (_bubble != null)
            Positioned(
              top: 2,
              left: 6,
              right: 36,
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xEB0C0C0F),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF2E2E38)),
                    ),
                    child: Text(
                      _bubble!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (showBatteryBadge)
            Positioned(
              bottom: _showTools ? 40 : 4,
              left: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xE00C0C0F),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: const Color(0xFF222229)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _charging
                          ? Icons.bolt_rounded
                          : Icons.battery_std_rounded,
                      size: 11,
                      color: _batteryColor(),
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '$_batteryPct%',
                      style: TextStyle(
                        color: _batteryColor(),
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_showTools)
            Positioned(
              bottom: 4,
              left: 4,
              right: 4,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 5,
                runSpacing: 5,
                children: [
                  _toolButton(
                    icon: Icons.casino_rounded,
                    onTap: _randomTrick,
                  ),
                  _toolButton(
                    icon: Icons.auto_awesome_rounded,
                    onTap: _toggleGame,
                    active: _gameActive,
                  ),
                  _toolButton(
                    icon: Icons.air_rounded,
                    onTap: _toggleBreathing,
                    active: _breathing,
                  ),
                  _toolButton(
                    icon: Icons.flashlight_on_rounded,
                    onTap: _toggleFlashlight,
                  ),
                  _toolButton(
                    icon: Icons.music_note_rounded,
                    onTap: _toggleMedia,
                  ),
                  _toolButton(
                    icon: _muted
                        ? Icons.chat_bubble_outline_rounded
                        : Icons.chat_bubble_rounded,
                    onTap: () {
                      setState(() => _muted = !_muted);
                      if (!_muted) {
                        _say('Mensajitos activos', force: true, seconds: 2);
                      }
                    },
                    active: !_muted,
                  ),
                  _toolButton(
                    icon: Icons.sync_rounded,
                    onTap: () async {
                      await _syncStyle();
                      _orb.play('wink');
                      _say('Estilo actualizado', force: true, seconds: 2);
                    },
                  ),
                ],
              ),
            ),
          Positioned(
            top: 4,
            right: 4,
            child: Column(
              children: [
                GestureDetector(
                  onTap: () => FlutterOverlayWindow.closeOverlay(),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: const Color(0xCC141417),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF2E2E38)),
                    ),
                    child:
                        const Icon(Icons.close, color: Colors.white70, size: 15),
                  ),
                ),
                const SizedBox(height: 5),
                GestureDetector(
                  onTap: _onOrbDoubleTap,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: _showTools
                          ? Colors.white
                          : const Color(0xCC141417),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF2E2E38)),
                    ),
                    child: Icon(
                      _showTools
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.tune_rounded,
                      color: _showTools ? Colors.black : Colors.white70,
                      size: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
