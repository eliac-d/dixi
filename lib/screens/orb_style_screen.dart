import 'package:flutter/material.dart';
import '../widgets/orb_controller.dart';
import '../widgets/orb_widget.dart';

const _bg = Color(0xFF000000);
const _surface = Color(0xFF0C0C0F);
const _surface2 = Color(0xFF15151A);
const _border = Color(0xFF222229);
const _text = Color(0xFFF5F5F7);
const _muted = Color(0xFF8E8E98);
const _silver = Color(0xFFD4D4DC);
const _primary = Color(0xFFFFFFFF);
const _success = Color(0xFF4ADE80);

class OrbStyleScreen extends StatefulWidget {
  const OrbStyleScreen({super.key});

  @override
  State<OrbStyleScreen> createState() => _OrbStyleScreenState();
}

class _OrbStyleScreenState extends State<OrbStyleScreen> {
  final OrbController _orb = OrbController();
  late OrbThemeData _theme;
  late OrbShapeData _shape;
  final List<String> _activeAcc = [];
  final Map _accConfig = {};
  String _selectedId = 'classic';
  String _selectedName = 'Orbit Clásico';
  int _tab = 0;
  bool _syncing = false;
  bool _dirty = false;

  static const List _palettes = [
    {'name': 'Clásico', 'top': '#FFFFFF', 'mid': '#E8E8EC', 'edge': '#C4C4CC', 'visor': '#000000', 'eye': '#FFFFFF', 'glow': '#FFFFFF'},
    {'name': 'Sigilo', 'top': '#2A2A33', 'mid': '#1A1A21', 'edge': '#0E0E12', 'visor': '#000000', 'eye': '#F5F5F7', 'glow': '#8E8E98'},
    {'name': 'Cyber', 'top': '#E4E7F0', 'mid': '#B6BDD0', 'edge': '#7A849C', 'visor': '#060910', 'eye': '#7DD3FC', 'glow': '#38BDF8'},
    {'name': 'Arena', 'top': '#F7F5F0', 'mid': '#E6E0D4', 'edge': '#C4BAA6', 'visor': '#141210', 'eye': '#FEF3C7', 'glow': '#F5E7C8'},
    {'name': 'Pastel', 'top': '#FFF5F8', 'mid': '#F6DBE6', 'edge': '#DBAEC2', 'visor': '#1A0F16', 'eye': '#FFE4EE', 'glow': '#F9A8D4'},
    {'name': 'Obsidian', 'top': '#1C1C22', 'mid': '#111116', 'edge': '#070709', 'visor': '#000000', 'eye': '#FDE68A', 'glow': '#FBBF24'},
  ];

  @override
  void initState() {
    super.initState();
    final cur = OrbStyleStore.current;
    _theme = cur.theme;
    _shape = cur.shape;
    _selectedId = cur.id;
    _selectedName = cur.name;
    for (final raw in cur.accessories) {
      if (raw is Map && raw['accId'] != null) {
        final id = raw['accId'].toString();
        if (!_activeAcc.contains(id)) _activeAcc.add(id);
      }
    }
    _orb.applyStyle(cur, pin: true);
    OrbStyleStore.init().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _orb.dispose();
    super.dispose();
  }

  void _pushPreview() {
    final style = OrbStyleData(
      id: _selectedId,
      name: _selectedName,
      theme: _theme,
      shape: _shape,
      accessories: OrbStyleStore.buildPrimitives(_activeAcc, _accConfig),
    );
    _orb.applyStyle(style, pin: true);
    setState(() => _dirty = true);
  }

  void _applyPreset(Map p) {
    final style = OrbStyleData.fromMap(p);
    _theme = style.theme;
    _shape = style.shape;
    _selectedId = style.id;
    _selectedName = style.name;
    _activeAcc.clear();
    for (final raw in style.accessories) {
      if (raw is Map && raw['accId'] != null) {
        final id = raw['accId'].toString();
        if (!_activeAcc.contains(id)) _activeAcc.add(id);
      }
    }
    _orb.applyStyle(style, pin: true);
    setState(() => _dirty = true);
  }

  Future<void> _save() async {
    final style = OrbStyleData(
      id: _selectedId,
      name: _selectedName,
      theme: _theme,
      shape: _shape,
      accessories: OrbStyleStore.buildPrimitives(_activeAcc, _accConfig),
    );
    await OrbStyleStore.saveActive(style);
    if (!mounted) return;
    setState(() => _dirty = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Estilo aplicado a Orbit'),
        duration: Duration(seconds: 1),
        backgroundColor: _surface2,
      ),
    );
  }

  Future<void> _syncCdn() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final ok = await OrbStyleStore.syncFromCdn();
    if (!mounted) return;
    setState(() => _syncing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'Catálogo actualizado' : 'Sin cambios o sin conexión'),
        duration: const Duration(seconds: 2),
        backgroundColor: _surface2,
      ),
    );
  }

  Color _parseColor(dynamic v) {
    if (v is! String) return Colors.white;
    final clean = v.replaceAll('#', '');
    final parsed = int.tryParse('FF$clean', radix: 16);
    return parsed != null ? Color(parsed) : Colors.white;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: _text),
        title: const Text(
          'Estilo de Orbit',
          style: TextStyle(
            color: _text,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Actualizar catálogo',
            onPressed: _syncing ? null : _syncCdn,
            icon: _syncing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: _text),
                  )
                : const Icon(Icons.sync_rounded, color: _muted, size: 21),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton(
              onPressed: _save,
              style: TextButton.styleFrom(
                backgroundColor: _dirty ? _primary : _surface2,
                foregroundColor: _dirty ? _bg : _text,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: BorderSide(color: _dirty ? _primary : _border),
                ),
              ),
              child: const Text(
                'Aplicar',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            height: 205,
            decoration: const BoxDecoration(
              color: _bg,
              border: Border(bottom: BorderSide(color: _border)),
            ),
            child: Stack(
              children: [
                Center(
                  child: OrbWidget(size: 165, controller: _orb),
                ),
                Positioned(
                  left: 16,
                  bottom: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: _surface2,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _border),
                    ),
                    child: Text(
                      '$_selectedName · ${_activeAcc.length} acc',
                      style: const TextStyle(color: _muted, fontSize: 11),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: _surface,
              border: Border(bottom: BorderSide(color: _border)),
            ),
            child: Row(
              children: [
                _tabBtn(0, 'Presets'),
                const SizedBox(width: 6),
                _tabBtn(1, 'Accesorios'),
                const SizedBox(width: 6),
                _tabBtn(2, 'Colores'),
                const SizedBox(width: 6),
                _tabBtn(3, 'Forma'),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
              children: [
                if (_tab == 0) _buildPresets(),
                if (_tab == 1) _buildAccessories(),
                if (_tab == 2) _buildColors(),
                if (_tab == 3) _buildShape(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabBtn(int i, String label) {
    final active = _tab == i;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tab = i),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? _primary : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: active ? _bg : _muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPresets() {
    final list = OrbStyleStore.presets;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: list.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.15,
      ),
      itemBuilder: (context, i) {
        final p = list[i] as Map;
        final id = (p['id'] ?? '').toString();
        final name = (p['name'] ?? '').toString();
        final themeMap = p['theme'] is Map ? p['theme'] as Map : {};
        final active = _selectedId == id;
        return InkWell(
          onTap: () => _applyPreset(p),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: active ? _surface2 : _surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: active ? _primary.withOpacity(0.6) : _border,
                width: active ? 1.2 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: _parseColor(themeMap['bodyTop']),
                    shape: BoxShape.circle,
                    border: Border.all(color: _border),
                  ),
                  child: Center(
                    child: Container(
                      width: 18,
                      height: 9,
                      decoration: BoxDecoration(
                        color: _parseColor(themeMap['visor']),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (active)
                  const Icon(Icons.check_circle_rounded, color: _success, size: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAccessories() {
    final defs = OrbStyleStore.accessoryDefs;
    return Column(
      children: [
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: defs.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 2.3,
          ),
          itemBuilder: (context, i) {
            final d = defs[i] as Map;
            final id = (d['id'] ?? '').toString();
            final name = (d['name'] ?? id).toString();
            final cat = (d['cat'] ?? '').toString();
            final active = _activeAcc.contains(id);
            return InkWell(
              onTap: () {
                if (active) {
                  _activeAcc.remove(id);
                } else {
                  _activeAcc.add(id);
                }
                _selectedId = 'custom';
                _selectedName = 'Personalizado';
                _pushPreview();
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: active ? _surface2 : _surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: active ? _primary.withOpacity(0.6) : _border,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _text,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            cat,
                            style: const TextStyle(color: _muted, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: active ? _primary : Colors.transparent,
                        border: Border.all(
                          color: active ? _primary : _muted.withOpacity(0.5),
                          width: 1.5,
                        ),
                      ),
                      child: active
                          ? const Icon(Icons.check_rounded, color: _bg, size: 12)
                          : null,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (_activeAcc.isNotEmpty) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () {
                _activeAcc.clear();
                _pushPreview();
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: _muted,
                side: const BorderSide(color: _border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Quitar accesorios'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildColors() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            'PALETAS',
            style: TextStyle(
              color: _muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.0,
            ),
          ),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _palettes.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 2.3,
          ),
          itemBuilder: (context, i) {
            final p = _palettes[i] as Map;
            final top = _parseColor(p['top']);
            final visor = _parseColor(p['visor']);
            final eye = _parseColor(p['eye']);
            return InkWell(
              onTap: () {
                _theme = OrbThemeData.fromMap({
                  'bodyTop': p['top'],
                  'bodyMid': p['mid'],
                  'bodyEdge': p['edge'],
                  'visor': p['visor'],
                  'eye': p['eye'],
                  'glow': p['glow'],
                  'anger': '#FF5A5A',
                });
                _selectedId = 'custom';
                _selectedName = (p['name'] ?? 'Personalizado').toString();
                _pushPreview();
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: top,
                        shape: BoxShape.circle,
                        border: Border.all(color: _border),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: visor,
                        shape: BoxShape.circle,
                        border: Border.all(color: _border),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: eye,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        (p['name'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _text,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildShape() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _slider(
            'Alto cuerpo',
            _shape.bodyH,
            0.78,
            1.06,
            (v) {
              _shape = _shape.copyWith(bodyH: v);
              _pushPreview();
            },
          ),
          _slider(
            'Ancho visor',
            _shape.visorW,
            0.58,
            0.86,
            (v) {
              _shape = _shape.copyWith(visorW: v);
              _pushPreview();
            },
          ),
          _slider(
            'Alto visor',
            _shape.visorH,
            0.32,
            0.58,
            (v) {
              _shape = _shape.copyWith(visorH: v);
              _pushPreview();
            },
          ),
          _slider(
            'Intensidad glow',
            _shape.glowA,
            0.0,
            0.40,
            (v) {
              _shape = _shape.copyWith(glowA: v);
              _pushPreview();
            },
          ),
          const SizedBox(height: 8),
          const Text(
            'FORMA DE OJOS',
            style: TextStyle(
              color: _muted,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _eyeBtn('pill', 'Cápsula'),
              const SizedBox(width: 6),
              _eyeBtn('circle', 'Círculo'),
              const SizedBox(width: 6),
              _eyeBtn('rounded', 'Suave'),
              const SizedBox(width: 6),
              _eyeBtn('pixel', 'Pixel'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _eyeBtn(String id, String label) {
    final active = _shape.eyeShape == id;
    return Expanded(
      child: InkWell(
        onTap: () {
          _shape = _shape.copyWith(eyeShape: id);
          _pushPreview();
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? _primary : _surface2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? _primary : _border),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: active ? _bg : _silver,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(color: _silver, fontSize: 12.5)),
            Text(
              value.toStringAsFixed(2),
              style: const TextStyle(color: _muted, fontSize: 11.5),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: _primary,
            inactiveTrackColor: _border,
            thumbColor: _primary,
            overlayColor: Colors.white.withOpacity(0.12),
            trackHeight: 3,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
