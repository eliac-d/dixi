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
  Timer? _stylePollTimer;
  Timer? _comboTimer;
  Timer? _breathTimer;
  Timer? _sparkTimer;
  Timer? _focusTimer;

  String? _bubble;
  String _lastBubble = '';
  String _lastStyleRaw = '';
  bool _muted = false;
  bool _showTools = false;
  bool _resizing = false;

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
  int _bestScore = 0;
  Offset _sparkPos = const Offset(0.5, 0.5);

  int _focusSeconds = 0;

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

  static const List _oracleAnswers = [
    'Sí, dale sin miedo.',
    'Mejor espera un rato.',
    '100% que sí.',
    'Hoy no lo veo claro.',
    'Hazlo, te va a gustar.',
    'Pregúntame en un minuto.',
    'Ni lo pienses: no.',
    'Confía en tu instinto.',
  ];

  @override
  void initState() {
    super.initState();
    _initStateData();
    _sub = FlutterOverlayWindow.overlayListener.listen(_onData);
    _pollBattery(announce: false);
    _batteryTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _pollBattery(announce: true);
    });
    _stylePollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _checkStyleChanged();
    });
    _scheduleIdle();
    Future.delayed(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      _orb.play('wink');
      _say(_generateMessage('boot'));
    });
  }

  Future<void> _initStateData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      _bestScore = prefs.getInt('orbit_overlay_best_score') ?? 0;
      _lastStyleRaw = prefs.getString('orbit_active_style_json') ?? '';
      await OrbStyleStore.init();
      if (mounted) {
        setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _checkStyleChanged() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString('orbit_active_style_json') ?? '';
      if (raw != _lastStyleRaw) {
        _lastStyleRaw = raw;
        await OrbStyleStore.init();
        if (mounted) {
          setState(() {});
          _orb.play('surprised');
          _say('¡Look actualizado!', seconds: 2);
        }
      }
    } catch (_) {}
  }

  Future<void> _forceSyncStyle() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      _lastStyleRaw = prefs.getString('orbit_active_style_json') ?? '';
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
      _forceSyncStyle();
      _orb.play('wink');
      _say('¡Look actualizado!', seconds: 2);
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
      _orb.play((d['e'] ?? 'happy').toString());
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
      _say('¡Al $pct%! Energía completa.');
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
    final seconds = 45 + _rng.nextInt(45);
    _idleTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted) return;
      if (!_breathing && !_gameActive && _focusSeconds <= 0) {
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
        ? ['¡Mmm energía!', 'Cargando pilas:', '¡Qué rico voltaje!']
        : (pct != null && pct <= 20)
            ? ['Batería bajita:', 'Me apago poquito...', '¡Dame cable!']
            : hour < 12
                ? ['¡Buenos días!', '¡Arriba!', 'Buena mañana.']
                : hour < 19
                    ? ['Ey, sigo aquí.', '¿Cómo vas?', 'Todo tranqui.']
                    : ['Modo noche.', 'Ya es tarde...', 'Sigo despierto.'];

    final cores = <String>[];
    if (event == 'boot') {
      cores.addAll([
        'Orbit listo para entretenerte.',
        'Doble toque para abrir juegos.',
        'Aquí estoy de compañía.',
      ]);
    } else if (event == 'charging') {
      cores.addAll([
        'Subiendo energía al $pct%.',
        'Gracias por el cargador ($pct%).',
      ]);
    } else if (event == 'batteryLow') {
      cores.addAll([
        'Solo queda $pct%, búscame energía.',
        'En $pct% me entra sueño.',
      ]);
    } else if (event == 'tap') {
      if (pct != null && pct <= 19 && !_charging) {
        cores.addAll([
          'Despacito, estoy al $pct%.',
          'Dame cargador y te bailo.',
        ]);
      } else {
        cores.addAll([
          '¡Eso hizo cosquillas!',
          '¿Jugamos un rato?',
          'Doble toque para el panel.',
          '¡Sigo activo por aquí!',
        ]);
      }
    } else if (event == 'combo') {
      cores.addAll([
        '¡Paraa, me mareo!',
        '¡Combo x$_tapCombo! Qué velocidad.',
        '¡Ya, me rindo!',
      ]);
    } else if (event == 'pet') {
      cores.addAll([
        'Aww, gracias por el cariño.',
        'Modo consentido activado.',
        'Eso me recarga el ánimo.',
      ]);
    } else {
      if (hour >= 22 || hour < 6) {
        cores.addAll([
          'Descansa la vista un minuto.',
          '¿Qué hacemos despiertos aún?',
        ]);
      } else {
        cores.addAll([
          'Toma un traguito de agua.',
          'Estira los hombros dos segundos.',
          '¿Probamos Caza chispas?',
          'Pídeme una decisión con el oráculo.',
        ]);
      }
    }

    final closers = ['', '', ' ✨', ' :)', ' ⚡'];
    String out = '';
    for (int i = 0; i < 6; i++) {
      final o = (event == 'idle' || event == 'boot' || _rng.nextBool())
          ? '${openers[_rng.nextInt(openers.length)]} '
          : '';
      final c = cores[_rng.nextInt(cores.length)];
      final e = closers[_rng.nextInt(closers.length)];
      out = '$o$c$e'.trim();
      if (out != _lastBubble) break;
    }
    _lastBubble = out;
    return out;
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

  Future<void> _setToolsOpen(bool open) async {
    if (_resizing) return;
    _resizing = true;
    try {
      if (open) {
        await FlutterOverlayWindow.resizeOverlay(250, 390, true);
        if (mounted) setState(() => _showTools = true);
        _orb.play('curious');
      } else {
        if (mounted) setState(() => _showTools = false);
        await FlutterOverlayWindow.resizeOverlay(180, 180, true);
        _orb.play('happy');
      }
    } catch (_) {
      if (mounted) setState(() => _showTools = open);
    } finally {
      _resizing = false;
    }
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
    _playBatteryMood();
    _say(_generateMessage('tap'), seconds: 3);
  }

  void _onOrbLongPress() {
    _petCount += 1;
    _orb.play(_petCount.isEven ? 'blush' : 'love');
    _say(_generateMessage('pet'), seconds: 3);
  }

  void _randomTrick() {
    final e = _expressions[_rng.nextInt(_expressions.length)].toString();
    _orb.play(e);
    _say('Ánimo: $e', force: true, seconds: 2);
  }

  void _askOracle() {
    final ans = _oracleAnswers[_rng.nextInt(_oracleAnswers.length)].toString();
    _orb.play(_rng.nextBool() ? 'wink' : 'curious');
    _say(ans, force: true, seconds: 4);
  }

  void _rollDice() {
    final n = 1 + _rng.nextInt(6);
    _orb.play(n == 6 ? 'love' : (n == 1 ? 'sad' : 'surprised'));
    _say('Dado: salió un $n', force: true, seconds: 3);
  }

  void _toggleFocusTimer() {
    if (_focusSeconds > 0) {
      _focusTimer?.cancel();
      setState(() => _focusSeconds = 0);
      _say('Timer cancelado', force: true, seconds: 2);
      return;
    }
    setState(() => _focusSeconds = 300);
    _orb.play('cool');
    _say('Enfoque: 5 min iniciados', force: true, seconds: 3);
    _focusTimer?.cancel();
    _focusTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_focusSeconds <= 1) {
        _focusTimer?.cancel();
        setState(() => _focusSeconds = 0);
        _orb.play('love');
        _say('¡Meta cumplida! Tómate un respiro.', force: true, seconds: 5);
      } else {
        setState(() => _focusSeconds -= 1);
      }
    });
  }

  void _toggleBreathing() {
    if (_breathing) {
      _breathTimer?.cancel();
      setState(() => _breathing = false);
      _orb.play('happy');
      _say('Respiración lista', force: true, seconds: 2);
      return;
    }
    _stopGame();
    _setToolsOpen(false);
    setState(() {
      _breathing = true;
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
        _orb.play(_breathStep == 0
            ? 'curious'
            : (_breathStep == 1 ? 'blush' : 'sleepy'));
      }
      final label = _breathStep == 0
          ? 'Inhala'
          : (_breathStep == 1 ? 'Sostén' : 'Exhala');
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
    });
    _setToolsOpen(false);
    _moveSpark();
    _orb.play('happy');
    _say('¡Atrapa las chispas!', force: true, seconds: 2);
    _sparkTimer?.cancel();
    _sparkTimer = Timer.periodic(const Duration(milliseconds: 1800), (_) {
      if (mounted && _gameActive) {
        _moveSpark();
      }
    });
  }

  Future<void> _stopGame() async {
    _sparkTimer?.cancel();
    if (!_gameActive) return;
    final score = _gameScore;
    if (mounted) {
      setState(() => _gameActive = false);
    }
    if (score > _bestScore) {
      _bestScore = score;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt('orbit_overlay_best_score', _bestScore);
      } catch (_) {}
      _orb.play('love');
      _say('¡Nuevo récord: $score! ✨', force: true, seconds: 4);
    } else {
      _orb.play(score >= 5 ? 'happy' : 'wink');
      _say('Puntaje: $score (récord $_bestScore)', force: true, seconds: 3);
    }
  }

  void _moveSpark() {
    if (!mounted) return;
    setState(() {
      _sparkPos = Offset(
        0.16 + _rng.nextDouble() * 0.68,
        0.22 + _rng.nextDouble() * 0.54,
      );
    });
  }

  void _hitSpark() {
    _gameScore += 1;
    _orb.play(_gameScore % 3 == 0 ? 'surprised' : 'happy');
    _moveSpark();
    _say('$_gameScore ✨', force: true, seconds: 1);
  }

  String _formatTimer(int total) {
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Color _batteryColor() {
    if (_charging) return const Color(0xFF4ADE80);
    final pct = _batteryPct;
    if (pct == null) return const Color(0xFF8E8E98);
    if (pct <= 19) return const Color(0xFFF87171);
    if (pct <= 39) return const Color(0xFFFBBF24);
    return const Color(0xFFD4D4DC);
  }

  Widget _actionTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: active ? Colors.white : const Color(0xFF17171D),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? Colors.white : const Color(0xFF2B2B36),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? Colors.black : Colors.white,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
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
    _stylePollTimer?.cancel();
    _comboTimer?.cancel();
    _breathTimer?.cancel();
    _sparkTimer?.cancel();
    _focusTimer?.cancel();
    _orb.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orbAreaHeight = _showTools ? 145.0 : double.infinity;

    return Material(
      color: Colors.transparent,
      child: Column(
        children: [
          SizedBox(
            height: _showTools ? 150 : null,
            child: _showTools
                ? _buildOrbStage(130)
                : Expanded(child: _buildOrbStage(null)),
          ),
          if (_showTools)
            Expanded(
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(4, 2, 4, 4),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xF00C0C0F),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFF26262F)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (_batteryPct != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF17171D),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: const Color(0xFF2B2B36),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _charging
                                        ? Icons.bolt_rounded
                                        : Icons.battery_std_rounded,
                                    size: 12,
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
                          const Spacer(),
                          Text(
                            'Récord: $_bestScore',
                            style: const TextStyle(
                              color: Color(0xFF8E8E98),
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _actionTile(
                            icon: Icons.auto_awesome_rounded,
                            label: _gameActive ? 'Parar' : 'Chispas',
                            onTap: _toggleGame,
                            active: _gameActive,
                          ),
                          _actionTile(
                            icon: Icons.air_rounded,
                            label: _breathing ? 'Parar' : 'Respirar',
                            onTap: _toggleBreathing,
                            active: _breathing,
                          ),
                          _actionTile(
                            icon: Icons.help_outline_rounded,
                            label: 'Oráculo',
                            onTap: _askOracle,
                          ),
                          _actionTile(
                            icon: Icons.casino_rounded,
                            label: 'Dado',
                            onTap: _rollDice,
                          ),
                          _actionTile(
                            icon: Icons.sentiment_satisfied_alt_rounded,
                            label: 'Ánimo',
                            onTap: _randomTrick,
                          ),
                          _actionTile(
                            icon: Icons.timer_outlined,
                            label: _focusSeconds > 0
                                ? _formatTimer(_focusSeconds)
                                : '5 min',
                            onTap: _toggleFocusTimer,
                            active: _focusSeconds > 0,
                          ),
                          _actionTile(
                            icon: _muted
                                ? Icons.chat_bubble_outline_rounded
                                : Icons.chat_bubble_rounded,
                            label: _muted ? 'Silencio' : 'Frases',
                            onTap: () {
                              setState(() => _muted = !_muted);
                              if (!_muted) {
                                _say('Frases activas', force: true, seconds: 2);
                              }
                            },
                            active: !_muted,
                          ),
                          _actionTile(
                            icon: Icons.sync_rounded,
                            label: 'Look',
                            onTap: () async {
                              await _forceSyncStyle();
                              _orb.play('wink');
                              _say('Estilo recargado', force: true, seconds: 2);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOrbStage(double? fixedSize) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) {
              final s = fixedSize ??
                  math.min(box.maxWidth, box.maxHeight) * 0.84;
              return Stack(
                children: [
                  Center(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _onOrbTap,
                      onDoubleTap: () => _setToolsOpen(!_showTools),
                      onLongPress: _onOrbLongPress,
                      child: AnimatedScale(
                        scale: _breathing
                            ? (_breathStep == 2 ? 0.88 : 1.08)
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
            left: 4,
            right: 34,
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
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
        if (_focusSeconds > 0 && !_showTools)
          Positioned(
            bottom: 4,
            left: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xE00C0C0F),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: const Color(0xFF2B2B36)),
              ),
              child: Text(
                _formatTimer(_focusSeconds),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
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
                  child: const Icon(
                    Icons.close,
                    color: Colors.white70,
                    size: 15,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              GestureDetector(
                onTap: () => _setToolsOpen(!_showTools),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: _showTools ? Colors.white : const Color(0xCC141417),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFF2E2E38)),
                  ),
                  child: Icon(
                    _showTools
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.apps_rounded,
                    color: _showTools ? Colors.black : Colors.white70,
                    size: 15,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
