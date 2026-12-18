import 'package:flutter/material.dart';
import '../main.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/model_manager.dart';
import 'backend_settings_screen.dart';
import 'model_selector_screen.dart';
import 'orb_style_screen.dart';

const _bg = Color(0xFF000000);
const _surface = Color(0xFF0C0C0F);
const _surface2 = Color(0xFF15151A);
const _border = Color(0xFF222229);
const _text = Color(0xFFF5F5F7);
const _muted = Color(0xFF8E8E98);
const _silver = Color(0xFFD4D4DC);
const _primary = Color(0xFFFFFFFF);
const _success = Color(0xFF4ADE80);

class ProfileScreen extends StatefulWidget {
  final Map? initialProfile;
  final ModelManager? modelManager;
  const ProfileScreen({super.key, this.initialProfile, this.modelManager});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Map? _profile;
  String _backendLabel = 'Automático';
  ModelManager? _manager;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile;
    _manager = widget.modelManager;
    _load();
  }

  Future<void> _load() async {
    final pref = await BackendPrefs.get();
    if (mounted) {
      setState(() {
        _backendLabel = pref == BackendPrefs.kLocal
            ? 'Solo local'
            : pref == BackendPrefs.kCloud
                ? 'Solo nube'
                : 'Automático';
      });
    }
    final local = await AuthService.getSavedUser();
    if (mounted && local != null && _profile == null) {
      setState(() => _profile = local);
    }
    final fresh = await ApiService.getProfile();
    if (mounted && fresh != null) {
      setState(() => _profile = fresh);
    }
  }

  Future<void> _openBackend() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const BackendSettingsScreen()),
    );
    await _load();
  }

  Future<void> _openModels() async {
    ModelManager m = _manager ?? ModelManager();
    if (_manager == null) {
      try {
        await m.init();
      } catch (_) {}
      _manager = m;
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ModelSelectorScreen(manager: m)),
    );
    if (mounted) setState(() {});
  }

  void _openOrbStyle() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const OrbStyleScreen()),
    );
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
    final installedCount = _manager?.installed.length ?? 0;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: _text),
        title: const Text(
          'Perfil y ajustes',
          style: TextStyle(
            color: _text,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: _border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: _surface2,
                      backgroundImage:
                          picture.isNotEmpty ? NetworkImage(picture) : null,
                      child: picture.isEmpty
                          ? Text(
                              name.isNotEmpty ? name[0].toUpperCase() : 'O',
                              style: const TextStyle(
                                color: _text,
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _text,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                            ),
                          ),
                          if (email.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: _muted, fontSize: 12.5),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _border),
                      ),
                      child: Text(
                        plan,
                        style: const TextStyle(
                          color: _text,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: BoxDecoration(
                    color: _surface2,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _border),
                  ),
                  child: Row(
                    children: [
                      _stat('Hoy', '$remaining/$limit'),
                      Container(width: 1, height: 26, color: _border),
                      _stat('Usadas', totalUsed),
                      if (resetSecs > 0) ...[
                        Container(width: 1, height: 26, color: _border),
                        _stat('Renueva', resetText),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primary,
                      foregroundColor: _bg,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Pagos con PayPal disponibles próximamente'),
                          backgroundColor: _surface2,
                        ),
                      );
                    },
                    child: const Text(
                      'Mejorar plan',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _sectionTitle('Inteligencia'),
          Container(
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _settingTile(
                  icon: Icons.tune_rounded,
                  title: 'Modo de respuesta',
                  subtitle: _backendLabel,
                  onTap: _openBackend,
                ),
                const Divider(height: 1, thickness: 1, color: _border),
                _settingTile(
                  icon: Icons.memory_rounded,
                  title: 'Modelos locales',
                  subtitle: installedCount == 0
                      ? 'Ninguno instalado'
                      : '$installedCount instalado${installedCount == 1 ? '' : 's'}',
                  onTap: _openModels,
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _sectionTitle('Personalización'),
          Container(
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _border),
            ),
            clipBehavior: Clip.antiAlias,
            child: _settingTile(
              icon: Icons.blur_circular_rounded,
              title: 'Estilo de Orbit',
              subtitle: 'Colores, lentes y accesorios',
              onTap: _openOrbStyle,
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: _muted,
                side: const BorderSide(color: _border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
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
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            color: _muted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.0,
          ),
        ),
      );

  Widget _stat(String label, String value) => Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label.toUpperCase(),
              style: const TextStyle(
                color: _muted,
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _text,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _settingTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool activeDot = false,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.white.withOpacity(0.05),
        highlightColor: Colors.white.withOpacity(0.03),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _border),
                ),
                child: Icon(icon, color: _silver, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (activeDot)
                Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: const BoxDecoration(
                    color: _success,
                    shape: BoxShape.circle,
                  ),
                ),
              const Icon(Icons.chevron_right_rounded, color: _muted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
