import 'package:flutter/material.dart';
import '../services/call_service.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final CallService _call = CallService.instance;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _call.addListener(_onCallChanged);
    if (!_call.isInCall) {
      _call.startCall();
    }
  }

  @override
  void dispose() {
    _call.removeListener(_onCallChanged);
    super.dispose();
  }

  void _onCallChanged() {
    if (!mounted) return;
    if (!_call.isInCall && !_popped) {
      _popped = true;
      Navigator.of(context).maybePop();
    }
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _call,
      builder: (context, _) {
        final accent = _call.isSpeaking
            ? const Color(0xFF5EEAD4)
            : _call.isListening
                ? const Color(0xFF34D399)
                : const Color(0xFF71717A);

        return Scaffold(
          backgroundColor: const Color(0xFF09090B),
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white70, size: 28),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Column(
                        children: [
                          const Text(
                            'Orbit',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatDuration(_call.seconds),
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: _call.isSpeaking ? _call.interrupt : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: _call.isSpeaking || _call.isListening ? 170 : 148,
                    height: _call.isSpeaking || _call.isListening ? 170 : 148,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF141417),
                      border: Border.all(color: accent, width: 2.5),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withOpacity(0.28),
                          blurRadius: 36,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: Icon(
                      _call.isSpeaking
                          ? Icons.graphic_eq
                          : _call.isMuted
                              ? Icons.mic_off
                              : Icons.mic,
                      color: accent,
                      size: 56,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  _call.status,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Text(
                    _call.transcript.isNotEmpty
                        ? _call.transcript
                        : _call.reply,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 36, left: 32, right: 32),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _CallActionButton(
                        icon: _call.isMuted ? Icons.mic_off : Icons.mic,
                        label: _call.isMuted ? 'Activar' : 'Silenciar',
                        backgroundColor: _call.isMuted
                            ? Colors.white
                            : const Color(0xFF1C1C21),
                        iconColor: _call.isMuted ? Colors.black : Colors.white,
                        onTap: _call.toggleMute,
                      ),
                      _CallActionButton(
                        icon: Icons.call_end,
                        label: 'Colgar',
                        backgroundColor: const Color(0xFFEF4444),
                        iconColor: Colors.white,
                        onTap: () => _call.endCall(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CallActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color iconColor;
  final VoidCallback onTap;

  const _CallActionButton({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(36),
          child: Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: backgroundColor,
            ),
            child: Icon(icon, color: iconColor, size: 28),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    );
  }
}
