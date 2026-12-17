import 'package:flutter/material.dart';
import '../main.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';

class ProfileScreen extends StatefulWidget {
  final Map? initialProfile;
  const ProfileScreen({super.key, this.initialProfile});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Map? _profile;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile;
    _load();
  }

  Future<void> _load() async {
    final local = await AuthService.getSavedUser();
    if (mounted && local != null && _profile == null) {
      setState(() => _profile = local);
    }
    final fresh = await ApiService.getProfile();
    if (mounted && fresh != null) {
      setState(() => _profile = fresh);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile ?? {};
    final name = (p['name'] ?? 'Usuario').toString();
    final email = (p['email'] ?? '').toString();
    final picture = (p['picture'] ?? '').toString();
    final plan = (p['plan'] ?? 'free').toString().toUpperCase();
    final remaining = (p['requests_remaining'] ?? 0).toString();
    final limit = (p['daily_limit'] ?? 100).toString();
    final totalUsed = (p['total_used'] ?? 0).toString();
    final resetSecs = (p['reset_in_seconds'] as num?)?.toInt() ?? 0;
    final resetText = QuotaExceededException(
      plan: plan,
      resetInSeconds: resetSecs,
      resetAt: '',
      dailyLimit: 100,
    ).formatRemaining();

    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      appBar: AppBar(
        backgroundColor: const Color(0xFF09090B),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'Perfil y plan',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF141417),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF26262C)),
            ),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 36,
                  backgroundColor: const Color(0xFF1C1C21),
                  backgroundImage:
                      picture.isNotEmpty ? NetworkImage(picture) : null,
                  child: picture.isEmpty
                      ? Text(
                          name.isNotEmpty ? name[0].toUpperCase() : 'O',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      : null,
                ),
                const SizedBox(height: 12),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (email.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF8A8A96),
                      fontSize: 13,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C1C21),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF26262C)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Plan actual',
                            style: TextStyle(color: Color(0xFF8A8A96), fontSize: 13),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF5EEAD4).withOpacity(0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              plan,
                              style: const TextStyle(
                                color: Color(0xFF5EEAD4),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Solicitudes hoy',
                            style: TextStyle(color: Color(0xFF8A8A96), fontSize: 13),
                          ),
                          Text(
                            '$remaining / $limit',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Total usadas',
                            style: TextStyle(color: Color(0xFF8A8A96), fontSize: 13),
                          ),
                          Text(
                            totalUsed,
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                          ),
                        ],
                      ),
                      if (resetSecs > 0) ...[
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Renovación',
                              style: TextStyle(color: Color(0xFF8A8A96), fontSize: 13),
                            ),
                            Text(
                              resetText,
                              style: const TextStyle(
                                color: Color(0xFFD4D4D8),
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF5EEAD4),
                      foregroundColor: const Color(0xFF09090B),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Pagos con PayPal disponibles próximamente'),
                          backgroundColor: Color(0xFF1C1C21),
                        ),
                      );
                    },
                    child: const Text(
                      'Mejorar plan',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () async {
                      await AuthService.signOut();
                      if (!mounted) return;
                      Navigator.of(context).pushAndRemoveUntil(
                        MaterialPageRoute(builder: (_) => const AuthGate()),
                        (_) => false,
                      );
                    },
                    child: const Text(
                      'Cerrar sesión',
                      style: TextStyle(color: Color(0xFF8A8A96)),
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
