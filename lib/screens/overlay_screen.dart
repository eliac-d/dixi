import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import '../widgets/orb_controller.dart';
import '../widgets/orb_widget.dart';

class OverlayScreen extends StatefulWidget {
  const OverlayScreen({super.key});

  @override
  State<OverlayScreen> createState() => _OverlayScreenState();
}

class _OverlayScreenState extends State<OverlayScreen> {
  final OrbController _orb = OrbController();
  StreamSubscription<dynamic>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = FlutterOverlayWindow.overlayListener.listen(_onData);
  }

  void _onData(dynamic d) {
    if (d is! Map) return;
    final t = d['t'];
    if (t == 'speak') {
      final ms = d['ms'];
      _orb.setSpeaking(true);
      _orb.reactToText((d['text'] ?? '').toString(), speechMs: ms is num ? ms.toInt() : null);
    } else if (t == 'stop') {
      _orb.setSpeaking(false);
    } else if (t == 'play') {
      _orb.play((d['e'] ?? 'happy').toString());
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _orb.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) {
                final s = math.min(box.maxWidth, box.maxHeight) * 0.92;
                return Center(child: OrbWidget(size: s, controller: _orb));
              },
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: GestureDetector(
              onTap: () => FlutterOverlayWindow.closeOverlay(),
              child: Container(
                width: 28,
                height: 28,
                decoration: const BoxDecoration(
                  color: Color(0xCC141417),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, color: Colors.white70, size: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
