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
  static const _cardBg = Color(0xFF0F0F12);
  static const _border = Color(0xFF26262C);
  static const _muted = Color(0xFF8A8A96);

  final OrbController _orb = OrbController();

  late final AnimationController _galaxyController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 30),
  )..repeat();

  late final AnimationController _ringController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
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
          backgroundColor: const Color(0xFF1F1F24),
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
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([_galaxyController, _pulseController]),
              builder: (context, _) {
                final t = _galaxyController.value * 2 * math.pi;
                final p = _pulseController.value;
                return CustomPaint(
                  painter: _MonoGalaxyPainter(
                    phase: t,
                    pulse: p,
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
                  constraints: const BoxConstraints(maxWidth: 380),
                  padding: const EdgeInsets.fromLTRB(28, 38, 28, 32),
                  decoration: BoxDecoration(
                    color: _cardBg.withOpacity(0.92),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: Colors.white.withOpacity(0.09),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.70),
                        blurRadius: 36,
                        offset: const Offset(0, 18),
                      ),
                    ],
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
                                  final glow = 0.06 + (_pulseController.value * 0.07);
                                  return Container(
                                    width: 120,
                                    height: 120,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: RadialGradient(
                                        colors: [
                                          Colors.white.withOpacity(glow),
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
                                    painter: _MonoHaloPainter(
                                      progress: _ringController.value,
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
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: const Color(0xFF18181D),
                          border: Border.all(color: _border),
                        ),
                        child: const Text(
                          'ASISTENTE PERSONAL',
                          style: TextStyle(
                            color: _muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.3,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Bienvenido a Orbit',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Inicia sesión con Google para sincronizar tus chats y usar Orbit en tu dispositivo.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _muted,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            onTap: _isLoading ? null : _handleGoogleSignIn,
                            borderRadius: BorderRadius.circular(16),
                            child: Center(
                              child: _isLoading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.black,
                                      ),
                                    )
                                  : const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CustomPaint(
                                          size: Size(19, 19),
                                          painter: _GoogleLogoPainter(),
                                        ),
                                        SizedBox(width: 11),
                                        Text(
                                          'Continuar con Google',
                                          style: TextStyle(
                                            color: Colors.black,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 13,
                            color: Colors.white.withOpacity(0.32),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Acceso seguro con Google',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.36),
                              fontSize: 11.5,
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
        ],
      ),
    );
  }
}

class _MonoGalaxyPainter extends CustomPainter {
  final double phase;
  final double pulse;

  const _MonoGalaxyPainter({
    required this.phase,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    final basePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF000000),
          Color(0xFF07070A),
          Color(0xFF0E0E13),
          Color(0xFF040406),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    _drawGlow(
      canvas,
      Offset(
        size.width * (0.28 + 0.06 * math.cos(phase)),
        size.height * (0.22 + 0.04 * math.sin(phase)),
      ),
      size.width * (0.65 + 0.05 * pulse),
      0.06,
    );

    _drawGlow(
      canvas,
      Offset(
        size.width * (0.72 + 0.06 * math.sin(phase)),
        size.height * (0.78 + 0.04 * math.cos(phase)),
      ),
      size.width * (0.60 + 0.04 * (1 - pulse)),
      0.05,
    );

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withOpacity(0.04);

    final center = Offset(size.width * 0.5, size.height * 0.46);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.32 + math.sin(phase) * 0.03);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: size.width * 1.28,
        height: size.width * 0.44,
      ),
      ringPaint,
    );
    canvas.restore();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(0.48 + math.cos(phase) * 0.03);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: size.width * 1.52,
        height: size.width * 0.56,
      ),
      ringPaint..color = Colors.white.withOpacity(0.025),
    );
    canvas.restore();

    final random = math.Random(42);
    final starPaint = Paint();
    for (int i = 0; i < 110; i++) {
      final baseX = random.nextDouble();
      final baseY = random.nextDouble();
      final speed = 0.006 + random.nextDouble() * 0.020;
      final twinkleOffset = random.nextDouble() * 2 * math.pi;
      final radius = 0.45 + random.nextDouble() * 1.25;

      final dx = ((baseX + (phase / (2 * math.pi)) * speed) % 1.0) * size.width;
      final dy =
          ((baseY - (phase / (2 * math.pi)) * (speed * 0.45)) % 1.0) * size.height;

      final twinkle = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * 3 + twinkleOffset));
      starPaint.color =
          Colors.white.withOpacity((0.10 + 0.48 * twinkle).clamp(0.0, 1.0));
      canvas.drawCircle(Offset(dx, dy), radius, starPaint);
    }

    final shootProgress = (phase / (2 * math.pi)) * 2.0;
    if (shootProgress < 0.30) {
      final p = shootProgress / 0.30;
      final sx = size.width * (0.14 + 0.70 * p);
      final sy = size.height * (0.12 + 0.22 * p);
      final tail = Offset(sx - 60, sy - 19);
      final alpha = math.sin(p * math.pi) * 0.35;
      final shootPaint = Paint()
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            Colors.white.withOpacity(alpha),
          ],
        ).createShader(Rect.fromPoints(tail, Offset(sx, sy)));
      canvas.drawLine(tail, Offset(sx, sy), shootPaint);
    }
  }

  void _drawGlow(Canvas canvas, Offset center, double radius, double alpha) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withOpacity(alpha),
          Colors.transparent,
        ],
      ).createShader(rect);
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _MonoGalaxyPainter oldDelegate) {
    return oldDelegate.phase != phase || oldDelegate.pulse != pulse;
  }
}

class _MonoHaloPainter extends CustomPainter {
  final double progress;

  const _MonoHaloPainter({
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final angle = progress * 2 * math.pi;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.34);
    final rect1 = Rect.fromCenter(center: Offset.zero, width: 136, height: 54);
    final paint1 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = Colors.white.withOpacity(0.18);
    canvas.drawOval(rect1, paint1);

    final px1 = (rect1.width / 2) * math.cos(angle);
    final py1 = (rect1.height / 2) * math.sin(angle);
    canvas.drawCircle(
      Offset(px1, py1),
      2.8,
      Paint()..color = Colors.white.withOpacity(0.88),
    );
    canvas.restore();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(0.58);
    final rect2 = Rect.fromCenter(center: Offset.zero, width: 122, height: 40);
    final paint2 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withOpacity(0.09);
    canvas.drawOval(rect2, paint2);

    final px2 = (rect2.width / 2) * math.cos(-angle + 1.8);
    final py2 = (rect2.height / 2) * math.sin(-angle + 1.8);
    canvas.drawCircle(
      Offset(px2, py2),
      2.0,
      Paint()..color = Colors.white.withOpacity(0.48),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MonoHaloPainter oldDelegate) {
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
