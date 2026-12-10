import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'orb_controller.dart';

class OrbWidget extends StatefulWidget {
  final double size;
  final OrbController? controller;
  final bool interactive;
  const OrbWidget({super.key, this.size = 160, this.controller, this.interactive = true});

  @override
  State<OrbWidget> createState() => _OrbWidgetState();
}

class _OrbWidgetState extends State<OrbWidget> with SingleTickerProviderStateMixin {
  late OrbController _c;
  late bool _own;
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _own = widget.controller == null;
    _c = widget.controller ?? OrbController();
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration d) {
    final dt = (d - _last).inMicroseconds / 1000000.0;
    _last = d;
    _c.tick(dt);
  }

  @override
  void didUpdateWidget(covariant OrbWidget old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      if (_own) _c.dispose();
      _own = widget.controller == null;
      _c = widget.controller ?? OrbController();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    if (_own) _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.interactive ? _c.poke : null,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(painter: _OrbPainter(_c)),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  final OrbController c;
  _OrbPainter(this.c) : super(repaint: c);

  static Color _t(Color base, double tint) =>
      Color.lerp(base, const Color(0xFFFF5A5A), tint * 0.6)!;

  static Path _heart(double cx, double cy, double s) {
    final p = Path();
    p.moveTo(cx, cy + s * 0.35);
    p.cubicTo(cx - s * 0.65, cy - s * 0.05, cx - s * 0.45, cy - s * 0.5, cx, cy - s * 0.18);
    p.cubicTo(cx + s * 0.45, cy - s * 0.5, cx + s * 0.65, cy - s * 0.05, cx, cy + s * 0.35);
    p.close();
    return p;
  }

  void _eye(Canvas canvas, double w, OrbFace f, double s, double open, Color eyeColor, Paint black) {
    final ew = f.ew * w;
    final eh = math.max(f.eh * w * open, w * 0.016);
    final cx = s * f.sp * w + f.lx * w;
    final cy = (f.ey + f.ly) * w;
    final heart = f.heart.clamp(0.0, 1.0).toDouble();
    if (heart < 0.99) {
      final rect = Rect.fromCenter(center: Offset(cx, cy), width: ew, height: eh);
      final path = Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(ew / 2)));
      canvas.drawPath(path, Paint()..color = eyeColor.withAlpha(((1 - heart) * 255).round()));
      canvas.save();
      canvas.clipPath(path);
      final pad = w * 0.02;
      final top = cy - eh / 2;
      if (f.lid > 0.005) {
        canvas.drawRect(Rect.fromLTRB(cx - ew, top - pad, cx + ew, top + f.lid * eh), black);
      }
      if (f.brow.abs() > 0.005) {
        final inner = cx - s * (ew / 2 + pad);
        final outer = cx + s * (ew / 2 + pad);
        final yi = top + math.max(f.brow, 0.0) * 0.6 * eh;
        final yo = top + math.max(-f.brow, 0.0) * 0.6 * eh;
        final p = Path()
          ..moveTo(outer, top - pad)
          ..lineTo(inner, top - pad)
          ..lineTo(inner, yi)
          ..lineTo(outer, yo)
          ..close();
        canvas.drawPath(p, black);
      }
      if (f.smile > 0.005) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx, cy + eh * (1.35 - 0.95 * f.smile)),
            width: ew * 1.5,
            height: eh * 1.3,
          ),
          black,
        );
      }
      canvas.restore();
    }
    if (heart > 0.01) {
      canvas.drawPath(
        _heart(cx, cy, f.eh * w * 1.2),
        Paint()..color = Color.fromRGBO(255, 120, 170, heart),
      );
    }
  }

  void _zzz(Canvas canvas, Size size, double w, OrbFace f) {
    for (var i = 0; i < 3; i++) {
      final phase = (c.time * 0.4 + i / 3) % 1.0;
      final a = (math.sin(phase * math.pi) * f.zz * 220).round().clamp(0, 255);
      final tp = TextPainter(
        text: TextSpan(
          text: 'z',
          style: TextStyle(
            color: Colors.white.withAlpha(a),
            fontSize: w * (0.08 + 0.04 * i),
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(size.width / 2 + w * 0.3 + phase * w * 0.14, size.height / 2 - w * 0.28 - phase * w * 0.3),
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final f = c.face;
    final w = size.width * 0.84;
    final tint = f.tint.clamp(0.0, 1.0).toDouble();
    final black = Paint()..color = const Color(0xFF000000);
    final eyeColor = Color.lerp(Colors.white, const Color(0xFFFF8A7A), tint * 0.8)!;

    canvas.save();
    canvas.translate(size.width / 2 + c.shakeX * w, size.height / 2 + c.offsetY * w);
    canvas.rotate(f.tilt);
    canvas.scale(c.scaleX, c.scaleY);

    final body = Rect.fromCenter(center: Offset.zero, width: w, height: w * 0.92);
    canvas.drawOval(
      body,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.45),
          radius: 1.05,
          colors: [
            _t(Colors.white, tint),
            _t(Colors.white, tint),
            _t(const Color(0xFFE8E8EC), tint),
            _t(const Color(0xFFC4C4CC), tint),
          ],
          stops: const [0.0, 0.5, 0.82, 1.0],
        ).createShader(body),
    );

    canvas.drawRRect(
      RRect.fromRectXY(
        Rect.fromCenter(center: Offset(0, w * 0.012), width: w * 0.74, height: w * 0.45),
        w * 0.27,
        w * 0.225,
      ),
      black,
    );

    _eye(canvas, w, f, -1, f.cl * c.blink, eyeColor, black);
    _eye(canvas, w, f, 1, f.cr * c.blink, eyeColor, black);

    canvas.restore();

    if (f.zz > 0.02) _zzz(canvas, size, w, f);
  }

  @override
  bool shouldRepaint(covariant _OrbPainter old) => old.c != c;
}
