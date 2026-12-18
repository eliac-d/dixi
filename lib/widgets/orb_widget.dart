import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
  Size _screen = const Size(360, 800);

  @override
  void initState() {
    super.initState();
    _own = widget.controller == null;
    _c = widget.controller ?? OrbController();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _screen = MediaQuery.sizeOf(context);
  }

  void _onTick(Duration d) {
    final dt = (d - _last).inMicroseconds / 1000000.0;
    _last = d;
    final ro = context.findRenderObject();
    if (ro is RenderBox && ro.attached && ro.hasSize) {
      _c.center = ro.localToGlobal(ro.size.center(Offset.zero));
    }
    _c.screen = _screen;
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

  static Color _hex(dynamic v, Color fallback, double alphaScale) {
    Color base = fallback;
    if (v is String) {
      final clean = v.trim().replaceAll('#', '');
      if (clean.length == 6) {
        final parsed = int.tryParse('FF$clean', radix: 16);
        if (parsed != null) base = Color(parsed);
      } else if (clean.length == 8) {
        final parsed = int.tryParse(clean, radix: 16);
        if (parsed != null) base = Color(parsed);
      }
    }
    return base.withOpacity((base.opacity * alphaScale).clamp(0.0, 1.0));
  }

  static Color _t(Color base, Color anger, double tint) =>
      Color.lerp(base, anger, tint * 0.6)!;

  static Path _heart(double cx, double cy, double s) {
    final p = Path();
    p.moveTo(cx, cy + s * 0.35);
    p.cubicTo(cx - s * 0.65, cy - s * 0.05, cx - s * 0.45, cy - s * 0.5, cx, cy - s * 0.18);
    p.cubicTo(cx + s * 0.45, cy - s * 0.5, cx + s * 0.65, cy - s * 0.05, cx, cy + s * 0.35);
    p.close();
    return p;
  }

  static Path _diamond(double x, double y, double r) => Path()
    ..moveTo(x, y - r)
    ..lineTo(x + r, y)
    ..lineTo(x, y + r)
    ..lineTo(x - r, y)
    ..close();

  static Path _triangle(double x, double y, double r) => Path()
    ..moveTo(x, y - r)
    ..lineTo(x + r, y + r * 0.8)
    ..lineTo(x - r, y + r * 0.8)
    ..close();

  static Path _drop(double x, double y, double r) => Path()
    ..moveTo(x, y - r * 2.2)
    ..cubicTo(x + r * 0.2, y - r * 1.2, x + r, y - r * 0.5, x + r, y + r * 0.3)
    ..arcToPoint(Offset(x - r, y + r * 0.3), radius: Radius.circular(r), clockwise: true)
    ..cubicTo(x - r, y - r * 0.5, x - r * 0.2, y - r * 1.2, x, y - r * 2.2)
    ..close();

  static Path _star(double x, double y, double r) => Path()
    ..moveTo(x, y - r)
    ..quadraticBezierTo(x, y, x + r, y)
    ..quadraticBezierTo(x, y, x, y + r)
    ..quadraticBezierTo(x, y, x - r, y)
    ..quadraticBezierTo(x, y, x, y - r)
    ..close();

  void _glyph(Canvas canvas, String text, Offset pos, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w800),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
  }

  void _drawAccessories(Canvas canvas, String layer, double w, double ox, double oy) {
    final list = c.style.accessories;
    if (list.isEmpty) return;
    for (final raw in list) {
      if (raw is! Map) continue;
      if ((raw['layer'] ?? 'visor').toString() != layer) continue;
      final follow = raw['followGaze'] == true;
      final anim = (raw['anim'] ?? '').toString();
      final alpha = (raw['alpha'] as num?)?.toDouble() ?? 1.0;
      final rot = (raw['rot'] as num?)?.toDouble() ?? 0.0;
      final floatY = anim == 'float' ? math.sin(c.time * 2.5) * w * 0.018 : 0.0;
      final pulse = anim == 'pulse' ? (1.0 + 0.14 * math.sin(c.time * 4.0)) : 1.0;
      final type = (raw['type'] ?? '').toString();

      canvas.save();
      canvas.translate(follow ? ox : 0.0, (follow ? oy : 0.0) + floatY);
      if (rot != 0.0) canvas.rotate(rot);

      final fillRaw = raw['fill'];
      final strokeRaw = raw['stroke'];
      final sw = ((raw['sw'] as num?)?.toDouble() ?? 0.02) * w;

      final fillPaint = fillRaw != null
          ? (Paint()
            ..isAntiAlias = true
            ..color = _hex(fillRaw, Colors.white, alpha))
          : null;
      final strokePaint = strokeRaw != null
          ? (Paint()
            ..isAntiAlias = true
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = sw
            ..color = _hex(strokeRaw, Colors.white, alpha))
          : null;

      if (type == 'circle') {
        final cx = ((raw['cx'] as num?)?.toDouble() ?? 0.0) * w;
        final cy = ((raw['cy'] as num?)?.toDouble() ?? 0.0) * w;
        final r = ((raw['r'] as num?)?.toDouble() ?? 0.05) * w * pulse;
        if (fillPaint != null) canvas.drawCircle(Offset(cx, cy), r, fillPaint);
        if (strokePaint != null) canvas.drawCircle(Offset(cx, cy), r, strokePaint);
      } else if (type == 'ellipse') {
        final cx = ((raw['cx'] as num?)?.toDouble() ?? 0.0) * w;
        final cy = ((raw['cy'] as num?)?.toDouble() ?? 0.0) * w;
        final rx = ((raw['rx'] as num?)?.toDouble() ?? 0.1) * w;
        final ry = ((raw['ry'] as num?)?.toDouble() ?? 0.05) * w;
        final rect = Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2);
        if (fillPaint != null) canvas.drawOval(rect, fillPaint);
        if (strokePaint != null) canvas.drawOval(rect, strokePaint);
      } else if (type == 'roundRect') {
        final x = ((raw['x'] as num?)?.toDouble() ?? 0.0) * w;
        final y = ((raw['y'] as num?)?.toDouble() ?? 0.0) * w;
        final rw = ((raw['w'] as num?)?.toDouble() ?? 0.2) * w;
        final rh = ((raw['h'] as num?)?.toDouble() ?? 0.1) * w;
        final rr = ((raw['r'] as num?)?.toDouble() ?? 0.03) * w;
        final rrect = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, rw, rh), Radius.circular(rr));
        if (fillPaint != null) canvas.drawRRect(rrect, fillPaint);
        if (strokePaint != null) canvas.drawRRect(rrect, strokePaint);
      } else if (type == 'line' && strokePaint != null) {
        final x1 = ((raw['x1'] as num?)?.toDouble() ?? 0.0) * w;
        final y1 = ((raw['y1'] as num?)?.toDouble() ?? 0.0) * w;
        final x2 = ((raw['x2'] as num?)?.toDouble() ?? 0.0) * w;
        final y2 = ((raw['y2'] as num?)?.toDouble() ?? 0.0) * w;
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), strokePaint);
      } else if (type == 'arc') {
        final cx = ((raw['cx'] as num?)?.toDouble() ?? 0.0) * w;
        final cy = ((raw['cy'] as num?)?.toDouble() ?? 0.0) * w;
        final r = ((raw['r'] as num?)?.toDouble() ?? 0.2) * w;
        final start = (raw['startAngle'] as num?)?.toDouble() ?? math.pi;
        final end = (raw['endAngle'] as num?)?.toDouble() ?? math.pi * 2;
        final rect = Rect.fromCircle(center: Offset(cx, cy), radius: r);
        if (fillPaint != null) canvas.drawArc(rect, start, end - start, true, fillPaint);
        if (strokePaint != null) canvas.drawArc(rect, start, end - start, false, strokePaint);
      } else if (type == 'poly' && raw['pts'] is List) {
        final pts = raw['pts'] as List;
        if (pts.isNotEmpty) {
          final p = Path();
          for (var i = 0; i < pts.length; i++) {
            final pair = pts[i] as List;
            final px = (pair[0] as num).toDouble() * w;
            final py = (pair[1] as num).toDouble() * w;
            if (i == 0) {
              p.moveTo(px, py);
            } else {
              p.lineTo(px, py);
            }
          }
          p.close();
          if (fillPaint != null) canvas.drawPath(p, fillPaint);
          if (strokePaint != null) canvas.drawPath(p, strokePaint);
        }
      } else if (type == 'orbitDot' && fillPaint != null) {
        final rx = ((raw['rx'] as num?)?.toDouble() ?? 0.65) * w;
        final ry = ((raw['ry'] as num?)?.toDouble() ?? 0.2) * w;
        final r = ((raw['r'] as num?)?.toDouble() ?? 0.03) * w;
        final speed = (raw['speed'] as num?)?.toDouble() ?? 1.0;
        final offset = (raw['offset'] as num?)?.toDouble() ?? 0.0;
        final ang = c.time * speed + offset;
        canvas.drawCircle(Offset(math.cos(ang) * rx, math.sin(ang) * ry), r, fillPaint);
      }

      canvas.restore();
    }
  }

  void _eye(
    Canvas canvas,
    double w,
    OrbFace f,
    double s,
    double open,
    Color eyeColor,
    double ox,
    double oy,
  ) {
    final ew = f.ew * w * (1 + c.notice * 0.08);
    final eh = math.max(f.eh * w * open * (1 + c.notice * 0.12), w * 0.018);
    final cx = ox + s * f.sp * w + f.lx * w;
    final cy = oy + (f.ey + f.ly) * w;
    final heart = f.heart.clamp(0.0, 1.0).toDouble();
    final smile = f.smile.clamp(0.0, 1.0).toDouble();
    final shape = c.style.shape.eyeShape;

    if (heart < 0.99) {
      final alpha = ((1 - heart) * 255).round();
      if (smile > 0.35) {
        final arcW = ew * 1.25;
        final arcH = eh * 0.55;
        final arcRect = Rect.fromCenter(center: Offset(cx, cy + eh * 0.15), width: arcW, height: arcH);
        canvas.drawArc(
          arcRect,
          math.pi * 1.08,
          math.pi * 0.84,
          false,
          Paint()
            ..isAntiAlias = true
            ..color = eyeColor.withAlpha(alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = ew * 0.55
            ..strokeCap = StrokeCap.round,
        );
      } else {
        final paint = Paint()
          ..isAntiAlias = true
          ..color = eyeColor.withAlpha(alpha);
        if (shape == 'circle') {
          final rx = ew * 0.62;
          final ry = math.min(rx, eh * 0.55);
          canvas.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2), paint);
        } else if (shape == 'rounded') {
          final rect = Rect.fromCenter(center: Offset(cx, cy), width: ew * 1.1, height: eh);
          canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(ew * 0.22)), paint);
        } else if (shape == 'pixel') {
          canvas.drawRect(Rect.fromCenter(center: Offset(cx, cy), width: ew * 1.1, height: eh), paint);
        } else {
          final rect = Rect.fromCenter(center: Offset(cx, cy), width: ew, height: eh);
          canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(ew / 2)), paint);
        }
      }
    }

    if (heart > 0.01) {
      canvas.drawPath(
        _heart(cx, cy, f.eh * w * 1.2),
        Paint()
          ..isAntiAlias = true
          ..color = Color.fromRGBO(255, 120, 170, heart),
      );
    }
  }

  void _brow(Canvas canvas, double w, OrbFace f, double s, Color eyeColor, double ox, double oy) {
    final fallbackA = f.brow.abs() > 0.08 ? f.brow.abs().clamp(0.0, 1.0).toDouble() : 0.0;
    final a = math.max(f.bo, fallbackA).clamp(0.0, 1.0).toDouble();
    if (a < 0.02) return;
    final dy = s < 0 ? f.byl : f.byr;
    final ang = f.bo > 0.05
        ? (s < 0 ? f.bal : f.bar)
        : (s < 0 ? f.brow * 0.42 : -f.brow * 0.42);
    final cx = ox * 0.7 + s * f.sp * w;
    final cy = (-0.13 + f.ey * 0.5 + dy) * w + oy * 0.6;
    final bw = w * 0.15;
    final bh = w * 0.03;
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(ang);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: bw, height: bh),
        Radius.circular(bh / 2),
      ),
      Paint()
        ..isAntiAlias = true
        ..color = eyeColor.withAlpha((a * 255).round()),
    );
    canvas.restore();
  }

  void _tear(Canvas canvas, double w, OrbFace f, double s, double ox, double oy) {
    final a = f.tear.clamp(0.0, 1.0).toDouble();
    if (a < 0.02) return;
    final d = (c.time * 0.55 + (s < 0 ? 0.0 : 0.37)) % 1.0;
    final x = ox + s * f.sp * w;
    final y0 = oy + (f.ey + f.ly) * w + f.eh * w * 0.45;
    final y = y0 + d * w * 0.07;
    final alpha = (a * (1 - d * d) * 255).round().clamp(0, 255);
    canvas.drawPath(
      _drop(x, y, w * 0.022),
      Paint()
        ..isAntiAlias = true
        ..color = const Color(0xFF9FD0FF).withAlpha(alpha),
    );
  }

  void _symbols(Canvas canvas, double w, double vx, double vy) {
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = Colors.white.withAlpha(190)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.012;
    final fill = Paint()
      ..isAntiAlias = true
      ..color = Colors.white.withAlpha(190);
    final r = w * 0.028;
    final y = vy - w * 0.155;
    for (var i = 0; i < 4; i++) {
      final x = vx + (i - 1.5) * w * 0.09;
      final center = Offset(x, y);
      switch (c.symbols[i]) {
        case 0:
          canvas.drawCircle(center, r, stroke);
          break;
        case 1:
          canvas.drawCircle(center, r * 0.8, fill);
          break;
        case 2:
          canvas.drawPath(_diamond(x, y, r), fill);
          break;
        case 3:
          canvas.drawPath(_diamond(x, y, r), stroke);
          break;
        case 4:
          canvas.drawArc(Rect.fromCircle(center: center, radius: r), math.pi / 2, math.pi, true, fill);
          break;
        case 5:
          canvas.drawArc(Rect.fromCircle(center: center, radius: r), -math.pi / 2, math.pi, true, fill);
          break;
        case 6:
          canvas.drawRect(Rect.fromCenter(center: center, width: r * 1.7, height: r * 1.7), stroke);
          break;
        default:
          canvas.drawPath(_triangle(x, y, r), fill);
      }
    }
  }

  void _particles(Canvas canvas, Size size, double w) {
    for (final p in c.particles) {
      if (p.age < 0) continue;
      final t = (p.age / p.life).clamp(0.0, 1.0).toDouble();
      final a = (math.sin(t * math.pi) * 1.5).clamp(0.0, 1.0).toDouble();
      final grow = t < 0.2 ? t / 0.2 : 1.0;
      final r = p.size * w * (0.45 + 0.55 * grow);
      final pos = Offset(size.width / 2 + p.x * w, size.height / 2 + p.y * w);
      final alpha = (a * 255).round();
      switch (p.kind) {
        case 'heart':
          canvas.drawPath(
            _heart(pos.dx, pos.dy, r * 2.4),
            Paint()
              ..isAntiAlias = true
              ..color = const Color(0xFFFF78AA).withAlpha(alpha),
          );
          break;
        case 'exclaim':
          _glyph(canvas, '!', pos, r * 3.2, const Color(0xFFFFD86B).withAlpha(alpha));
          break;
        case 'question':
          _glyph(canvas, '?', pos, r * 3.2, const Color(0xFF9DB8FF).withAlpha(alpha));
          break;
        case 'note':
          _glyph(canvas, '♪', pos, r * 3.0, Colors.white.withAlpha(alpha));
          break;
        case 'sweat':
          canvas.drawPath(
            _drop(pos.dx, pos.dy, r * 0.9),
            Paint()
              ..isAntiAlias = true
              ..color = const Color(0xFF9FD0FF).withAlpha(alpha),
          );
          break;
        case 'spark':
          canvas.drawPath(
            _star(pos.dx, pos.dy, r * 1.5),
            Paint()
              ..isAntiAlias = true
              ..color = const Color(0xFFFFE08A).withAlpha(alpha),
          );
          break;
        case 'anger':
          final rr = r * (1 + 0.18 * math.sin(c.time * 22));
          final paint = Paint()
            ..isAntiAlias = true
            ..color = c.style.theme.anger.withAlpha(alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.016
            ..strokeCap = StrokeCap.round;
          for (var k = 0; k < 4; k++) {
            canvas.drawArc(Rect.fromCircle(center: pos, radius: rr), k * math.pi / 2 + 0.3, math.pi / 2 - 0.6, false, paint);
          }
          break;
      }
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
    final theme = c.style.theme;
    final sh = c.style.shape;
    final w = size.width * 0.8;
    final tint = f.tint.clamp(0.0, 1.0).toDouble();
    final eyeColor = Color.lerp(theme.eye, theme.anger, tint * 0.8)!;
    final gx = c.lookX;
    final gy = c.lookY;
    final talk = 1 - c.level * 0.18;

    canvas.save();
    canvas.translate(
      size.width / 2 + (c.shakeX + gx * 0.024) * w,
      size.height / 2 + (c.offsetY + gy * 0.014) * w,
    );
    canvas.rotate(f.tilt + c.tiltExtra + c.sway + gx * 0.06);
    canvas.scale(c.scaleX, c.scaleY);

    if (sh.glowA > 0.005) {
      final glowColor = Color.lerp(
        theme.glow.withOpacity(sh.glowA),
        theme.anger.withOpacity((sh.glowA + 0.12).clamp(0.0, 0.45)),
        tint,
      )!;
      final glowRect = Rect.fromCenter(center: Offset.zero, width: w * 1.24, height: w * 1.16);
      canvas.drawOval(
        glowRect,
        Paint()
          ..isAntiAlias = true
          ..shader = RadialGradient(
            colors: [glowColor, glowColor.withAlpha(0)],
            stops: const [0.35, 1.0],
          ).createShader(glowRect),
      );
    }

    _drawAccessories(canvas, 'back', w, 0.0, 0.0);

    final body = Rect.fromCenter(center: Offset.zero, width: w, height: w * sh.bodyH);
    canvas.drawOval(
      body,
      Paint()
        ..isAntiAlias = true
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.45),
          radius: 1.05,
          colors: [
            _t(theme.bodyTop, theme.anger, tint),
            _t(theme.bodyTop, theme.anger, tint),
            _t(theme.bodyMid, theme.anger, tint),
            _t(theme.bodyEdge, theme.anger, tint),
          ],
          stops: const [0.0, 0.5, 0.82, 1.0],
        ).createShader(body),
    );

    _drawAccessories(canvas, 'body', w, 0.0, 0.0);

    final vx = gx * 0.035 * w;
    final vy = w * 0.012 + gy * 0.018 * w;
    final vh = w * sh.visorH;
    final vr = math.min(w * sh.visorR, vh / 2);
    final visorRRect = RRect.fromRectXY(
      Rect.fromCenter(center: Offset(vx, vy), width: w * sh.visorW, height: vh),
      vr,
      vr,
    );
    canvas.drawRRect(
      visorRRect,
      Paint()
        ..isAntiAlias = true
        ..color = theme.visor,
    );

    canvas.save();
    canvas.clipRRect(visorRRect);
    final ox = gx * 0.095 * w;
    final oy = gy * 0.045 * w;
    _eye(canvas, w, f, -1, f.cl * c.blink * talk, eyeColor, ox, oy);
    _eye(canvas, w, f, 1, f.cr * c.blink * talk, eyeColor, ox, oy);
    _brow(canvas, w, f, -1, eyeColor, ox, oy);
    _brow(canvas, w, f, 1, eyeColor, ox, oy);
    _tear(canvas, w, f, -1, ox, oy);
    _tear(canvas, w, f, 1, ox, oy);
    if (c.phase == OrbPhase.thinking) _symbols(canvas, w, vx, vy);
    _drawAccessories(canvas, 'visor', w, ox, oy);
    canvas.restore();

    _drawAccessories(canvas, 'top', w, ox * 0.25, oy * 0.2);
    canvas.restore();

    if (f.zz > 0.02) _zzz(canvas, size, w, f);
    if (c.particles.isNotEmpty) _particles(canvas, size, w);
  }

  @override
  bool shouldRepaint(covariant _OrbPainter old) => old.c != c;
}
