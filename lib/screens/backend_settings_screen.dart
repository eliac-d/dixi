import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bg = Color(0xFF09090B);
const _surface = Color(0xFF141417);
const _border = Color(0xFF26262C);
const _text = Color(0xFFF4F4F5);
const _muted = Color(0xFFA1A1AA);
const _accent = Color(0xFF5EEAD4);
const _accentDim = Color(0x245EEAD4);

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
    await BackendPrefs.set(value);
    setState(() => _current = value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        title: const Text(
          'Modo de respuesta',
          style: TextStyle(color: _text, fontWeight: FontWeight.w700),
        ),
        iconTheme: const IconThemeData(color: _text),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              'Elige cómo debe responder Orbit cuando hablas con él.',
              style: TextStyle(color: _muted, fontSize: 13),
            ),
          ),
          _option(
            BackendPrefs.kAuto,
            'Automático',
            'Usa la nube si hay internet; si falla o no hay red, usa el modelo local.',
            Icons.auto_awesome,
          ),
          _option(
            BackendPrefs.kLocal,
            'Solo local',
            'Siempre usa el modelo instalado en tu teléfono. No gasta datos.',
            Icons.phone_android,
          ),
          _option(
            BackendPrefs.kCloud,
            'Solo nube',
            'Siempre usa los servidores de Orbit. Requiere internet.',
            Icons.cloud_outlined,
          ),
        ],
      ),
    );
  }

  Widget _option(String value, String title, String subtitle, IconData icon) {
    final selected = _current == value;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: selected ? _accentDim : _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: selected ? _accent.withOpacity(0.5) : _border,
          width: selected ? 1.4 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _select(value),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: selected ? _accent : _muted, size: 20),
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
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle, color: _accent, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}