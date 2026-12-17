import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bg = Color(0xFF000000);
const _surface = Color(0xFF0C0C0F);
const _surface2 = Color(0xFF15151A);
const _border = Color(0xFF222229);
const _text = Color(0xFFF5F5F7);
const _muted = Color(0xFF8E8E98);
const _primary = Color(0xFFFFFFFF);
const _silver = Color(0xFFD4D4DC);

class BackendPrefs {
  static const _key = 'orbit_backend_pref';
  static const String kAuto = 'auto';
  static const String kLocal = 'local';
  static const String kCloud = 'cloud';

  static Future<String> get() async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getString(_key);
    if (v == kLocal || v == kCloud || v == kAuto) return v!;
    return kAuto;
  }

  static Future<void> set(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, value);
  }
}

class BackendSettingsScreen extends StatefulWidget {
  const BackendSettingsScreen({super.key});

  @override
  State<BackendSettingsScreen> createState() => _BackendSettingsScreenState();
}

class _BackendSettingsScreenState extends State<BackendSettingsScreen> {
  String _current = BackendPrefs.kAuto;

  @override
  void initState() {
    super.initState();
    BackendPrefs.get().then((v) {
      if (mounted) setState(() => _current = v);
    });
  }

  Future<void> _select(String value) async {
    if (_current == value) return;
    await BackendPrefs.set(value);
    if (mounted) setState(() => _current = value);
  }

  @override
  Widget build(BuildContext context) {
    final usesCloud = _current != BackendPrefs.kLocal;
    final usesLocal = _current != BackendPrefs.kCloud;
    final requiresNet = _current == BackendPrefs.kCloud;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        title: const Text(
          'Modo de respuesta',
          style: TextStyle(
            color: _text,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
        iconTheme: const IconThemeData(color: _text),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 18),
            child: Text(
              'Elige qué motor usa Orbit para generar respuestas en el chat.',
              style: TextStyle(
                color: _muted,
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'MOTOR',
              style: TextStyle(
                color: _muted,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.0,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _row(
                  value: BackendPrefs.kAuto,
                  title: 'Automático',
                  subtitle: 'Nube con conexión; cambia a local si no hay red.',
                  icon: Icons.auto_awesome_rounded,
                  tag: 'Recomendado',
                ),
                const Divider(height: 1, thickness: 1, color: _border),
                _row(
                  value: BackendPrefs.kLocal,
                  title: 'Solo local',
                  subtitle: 'Respuestas privadas en tu teléfono con streaming.',
                  icon: Icons.phone_android_rounded,
                ),
                const Divider(height: 1, thickness: 1, color: _border),
                _row(
                  value: BackendPrefs.kCloud,
                  title: 'Solo nube',
                  subtitle: 'Máxima capacidad usando los servidores de Orbit.',
                  icon: Icons.cloud_outlined,
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'COMPORTAMIENTO ACTUAL',
              style: TextStyle(
                color: _muted,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.0,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _border),
            ),
            child: Row(
              children: [
                _stat('Nube', usesCloud ? 'Activa' : 'Inactiva', usesCloud),
                Container(width: 1, height: 28, color: _border),
                _stat('Local', usesLocal ? 'Activo' : 'Inactivo', usesLocal),
                Container(width: 1, height: 28, color: _border),
                _stat(
                  'Internet',
                  requiresNet ? 'Requerido' : 'Opcional',
                  !requiresNet,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, bool highlight) => Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label.toUpperCase(),
              style: const TextStyle(
                color: _muted,
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                color: highlight ? _text : _muted,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _row({
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
    String? tag,
  }) {
    final selected = _current == value;
    return Material(
      color: selected ? _surface2 : Colors.transparent,
      child: InkWell(
        splashColor: _primary.withOpacity(0.06),
        highlightColor: _primary.withOpacity(0.03),
        onTap: () => _select(value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: selected ? _primary : Colors.white.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: selected ? _primary : _border,
                  ),
                ),
                child: Icon(
                  icon,
                  color: selected ? _bg : _silver,
                  size: 18,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: _text,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                        if (tag != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              tag,
                              style: const TextStyle(
                                color: _silver,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? _primary : Colors.transparent,
                  border: Border.all(
                    color: selected ? _primary : _muted.withOpacity(0.45),
                    width: 1.5,
                  ),
                ),
                child: selected
                    ? const Icon(Icons.check_rounded, color: _bg, size: 13)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
