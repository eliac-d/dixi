import 'package:flutter/material.dart';

class OrbWidget extends StatefulWidget {
  final double size;
  const OrbWidget({super.key, this.size = 160});

  @override
  State<OrbWidget> createState() => _OrbWidgetState();
}

class _OrbWidgetState extends State<OrbWidget> with SingleTickerProviderStateMixin {
  late AnimationController _breathController;
  late Animation<double> _scaleAnimation;
  late AnimationController _blinkController;
  late Animation<double> _blinkAnimation;

  @override
  void initState() {
    super.initState();
    _breathController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.03).animate(
      CurvedAnimation(parent: _breathController, curve: Curves.easeInOut),
    );

    _blinkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );

    _blinkAnimation = Tween<double>(begin: 1.0, end: 0.1).animate(
      CurvedAnimation(parent: _blinkController, curve: Curves.easeInOut),
    );

    _startBlinking();
  }

  void _startBlinking() async {
    while (mounted) {
      await Future.delayed(const Duration(seconds: 4));
      if (!mounted) return;
      await _blinkController.forward();
      await _blinkController.reverse();
    }
  }

  @override
  void dispose() {
    _breathController.dispose();
    _blinkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_scaleAnimation, _blinkAnimation]),
      builder: (context, child) {
        return Transform.scale(
          scale: _scaleAnimation.value,
          child: CustomPaint(
            size: Size(widget.size, widget.size * 1.1),
            painter: OrbPainter(blinkValue: _blinkAnimation.value),
          ),
        );
      },
    );
  }
}

class OrbPainter extends CustomPainter {
  final double blinkValue;
  OrbPainter({required this.blinkValue});

  @override
  void paint(Canvas canvas, Size size) {
    final paintWhite = Paint()..color = Colors.white;
    final paintBlack = Paint()..color = Colors.black;
    final paintEye = Paint()..color = Colors.white;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    canvas.drawCircle(center, radius, paintWhite);

    final visorRect = Rect.fromCenter(
      center: Offset(center.dx, center.dy + radius * 0.05),
      width: radius * 1.3,
      height: radius * 0.85,
    );
    canvas.drawOval(visorRect, paintBlack);

    final eyeWidth = radius * 0.15;
    final eyeHeight = radius * 0.35 * blinkValue;
    final eyeOffset = radius * 0.35;

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx - eyeOffset, center.dy + radius * 0.05),
        width: eyeWidth,
        height: eyeHeight,
      ),
      paintEye,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx + eyeOffset, center.dy + radius * 0.05),
        width: eyeWidth,
        height: eyeHeight,
      ),
      paintEye,
    );
  }

  @override
  bool shouldRepaint(covariant OrbPainter oldDelegate) => oldDelegate.blinkValue != blinkValue;
}