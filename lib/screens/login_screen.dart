
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../widgets/orb_controller.dart';
import '../widgets/orb_widget.dart';

class LoginScreen extends StatefulWidget {
  final VoidCallback onAuthenticated;

  const LoginScreen({super.key, required this.onAuthenticated});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with TickerProviderStateMixin {
  static const _orbitViolet = Color(0xFF7C6BFF);
  static const _orbitCyan = Color(0xFF22D3EE);
  static const _orbitMagenta = Color(0xFFC084FC);

  final OrbController _orb = OrbController();

  late final AnimationController _galaxyController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 26),
  )..repeat();

  late final AnimationController _ringController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  )..repeat();

  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat(reverse: true);

  bool _isLoading = false;

  @override
  void dispose() {
    _galaxyController.dispose();
    _ringController.dispose();
    _pulseController.dispose();
    _orb.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    _orb.play('think', ms: 15000);

    try {
      await AuthService.signInWithGoogle();
      if (!mounted) return;
      _orb.play('happy', ms: 1200);
      widget.onAuthenticated();
    } catch (e) {
      if (!mounted) return;
      _orb.play('sad', ms: 1800);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: const Color(0xFF1E1F38),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF04050C),
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([_galaxyController, _pulseController]),
              builder: (context, _) {
                final t = _galaxyController.value * 2 * math.pi;
                final p = _pulseController.value;
                return CustomPaint(
                  painter: _GalaxyBackgroundPainter(
                    phase: t,
                    pulse: p,
                    violet: _orbitViolet,
                    cyan: _orbitCyan,
                    magenta: _orbitMagenta,
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxWidth: 390),
                  padding: const EdgeInsets.all(1.4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        _orbitViolet.withOpacity(0.68),
                        _orbitCyan.withOpacity(0.42),
                        _orbitMagenta.withOpacity(0.46),
                        _orbitViolet.withOpacity(0.22),
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _orbitViolet.withOpacity(0.24),
                        blurRadius: 42,
                        spreadRadius: 2,
                        offset: const Offset(0, 14),
                      ),
                      BoxShadow(
                        color: _orbitCyan.withOpacity(0.12),
                        blurRadius: 30,
                        offset: const Offset(0, -6),
                      ),
                    ],
                  ),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(28, 36, 28, 32),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(31),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          const Color(0xFF101228).withOpacity(0.86),
                          const Color(0xFF0A0B18).withOpacity(0.92),
                          const Color(0xFF0E0922).withOpacity(0.90),
                        ],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: () => _orb.play('happy', ms: 1200),
                          child: SizedBox(
                            width: 148,
                            height: 148,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                AnimatedBuilder(
                                  animation: _pulseController,
                                  builder: (context, _) {
                                    final glow = 0.22 + (_pulseController.value * 0.16);
                                    return Container(
                                      width: 122,
                                      height: 122,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: RadialGradient(
                                          colors: [
                                            _orbitViolet.withOpacity(glow),
                                            _orbitCyan.withOpacity(glow * 0.55),
                                            Colors.transparent,
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                AnimatedBuilder(
                                  animation: _ringController,
                                  builder: (context, _) {
                                    return CustomPaint(
                                      size: const Size(146, 146),
                                      painter: _OrbitalHaloPainter(
                                        progress: _ringController.value,
                                        cyan: _orbitCyan,
                                        violet: _orbitViolet,
                                        magenta: _orbitMagenta,
                                      ),
                                    );
                                  },
                                ),
                                RepaintBoundary(
                                  child: OrbWidget(
                                    size: 92,
                                    controller: _orb,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: _orbitViolet.withOpacity(0.14),
                            border: Border.all(
                              color: _orbitCyan.withOpacity(0.30),
                              width: 1,
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 13,
                                color: _orbitCyan,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'ASISTENTE INTELIGENTE',
                                style: TextStyle(
                                  color: Color(0xFFD6DCFF),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Colors.white,
                              Color(0xFFD0C7FF),
                              _orbitCyan,
                            ],
                          ).createShader(bounds),
                          child: const Text(
                            'Bienvenido a Orbit',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 27,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Conecta tu cuenta de Google para sincronizar tus conversaciones y usar Orbit en todo tu dispositivo.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: const Color(0xFFC4C9E6).withOpacity(0.76),
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 30),
                        Container(
                          width: double.infinity,
                          height: 54,
                          padding: const EdgeInsets.all(1.2),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            gradient: LinearGradient(
                              colors: [
                                _orbitViolet.withOpacity(0.70),
                                _orbitCyan.withOpacity(0.60),
                                _orbitMagenta.withOpacity(0.55),
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: _orbitViolet.withOpacity(0.28),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Material(
                            color: const Color(0xFF151830),
                            borderRadius: BorderRadius.circular(17),
                            child: InkWell(
                              onTap: _isLoading ? null : _handleGoogleSignIn,
                              borderRadius: BorderRadius.circular(17),
                              splashColor: _orbitCyan.withOpacity(0.18),
                              highlightColor: _orbitViolet.withOpacity(0.14),
                              child: Center(
                                child: _isLoading
                                    ? const SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                            _orbitCyan,
                                          ),
                                        ),
                                      )
                                    : const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          CustomPaint(
                                            size: Size(20, 20),
                                            painter: _GoogleLogoPainter(),
                                          ),
                                          SizedBox(width: 12),
                                          Text(
                                            'Continuar con Google',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w600,
                                              letterSpacing: -0.1,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 13,
                              color: Colors.white.withOpacity(0.40),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Acceso seguro con Google',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.44),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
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
    );
  }
}

class _GalaxyBackgroundPainter extends CustomPainter {
  final double phase;
  final double pulse;
  final Color violet;
  final Color cyan;
  final Color magenta;

  const _GalaxyBackgroundPainter({
    required this.phase,
    required this.pulse,
    required this.violet,
    required this.cyan,
    required this.magenta,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    final basePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF03040A),
          Color(0xFF080A1C),
          Color(0xFF100826),
          Color(0xFF050712),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    _drawNebula(
      canvas,
      Offset(
        size.width * (0.20 + 0.08 * math.cos(phase)),
        size.height * (0.18 + 0.06 * math.sin(phase)),
      ),
      size.width * (0.68 + 0.06 * pulse),
      violet.withOpacity(0.24),
    );

    _drawNebula(
      canvas,
      Offset(
        size.width * (0.84 + 0.07 * math.sin(phase + 1.2)),
        size.height * (0.30 + 0.08 * math.cos(phase * 0.8)),
      ),
      size.width * (0.60 + 0.05 * (1 - pulse)),
      cyan.withOpacity(0.18),
    );

    _drawNebula(
      canvas,
      Offset(
        size.width * (0.50 + 0.10 * math.cos(phase + 2.4)),
        size.height * (0.86 + 0.05 * math.sin(phase * 1.1)),
      ),
      size.width * (0.76 + 0.05 * pulse),
      magenta.withOpacity(0.18),
    );

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withOpacity(0.04);
    final center = Offset(size.width * 0.5, size.height * 0.45);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.32 + math.sin(phase) * 0.04);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: size.width * 1.32,
        height: size.width * 0.46,
      ),
      ringPaint,
    );
    canvas.restore();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(0.45 + math.cos(phase) * 0.03);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: size.width * 1.56,
        height: size.width * 0.58,
      ),
      ringPaint..color = cyan.withOpacity(0.045),
    );
    canvas.restore();

    final random = math.Random(42);
    final starPaint = Paint();
    for (int i = 0; i < 120; i++) {
      final baseX = random.nextDouble();
      final baseY = random.nextDouble();
      final speed = 0.008 + random.nextDouble() * 0.025;
      final twinkleOffset = random.nextDouble() * 2 * math.pi;
      final radius = 0.45 + random.nextDouble() * 1.45;
      final tier = i % 3;

      final dx = ((baseX + (phase / (2 * math.pi)) * speed) % 1.0) * size.width;
      final dy =
          ((baseY - (phase / (2 * math.pi)) * (speed * 0.5)) % 1.0) * size.height;

      final twinkle = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * 3 + twinkleOffset));
      final color = tier == 0
          ? Colors.white
          : (tier == 1 ? const Color(0xFFB8E9FF) : const Color(0xFFE0C8FF));

      starPaint.color = color.withOpacity((0.18 + 0.68 * twinkle).clamp(0.0, 1.0));
      canvas.drawCircle(Offset(dx, dy), radius, starPaint);

      if (radius > 1.55) {
        starPaint.color = color.withOpacity(0.16 * twinkle);
        canvas.drawCircle(Offset(dx, dy), radius * 2.8, starPaint);
      }
    }

    final shootProgress = (phase / (2 * math.pi)) * 2.0;
    if (shootProgress < 0.35) {
      final p = shootProgress / 0.35;
      final sx = size.width * (0.12 + 0.72 * p);
      final sy = size.height * (0.10 + 0.24 * p);
      final tail = Offset(sx - 68, sy - 22);
      final alpha = math.sin(p * math.pi) * 0.65;
      final shootPaint = Paint()
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            cyan.withOpacity(alpha * 0.6),
            Colors.white.withOpacity(alpha),
          ],
        ).createShader(Rect.fromPoints(tail, Offset(sx, sy)));
      canvas.drawLine(tail, Offset(sx, sy), shootPaint);
    }
  }

  void _drawNebula(Canvas canvas, Offset center, double radius, Color color) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color,
          color.withOpacity(color.opacity * 0.38),
          Colors.transparent,
        ],
      ).createShader(rect);
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _GalaxyBackgroundPainter oldDelegate) {
    return oldDelegate.phase != phase || oldDelegate.pulse != pulse;
  }
}

class _OrbitalHaloPainter extends CustomPainter {
  final double progress;
  final Color cyan;
  final Color violet;
  final Color magenta;

  const _OrbitalHaloPainter({
    required this.progress,
    required this.cyan,
    required this.violet,
    required this.magenta,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final angle = progress * 2 * math.pi;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.34);
    final rect1 = Rect.fromCenter(center: Offset.zero, width: 136, height: 56);
    final paint1 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..shader = SweepGradient(
        colors: [
          cyan.withOpacity(0.85),
          violet.withOpacity(0.22),
          magenta.withOpacity(0.75),
          cyan.withOpacity(0.85),
        ],
        transform: GradientRotation(angle),
      ).createShader(rect1);
    canvas.drawOval(rect1, paint1);

    final px1 = (rect1.width / 2) * math.cos(angle);
    final py1 = (rect1.height / 2) * math.sin(angle);
    canvas.drawCircle(Offset(px1, py1), 3.4, Paint()..color = cyan);
    canvas.drawCircle(
      Offset(px1, py1),
      7.0,
      Paint()..color = cyan.withOpacity(0.26),
    );
    canvas.restore();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(0.58);
    final rect2 = Rect.fromCenter(center: Offset.zero, width: 124, height: 42);
    final paint2 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = violet.withOpacity(0.36);
    canvas.drawOval(rect2, paint2);

    final px2 = (rect2.width / 2) * math.cos(-angle + 1.8);
    final py2 = (rect2.height / 2) * math.sin(-angle + 1.8);
    canvas.drawCircle(Offset(px2, py2), 2.5, Paint()..color = magenta);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrbitalHaloPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Offset center = Offset(w / 2, h / 2);
    final double strokeWidth = w * 0.2;
    final Rect rect = Rect.fromCircle(
      center: center,
      radius: (w - strokeWidth) / 2,
    );

    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.15, 1.35, false, paint);

    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, 1.2, 1.15, false, paint);

    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, 2.35, 1.1, false, paint);

    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, 3.45, 2.05, false, paint);

    final Paint barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;
    canvas.drawLine(
      Offset(w * 0.5, h * 0.5),
      Offset(w * 0.96, h * 0.5),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
