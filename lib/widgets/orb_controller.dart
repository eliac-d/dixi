import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'orb_data.dart';

typedef OrbMap = Map<String, dynamic>;

enum OrbPhase { idle, listening, thinking, speaking }

class OrbThemeData {
  final Color bodyTop;
  final Color bodyMid;
  final Color bodyEdge;
  final Color visor;
  final Color eye;
  final Color glow;
  final Color anger;

  const OrbThemeData({
    this.bodyTop = const Color(0xFFFFFFFF),
    this.bodyMid = const Color(0xFFE8E8EC),
    this.bodyEdge = const Color(0xFFC4C4CC),
    this.visor = const Color(0xFF000000),
    this.eye = const Color(0xFFFFFFFF),
    this.glow = const Color(0xFFFFFFFF),
    this.anger = const Color(0xFFFF5A5A),
  });

  factory OrbThemeData.fromMap(Map? m) {
    if (m == null) return const OrbThemeData();
    return OrbThemeData(
      bodyTop: _parseHex(m['bodyTop'], const Color(0xFFFFFFFF)),
      bodyMid: _parseHex(m['bodyMid'], const Color(0xFFE8E8EC)),
      bodyEdge: _parseHex(m['bodyEdge'], const Color(0xFFC4C4CC)),
      visor: _parseHex(m['visor'], const Color(0xFF000000)),
      eye: _parseHex(m['eye'], const Color(0xFFFFFFFF)),
      glow: _parseHex(m['glow'], const Color(0xFFFFFFFF)),
      anger: _parseHex(m['anger'], const Color(0xFFFF5A5A)),
    );
  }

  OrbMap toMap() => {
        'bodyTop': _toHex(bodyTop),
        'bodyMid': _toHex(bodyMid),
        'bodyEdge': _toHex(bodyEdge),
        'visor': _toHex(visor),
        'eye': _toHex(eye),
        'glow': _toHex(glow),
        'anger': _toHex(anger),
      };

  OrbThemeData copyWith({
    Color? bodyTop,
    Color? bodyMid,
    Color? bodyEdge,
    Color? visor,
    Color? eye,
    Color? glow,
    Color? anger,
  }) =>
      OrbThemeData(
        bodyTop: bodyTop ?? this.bodyTop,
        bodyMid: bodyMid ?? this.bodyMid,
        bodyEdge: bodyEdge ?? this.bodyEdge,
        visor: visor ?? this.visor,
        eye: eye ?? this.eye,
        glow: glow ?? this.glow,
        anger: anger ?? this.anger,
      );

  static Color _parseHex(dynamic v, Color fallback) {
    if (v is! String) return fallback;
    final clean = v.trim().replaceAll('#', '');
    if (clean.length == 6) {
      final parsed = int.tryParse('FF$clean', radix: 16);
      if (parsed != null) return Color(parsed);
    } else if (clean.length == 8) {
      final parsed = int.tryParse(clean, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return fallback;
  }

  static String _toHex(Color c) =>
      '#${c.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
}

class OrbShapeData {
  final double bodyH;
  final double visorW;
  final double visorH;
  final double visorR;
  final double glowA;
  final String eyeShape;

  const OrbShapeData({
    this.bodyH = 0.92,
    this.visorW = 0.74,
    this.visorH = 0.45,
    this.visorR = 0.24,
    this.glowA = 0.14,
    this.eyeShape = 'pill',
  });

  factory OrbShapeData.fromMap(Map? m) {
    if (m == null) return const OrbShapeData();
    return OrbShapeData(
      bodyH: ((m['bodyH'] as num?)?.toDouble() ?? 0.92).clamp(0.75, 1.08),
      visorW: ((m['visorW'] as num?)?.toDouble() ?? 0.74).clamp(0.55, 0.88),
      visorH: ((m['visorH'] as num?)?.toDouble() ?? 0.45).clamp(0.30, 0.60),
      visorR: ((m['visorR'] as num?)?.toDouble() ?? 0.24).clamp(0.05, 0.34),
      glowA: ((m['glowA'] as num?)?.toDouble() ?? 0.14).clamp(0.0, 0.45),
      eyeShape: (m['eyeShape'] ?? 'pill').toString(),
    );
  }

  OrbMap toMap() => {
        'bodyH': bodyH,
        'visorW': visorW,
        'visorH': visorH,
        'visorR': visorR,
        'glowA': glowA,
        'eyeShape': eyeShape,
      };

  OrbShapeData copyWith({
    double? bodyH,
    double? visorW,
    double? visorH,
    double? visorR,
    double? glowA,
    String? eyeShape,
  }) =>
      OrbShapeData(
        bodyH: bodyH ?? this.bodyH,
        visorW: visorW ?? this.visorW,
        visorH: visorH ?? this.visorH,
        visorR: visorR ?? this.visorR,
        glowA: glowA ?? this.glowA,
        eyeShape: eyeShape ?? this.eyeShape,
      );
}

class OrbStyleData {
  final String id;
  final String name;
  final OrbThemeData theme;
  final OrbShapeData shape;
  final List accessories;

  const OrbStyleData({
    this.id = 'classic',
    this.name = 'Orbit Clásico',
    this.theme = const OrbThemeData(),
    this.shape = const OrbShapeData(),
    this.accessories = const [],
  });

  factory OrbStyleData.fromMap(Map? m) {
    if (m == null) return const OrbStyleData();
    final rawAcc = m['accessories'];
    return OrbStyleData(
      id: (m['id'] ?? 'custom').toString(),
      name: (m['name'] ?? 'Custom').toString(),
      theme: OrbThemeData.fromMap(m['theme'] is Map ? m['theme'] as Map : null),
      shape: OrbShapeData.fromMap(m['shape'] is Map ? m['shape'] as Map : null),
      accessories: rawAcc is List ? List.from(rawAcc) : const [],
    );
  }

  OrbMap toMap() => {
        'id': id,
        'name': name,
        'theme': theme.toMap(),
        'shape': shape.toMap(),
        'accessories': accessories,
      };
}

class OrbStyleStore {
  static const String catalogUrl =
      'https://orbit.dictolat.workers.dev/data/orbit_catalog.json';
  static const String _prefCatalog = 'orbit_style_catalog_cache';
  static const String _prefActive = 'orbit_active_style_json';

  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static OrbStyleData current = const OrbStyleData();
  static List presets = [];
  static List accessoryDefs = [];
  static bool _ready = false;

  static const List builtInAccessories = [
    {'id': 'roundGlasses', 'name': 'Lentes redondos', 'cat': 'Lentes', 'c1': '#18181D', 'c2': '#F5F5F7'},
    {'id': 'sunglasses', 'name': 'Lentes de sol', 'cat': 'Lentes', 'c1': '#111116', 'c2': '#E5E5EE'},
    {'id': 'squareGlasses', 'name': 'Lentes geek', 'cat': 'Lentes', 'c1': '#1C1C24', 'c2': '#F4F4F5'},
    {'id': 'readingGlasses', 'name': 'Lentes lectura', 'cat': 'Lentes', 'c1': '#1C1917', 'c2': '#D4AF37'},
    {'id': 'aviator', 'name': 'Aviador', 'cat': 'Lentes', 'c1': '#78350F', 'c2': '#FBBF24'},
    {'id': 'cyberVisor', 'name': 'Visor cyber', 'cat': 'Lentes', 'c1': '#38BDF8', 'c2': '#0B1220'},
    {'id': 'pixelShade', 'name': 'Gafas pixel', 'cat': 'Lentes', 'c1': '#09090B', 'c2': '#FFFFFF'},
    {'id': 'heartGlasses', 'name': 'Gafas corazón', 'cat': 'Lentes', 'c1': '#881337', 'c2': '#FB7185'},
    {'id': 'monocle', 'name': 'Monóculo', 'cat': 'Lentes', 'c1': '#FBBF24', 'c2': '#FDE68A'},
    {'id': 'headphones', 'name': 'Audífonos', 'cat': 'Cabeza', 'c1': '#1E1E26', 'c2': '#F5F5F7'},
    {'id': 'cap', 'name': 'Gorra mini', 'cat': 'Cabeza', 'c1': '#1E1E26', 'c2': '#F5F5F7'},
    {'id': 'beanie', 'name': 'Beanie', 'cat': 'Cabeza', 'c1': '#27272F', 'c2': '#A1A1AA'},
    {'id': 'beret', 'name': 'Boina', 'cat': 'Cabeza', 'c1': '#7C2D12', 'c2': '#FDBA74'},
    {'id': 'topHat', 'name': 'Sombrero copa', 'cat': 'Cabeza', 'c1': '#18181B', 'c2': '#D4AF37'},
    {'id': 'crown', 'name': 'Corona', 'cat': 'Cabeza', 'c1': '#FBBF24', 'c2': '#FEF08A'},
    {'id': 'halo', 'name': 'Halo', 'cat': 'Cabeza', 'c1': '#FEF08A', 'c2': '#FFFFFF'},
    {'id': 'antenna', 'name': 'Antena', 'cat': 'Cabeza', 'c1': '#27272F', 'c2': '#6EE7B7'},
    {'id': 'sprout', 'name': 'Brote verde', 'cat': 'Cabeza', 'c1': '#4ADE80', 'c2': '#166534'},
    {'id': 'catEars', 'name': 'Orejas gato', 'cat': 'Cabeza', 'c1': '#23232B', 'c2': '#F9A8D4'},
    {'id': 'bunnyEars', 'name': 'Orejas conejo', 'cat': 'Cabeza', 'c1': '#EDE9FE', 'c2': '#F9A8D4'},
    {'id': 'horns', 'name': 'Cuernitos', 'cat': 'Cabeza', 'c1': '#EF4444', 'c2': '#FCA5A5'},
    {'id': 'bow', 'name': 'Moño', 'cat': 'Cabeza', 'c1': '#FB7185', 'c2': '#FFE4E6'},
    {'id': 'blush', 'name': 'Rubor', 'cat': 'Rostro', 'c1': '#FF78A5', 'c2': '#FFC2D6'},
    {'id': 'mustache', 'name': 'Bigote', 'cat': 'Rostro', 'c1': '#1C1917', 'c2': '#57534E'},
    {'id': 'mask', 'name': 'Mascarilla', 'cat': 'Rostro', 'c1': '#18181B', 'c2': '#F43F5E'},
    {'id': 'bandaid', 'name': 'Curita', 'cat': 'Rostro', 'c1': '#FDE68A', 'c2': '#D97706'},
    {'id': 'scarf', 'name': 'Bufanda', 'cat': 'Cuerpo', 'c1': '#EF4444', 'c2': '#FECACA'},
    {'id': 'bowTie', 'name': 'Corbatín', 'cat': 'Cuerpo', 'c1': '#D4AF37', 'c2': '#FEF08A'},
    {'id': 'planetRing', 'name': 'Anillo Orbit', 'cat': 'Aura', 'c1': '#D4D4DC', 'c2': '#FFFFFF'},
    {'id': 'orbitDots', 'name': 'Satélites', 'cat': 'Aura', 'c1': '#FFFFFF', 'c2': '#94A3B8'},
    {'id': 'miniWings', 'name': 'Mini alas', 'cat': 'Aura', 'c1': '#F1F5F9', 'c2': '#CBD5E1'},
  ];

  static final List builtInPresets = [
    {
      'id': 'classic',
      'name': 'Orbit Clásico',
      'theme': {
        'bodyTop': '#FFFFFF',
        'bodyMid': '#E8E8EC',
        'bodyEdge': '#C4C4CC',
        'visor': '#000000',
        'eye': '#FFFFFF',
        'glow': '#FFFFFF',
        'anger': '#FF5A5A',
      },
      'shape': {'bodyH': 0.92, 'visorW': 0.74, 'visorH': 0.45, 'visorR': 0.24, 'glowA': 0.14, 'eyeShape': 'pill'},
      'accessories': [],
    },
    {
      'id': 'stealth',
      'name': 'Sigilo Pro',
      'theme': {
        'bodyTop': '#2A2A33',
        'bodyMid': '#1A1A21',
        'bodyEdge': '#0E0E12',
        'visor': '#000000',
        'eye': '#F5F5F7',
        'glow': '#8E8E98',
        'anger': '#FF5A5A',
      },
      'shape': {'bodyH': 0.92, 'visorW': 0.74, 'visorH': 0.45, 'visorR': 0.24, 'glowA': 0.12, 'eyeShape': 'pill'},
      'accessories': buildPrimitives(['headphones'], {'headphones': {'c1': '#E4E4EC', 'c2': '#272730', 'scale': 1.0, 'y': 0.0}}),
    },
    {
      'id': 'planet',
      'name': 'Saturn Orbit',
      'theme': {
        'bodyTop': '#F5F5F7',
        'bodyMid': '#D4D4DC',
        'bodyEdge': '#9B9BA8',
        'visor': '#07070A',
        'eye': '#FFFFFF',
        'glow': '#D4D4DC',
        'anger': '#FF5A5A',
      },
      'shape': {'bodyH': 0.92, 'visorW': 0.72, 'visorH': 0.44, 'visorR': 0.24, 'glowA': 0.22, 'eyeShape': 'pill'},
      'accessories': buildPrimitives(['planetRing', 'orbitDots'], {}),
    },
    {
      'id': 'scholar',
      'name': 'Estudio',
      'theme': {
        'bodyTop': '#F7F5F0',
        'bodyMid': '#E6E0D4',
        'bodyEdge': '#C4BAA6',
        'visor': '#141210',
        'eye': '#FEF3C7',
        'glow': '#F5E7C8',
        'anger': '#F87171',
      },
      'shape': {'bodyH': 0.92, 'visorW': 0.74, 'visorH': 0.45, 'visorR': 0.24, 'glowA': 0.14, 'eyeShape': 'pill'},
      'accessories': buildPrimitives(['roundGlasses', 'beanie'], {'roundGlasses': {'c1': '#2C2520', 'c2': '#FDE68A', 'scale': 1.0, 'y': 0.0}}),
    },
    {
      'id': 'cyber',
      'name': 'Cyber Visor',
      'theme': {
        'bodyTop': '#E4E7F0',
        'bodyMid': '#B6BDD0',
        'bodyEdge': '#7A849C',
        'visor': '#060910',
        'eye': '#7DD3FC',
        'glow': '#38BDF8',
        'anger': '#FB7185',
      },
      'shape': {'bodyH': 0.90, 'visorW': 0.78, 'visorH': 0.42, 'visorR': 0.18, 'glowA': 0.24, 'eyeShape': 'rounded'},
      'accessories': buildPrimitives(['cyberVisor', 'antenna'], {'antenna': {'c1': '#1E293B', 'c2': '#38BDF8', 'scale': 1.0, 'y': 0.0}}),
    },
    {
      'id': 'neko',
      'name': 'Neko Pop',
      'theme': {
        'bodyTop': '#FFF5F8',
        'bodyMid': '#F6DBE6',
        'bodyEdge': '#DBAEC2',
        'visor': '#1A0F16',
        'eye': '#FFE4EE',
        'glow': '#F9A8D4',
        'anger': '#FB7185',
      },
      'shape': {'bodyH': 0.94, 'visorW': 0.74, 'visorH': 0.46, 'visorR': 0.24, 'glowA': 0.18, 'eyeShape': 'circle'},
      'accessories': buildPrimitives(['catEars', 'blush'], {}),
    },
  ];

  static Future<void> init({bool force = false}) async {
    if (_ready && !force) return;
    _ready = true;
    presets = List.from(builtInPresets);
    accessoryDefs = List.from(builtInAccessories);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final cachedCatalog = prefs.getString(_prefCatalog);
      if (cachedCatalog != null && cachedCatalog.isNotEmpty) {
        _applyCatalogRaw(cachedCatalog);
      }
      final activeRaw = prefs.getString(_prefActive);
      if (activeRaw != null && activeRaw.isNotEmpty) {
        final decoded = jsonDecode(activeRaw);
        if (decoded is Map) {
          current = OrbStyleData.fromMap(decoded);
        }
      }
      version.value++;
    } catch (_) {}
  }

  static void _applyCatalogRaw(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return;
    final p = decoded['presets'];
    if (p is List && p.isNotEmpty) {
      presets = List.from(p);
    }
    final a = decoded['accessories'];
    if (a is List && a.isNotEmpty) {
      accessoryDefs = List.from(a);
    }
  }

  static Future<bool> syncFromCdn() async {
    try {
      final res = await http
          .get(Uri.parse(catalogUrl))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return false;
      final raw = utf8.decode(res.bodyBytes);
      _applyCatalogRaw(raw);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefCatalog, raw);
      version.value++;
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> saveActive(OrbStyleData style) async {
    current = style;
    version.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefActive, jsonEncode(style.toMap()));
    } catch (_) {}
  }

  static List buildPrimitives(List activeIds, Map configMap) {
    final out = [];
    for (final rawId in activeIds) {
      final id = rawId.toString();
      final def = builtInAccessories.firstWhere(
        (d) => d['id'] == id,
        orElse: () => {'c1': '#18181D', 'c2': '#F5F5F7'},
      );
      final cfg = configMap[id] is Map ? configMap[id] as Map : {};
      final sc = ((cfg['scale'] as num?)?.toDouble() ?? 1.0).clamp(0.7, 1.35);
      final dy = ((cfg['y'] as num?)?.toDouble() ?? 0.0).clamp(-0.12, 0.12);
      final c1 = (cfg['c1'] ?? def['c1'] ?? '#18181D').toString();
      final c2 = (cfg['c2'] ?? def['c2'] ?? '#F5F5F7').toString();

      if (id == 'roundGlasses') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'circle', 'cx': -0.16 * sc, 'cy': dy, 'r': 0.125 * sc, 'stroke': c2, 'sw': 0.022});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'circle', 'cx': 0.16 * sc, 'cy': dy, 'r': 0.125 * sc, 'stroke': c2, 'sw': 0.022});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': -0.036 * sc, 'y1': dy, 'x2': 0.036 * sc, 'y2': dy, 'stroke': c2, 'sw': 0.02});
      } else if (id == 'sunglasses') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': -0.30 * sc, 'y': -0.095 * sc + dy, 'w': 0.27 * sc, 'h': 0.18 * sc, 'r': 0.05 * sc, 'fill': c1, 'stroke': c2, 'sw': 0.015});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': 0.03 * sc, 'y': -0.095 * sc + dy, 'w': 0.27 * sc, 'h': 0.18 * sc, 'r': 0.05 * sc, 'fill': c1, 'stroke': c2, 'sw': 0.015});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': -0.03 * sc, 'y1': -0.02 * sc + dy, 'x2': 0.03 * sc, 'y2': -0.02 * sc + dy, 'stroke': c2, 'sw': 0.022});
      } else if (id == 'squareGlasses') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': -0.285 * sc, 'y': -0.105 * sc + dy, 'w': 0.25 * sc, 'h': 0.20 * sc, 'r': 0.03 * sc, 'stroke': c2, 'sw': 0.024});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': 0.035 * sc, 'y': -0.105 * sc + dy, 'w': 0.25 * sc, 'h': 0.20 * sc, 'r': 0.03 * sc, 'stroke': c2, 'sw': 0.024});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': -0.035 * sc, 'y1': -0.02 * sc + dy, 'x2': 0.035 * sc, 'y2': -0.02 * sc + dy, 'stroke': c2, 'sw': 0.024});
      } else if (id == 'readingGlasses') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'ellipse', 'cx': -0.16 * sc, 'cy': 0.02 + dy, 'rx': 0.125 * sc, 'ry': 0.08 * sc, 'stroke': c2, 'sw': 0.02});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'ellipse', 'cx': 0.16 * sc, 'cy': 0.02 + dy, 'rx': 0.125 * sc, 'ry': 0.08 * sc, 'stroke': c2, 'sw': 0.02});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': -0.035 * sc, 'y1': 0.02 + dy, 'x2': 0.035 * sc, 'y2': 0.02 + dy, 'stroke': c2, 'sw': 0.018});
      } else if (id == 'aviator') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'ellipse', 'cx': -0.16 * sc, 'cy': 0.01 + dy, 'rx': 0.135 * sc, 'ry': 0.11 * sc, 'fill': c1, 'alpha': 0.42, 'stroke': c2, 'sw': 0.018});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'ellipse', 'cx': 0.16 * sc, 'cy': 0.01 + dy, 'rx': 0.135 * sc, 'ry': 0.11 * sc, 'fill': c1, 'alpha': 0.42, 'stroke': c2, 'sw': 0.018});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': -0.04 * sc, 'y1': -0.05 + dy, 'x2': 0.04 * sc, 'y2': -0.05 + dy, 'stroke': c2, 'sw': 0.018});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': -0.03 * sc, 'y1': dy, 'x2': 0.03 * sc, 'y2': dy, 'stroke': c2, 'sw': 0.014});
      } else if (id == 'cyberVisor') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': -0.33 * sc, 'y': -0.09 * sc + dy, 'w': 0.66 * sc, 'h': 0.17 * sc, 'r': 0.05 * sc, 'fill': c1, 'alpha': 0.28, 'stroke': c1, 'sw': 0.018});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': -0.28 * sc, 'y1': -0.04 * sc + dy, 'x2': 0.28 * sc, 'y2': -0.04 * sc + dy, 'stroke': c1, 'alpha': 0.6, 'sw': 0.008});
      } else if (id == 'pixelShade') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': -0.30 * sc, 'y': -0.07 * sc + dy, 'w': 0.26 * sc, 'h': 0.11 * sc, 'r': 0.0, 'fill': c1});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': 0.04 * sc, 'y': -0.07 * sc + dy, 'w': 0.26 * sc, 'h': 0.11 * sc, 'r': 0.0, 'fill': c1});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': -0.05 * sc, 'y': -0.06 * sc + dy, 'w': 0.10 * sc, 'h': 0.04 * sc, 'r': 0.0, 'fill': c1});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': -0.26 * sc, 'y': -0.05 * sc + dy, 'w': 0.05 * sc, 'h': 0.04 * sc, 'r': 0.0, 'fill': c2, 'alpha': 0.75});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': 0.08 * sc, 'y': -0.05 * sc + dy, 'w': 0.05 * sc, 'h': 0.04 * sc, 'r': 0.0, 'fill': c2, 'alpha': 0.75});
      } else if (id == 'heartGlasses') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'circle', 'cx': -0.20 * sc, 'cy': -0.03 + dy, 'r': 0.065 * sc, 'stroke': c2, 'sw': 0.02});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'circle', 'cx': -0.11 * sc, 'cy': -0.03 + dy, 'r': 0.065 * sc, 'stroke': c2, 'sw': 0.02});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'circle', 'cx': 0.11 * sc, 'cy': -0.03 + dy, 'r': 0.065 * sc, 'stroke': c2, 'sw': 0.02});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'circle', 'cx': 0.20 * sc, 'cy': -0.03 + dy, 'r': 0.065 * sc, 'stroke': c2, 'sw': 0.02});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': -0.045 * sc, 'y1': -0.02 + dy, 'x2': 0.045 * sc, 'y2': -0.02 + dy, 'stroke': c2, 'sw': 0.018});
      } else if (id == 'monocle') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'circle', 'cx': 0.16 * sc, 'cy': dy, 'r': 0.13 * sc, 'stroke': c1, 'sw': 0.022});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': 0.29 * sc, 'y1': 0.02 * sc + dy, 'x2': 0.29 * sc, 'y2': 0.20 * sc + dy, 'stroke': c1, 'sw': 0.012});
      } else if (id == 'headphones') {
        out.add({'accId': id, 'layer': 'body', 'followGaze': false, 'type': 'arc', 'cx': 0.0, 'cy': -0.02 + dy, 'r': 0.53 * sc, 'startAngle': math.pi * 1.04, 'endAngle': math.pi * 1.96, 'stroke': c1, 'sw': 0.055});
        out.add({'accId': id, 'layer': 'body', 'followGaze': false, 'type': 'roundRect', 'x': -0.58 * sc, 'y': -0.14 + dy, 'w': 0.12 * sc, 'h': 0.28 * sc, 'r': 0.055 * sc, 'fill': c1, 'stroke': c2, 'sw': 0.014});
        out.add({'accId': id, 'layer': 'body', 'followGaze': false, 'type': 'roundRect', 'x': 0.46 * sc, 'y': -0.14 + dy, 'w': 0.12 * sc, 'h': 0.28 * sc, 'r': 0.055 * sc, 'fill': c1, 'stroke': c2, 'sw': 0.014});
      } else if (id == 'cap') {
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'arc', 'cx': 0.0, 'cy': -0.30 + dy, 'r': 0.30 * sc, 'startAngle': math.pi, 'endAngle': math.pi * 2, 'fill': c1});
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'roundRect', 'x': -0.20 * sc, 'y': -0.32 + dy, 'w': 0.54 * sc, 'h': 0.07 * sc, 'r': 0.035 * sc, 'fill': c1, 'stroke': c2, 'sw': 0.012});
      } else if (id == 'beanie') {
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'arc', 'cx': 0.0, 'cy': -0.27 + dy, 'r': 0.36 * sc, 'startAngle': math.pi, 'endAngle': math.pi * 2, 'fill': c1});
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'roundRect', 'x': -0.38 * sc, 'y': -0.31 + dy, 'w': 0.76 * sc, 'h': 0.10 * sc, 'r': 0.045 * sc, 'fill': c1, 'stroke': c2, 'sw': 0.012});
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'circle', 'cx': 0.0, 'cy': -0.65 * sc + dy, 'r': 0.068 * sc, 'fill': c2});
      } else if (id == 'beret') {
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'ellipse', 'cx': -0.04 * sc, 'cy': -0.44 + dy, 'rx': 0.38 * sc, 'ry': 0.14 * sc, 'rot': -0.14, 'fill': c1});
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'line', 'x1': -0.05 * sc, 'y1': -0.56 + dy, 'x2': -0.02 * sc, 'y2': -0.64 + dy, 'stroke': c2, 'sw': 0.028});
      } else if (id == 'topHat') {
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'roundRect', 'x': -0.42 * sc, 'y': -0.40 + dy, 'w': 0.84 * sc, 'h': 0.07 * sc, 'r': 0.03 * sc, 'fill': c1});
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'roundRect', 'x': -0.24 * sc, 'y': -0.70 + dy, 'w': 0.48 * sc, 'h': 0.32 * sc, 'r': 0.04 * sc, 'fill': c1});
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'roundRect', 'x': -0.24 * sc, 'y': -0.47 + dy, 'w': 0.48 * sc, 'h': 0.055 * sc, 'r': 0.01, 'fill': c2});
      } else if (id == 'crown') {
        out.add({
          'accId': id,
          'layer': 'top',
          'followGaze': false,
          'type': 'poly',
          'pts': [
            [-0.22 * sc, -0.38 * sc + dy],
            [-0.25 * sc, -0.58 * sc + dy],
            [-0.09 * sc, -0.46 * sc + dy],
            [0.0, -0.63 * sc + dy],
            [0.09 * sc, -0.46 * sc + dy],
            [0.25 * sc, -0.58 * sc + dy],
            [0.22 * sc, -0.38 * sc + dy],
          ],
          'fill': c1,
          'stroke': c2,
          'sw': 0.014,
        });
      } else if (id == 'halo') {
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'ellipse', 'cx': 0.0, 'cy': -0.62 * sc + dy, 'rx': 0.25 * sc, 'ry': 0.056 * sc, 'stroke': c1, 'sw': 0.028, 'anim': 'float'});
      } else if (id == 'antenna') {
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'line', 'x1': 0.0, 'y1': -0.42 + dy, 'x2': 0.0, 'y2': -0.63 * sc + dy, 'stroke': c1, 'sw': 0.03});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'circle', 'cx': 0.0, 'cy': -0.65 * sc + dy, 'r': 0.055 * sc, 'fill': c2, 'anim': 'pulse'});
      } else if (id == 'sprout') {
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'line', 'x1': 0.0, 'y1': -0.42 + dy, 'x2': 0.0, 'y2': -0.60 * sc + dy, 'stroke': c2, 'sw': 0.025});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': -0.10 * sc, 'cy': -0.60 * sc + dy, 'rx': 0.11 * sc, 'ry': 0.05 * sc, 'rot': -0.4, 'fill': c1, 'anim': 'float'});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': 0.10 * sc, 'cy': -0.61 * sc + dy, 'rx': 0.11 * sc, 'ry': 0.05 * sc, 'rot': 0.4, 'fill': c1, 'anim': 'float'});
      } else if (id == 'catEars') {
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'poly', 'pts': [[-0.40 * sc, -0.25 * sc + dy], [-0.34 * sc, -0.59 * sc + dy], [-0.11 * sc, -0.39 * sc + dy]], 'fill': c1});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'poly', 'pts': [[-0.33 * sc, -0.31 * sc + dy], [-0.30 * sc, -0.50 * sc + dy], [-0.17 * sc, -0.38 * sc + dy]], 'fill': c2});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'poly', 'pts': [[0.40 * sc, -0.25 * sc + dy], [0.34 * sc, -0.59 * sc + dy], [0.11 * sc, -0.39 * sc + dy]], 'fill': c1});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'poly', 'pts': [[0.33 * sc, -0.31 * sc + dy], [0.30 * sc, -0.50 * sc + dy], [0.17 * sc, -0.38 * sc + dy]], 'fill': c2});
      } else if (id == 'bunnyEars') {
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': -0.18 * sc, 'cy': -0.60 * sc + dy, 'rx': 0.08 * sc, 'ry': 0.22 * sc, 'rot': -0.12, 'fill': c1, 'anim': 'float'});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': -0.18 * sc, 'cy': -0.59 * sc + dy, 'rx': 0.04 * sc, 'ry': 0.14 * sc, 'rot': -0.12, 'fill': c2, 'anim': 'float'});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': 0.18 * sc, 'cy': -0.60 * sc + dy, 'rx': 0.08 * sc, 'ry': 0.22 * sc, 'rot': 0.12, 'fill': c1, 'anim': 'float'});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': 0.18 * sc, 'cy': -0.59 * sc + dy, 'rx': 0.04 * sc, 'ry': 0.14 * sc, 'rot': 0.12, 'fill': c2, 'anim': 'float'});
      } else if (id == 'horns') {
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'poly', 'pts': [[-0.35 * sc, -0.30 * sc + dy], [-0.42 * sc, -0.57 * sc + dy], [-0.16 * sc, -0.40 * sc + dy]], 'fill': c1, 'stroke': c2, 'sw': 0.01});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'poly', 'pts': [[0.35 * sc, -0.30 * sc + dy], [0.42 * sc, -0.57 * sc + dy], [0.16 * sc, -0.40 * sc + dy]], 'fill': c1, 'stroke': c2, 'sw': 0.01});
      } else if (id == 'bow') {
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'poly', 'pts': [[0.18 * sc, -0.44 + dy], [0.03 * sc, -0.55 + dy], [0.05 * sc, -0.34 + dy]], 'fill': c1});
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'poly', 'pts': [[0.18 * sc, -0.44 + dy], [0.35 * sc, -0.54 + dy], [0.32 * sc, -0.33 + dy]], 'fill': c1});
        out.add({'accId': id, 'layer': 'top', 'followGaze': false, 'type': 'circle', 'cx': 0.19 * sc, 'cy': -0.44 + dy, 'r': 0.045 * sc, 'fill': c2});
      } else if (id == 'blush') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'ellipse', 'cx': -0.25 * sc, 'cy': 0.11 + dy, 'rx': 0.062 * sc, 'ry': 0.036 * sc, 'fill': c1, 'alpha': 0.48});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'ellipse', 'cx': 0.25 * sc, 'cy': 0.11 + dy, 'rx': 0.062 * sc, 'ry': 0.036 * sc, 'fill': c1, 'alpha': 0.48});
      } else if (id == 'mustache') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'ellipse', 'cx': -0.075 * sc, 'cy': 0.14 + dy, 'rx': 0.09 * sc, 'ry': 0.036 * sc, 'rot': -0.2, 'fill': c1});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'ellipse', 'cx': 0.075 * sc, 'cy': 0.14 + dy, 'rx': 0.09 * sc, 'ry': 0.036 * sc, 'rot': 0.2, 'fill': c1});
      } else if (id == 'mask') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': -0.20 * sc, 'y': 0.06 + dy, 'w': 0.40 * sc, 'h': 0.16 * sc, 'r': 0.04 * sc, 'fill': c1, 'stroke': c2, 'sw': 0.014});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': -0.20 * sc, 'y1': 0.10 + dy, 'x2': -0.34 * sc, 'y2': 0.04 + dy, 'stroke': c2, 'sw': 0.014});
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'line', 'x1': 0.20 * sc, 'y1': 0.10 + dy, 'x2': 0.34 * sc, 'y2': 0.04 + dy, 'stroke': c2, 'sw': 0.014});
      } else if (id == 'bandaid') {
        out.add({'accId': id, 'layer': 'visor', 'followGaze': true, 'type': 'roundRect', 'x': 0.16 * sc, 'y': 0.09 + dy, 'w': 0.14 * sc, 'h': 0.06 * sc, 'r': 0.02 * sc, 'fill': c1, 'stroke': c2, 'sw': 0.008});
      } else if (id == 'scarf') {
        out.add({'accId': id, 'layer': 'body', 'followGaze': false, 'type': 'roundRect', 'x': -0.35 * sc, 'y': 0.35 + dy, 'w': 0.70 * sc, 'h': 0.12 * sc, 'r': 0.06 * sc, 'fill': c1, 'stroke': c2, 'sw': 0.01});
        out.add({'accId': id, 'layer': 'body', 'followGaze': false, 'type': 'roundRect', 'x': 0.14 * sc, 'y': 0.42 + dy, 'w': 0.12 * sc, 'h': 0.22 * sc, 'r': 0.03 * sc, 'fill': c1});
      } else if (id == 'bowTie') {
        out.add({'accId': id, 'layer': 'body', 'followGaze': false, 'type': 'poly', 'pts': [[0.0, 0.39 + dy], [-0.14 * sc, 0.32 + dy], [-0.14 * sc, 0.46 + dy]], 'fill': c1});
        out.add({'accId': id, 'layer': 'body', 'followGaze': false, 'type': 'poly', 'pts': [[0.0, 0.39 + dy], [0.14 * sc, 0.32 + dy], [0.14 * sc, 0.46 + dy]], 'fill': c1});
        out.add({'accId': id, 'layer': 'body', 'followGaze': false, 'type': 'circle', 'cx': 0.0, 'cy': 0.39 + dy, 'r': 0.036 * sc, 'fill': c2});
      } else if (id == 'planetRing') {
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': 0.0, 'cy': 0.05 + dy, 'rx': 0.74 * sc, 'ry': 0.16 * sc, 'rot': -0.22, 'stroke': c1, 'sw': 0.036});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': 0.0, 'cy': 0.05 + dy, 'rx': 0.80 * sc, 'ry': 0.19 * sc, 'rot': -0.22, 'stroke': c2, 'alpha': 0.35, 'sw': 0.012});
      } else if (id == 'orbitDots') {
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'orbitDot', 'rx': 0.68 * sc, 'ry': 0.20 * sc, 'r': 0.036 * sc, 'fill': c1, 'speed': 1.2, 'offset': 0.0});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'orbitDot', 'rx': 0.62 * sc, 'ry': 0.28 * sc, 'r': 0.024 * sc, 'fill': c2, 'speed': -0.9, 'offset': 2.6});
      } else if (id == 'miniWings') {
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': -0.58 * sc, 'cy': -0.02 + dy, 'rx': 0.19 * sc, 'ry': 0.09 * sc, 'rot': -0.4, 'fill': c1, 'anim': 'float'});
        out.add({'accId': id, 'layer': 'back', 'followGaze': false, 'type': 'ellipse', 'cx': 0.58 * sc, 'cy': -0.02 + dy, 'rx': 0.19 * sc, 'ry': 0.09 * sc, 'rot': 0.4, 'fill': c1, 'anim': 'float'});
      }
    }
    return out;
  }
}

class OrbFace {
  static const List<String> keys = [
    'ew', 'eh', 'sp', 'ey', 'lx', 'ly', 'cl', 'cr', 'lid', 'brow',
    'smile', 'heart', 'tilt', 'sx', 'sy', 'oy', 'tint', 'zz', 'sh',
    'bo', 'byl', 'byr', 'bal', 'bar', 'tear',
  ];
  static const List<double> _base = [
    0.092, 0.2, 0.154, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
  ];

  final List<double> v;
  OrbFace(this.v);

  factory OrbFace.neutral() => OrbFace(List<double>.of(_base));

  factory OrbFace.fromMap(Map m) {
    final v = List<double>.of(_base);
    for (var i = 0; i < keys.length; i++) {
      final x = m[keys[i]];
      if (x is num) v[i] = x.toDouble();
    }
    return OrbFace(v);
  }

  static OrbFace mix(OrbFace a, OrbFace b, double t) {
    final double k = t.clamp(0.0, 1.0).toDouble();
    return OrbFace(List<double>.generate(a.v.length, (i) => a.v[i] + (b.v[i] - a.v[i]) * k));
  }

  double get ew => v[0];
  double get eh => v[1];
  double get sp => v[2];
  double get ey => v[3];
  double get lx => v[4];
  double get ly => v[5];
  double get cl => v[6];
  double get cr => v[7];
  double get lid => v[8];
  double get brow => v[9];
  double get smile => v[10];
  double get heart => v[11];
  double get tilt => v[12];
  double get sx => v[13];
  double get sy => v[14];
  double get oy => v[15];
  double get tint => v[16];
  double get zz => v[17];
  double get sh => v[18];
  double get bo => v[19];
  double get byl => v[20];
  double get byr => v[21];
  double get bal => v[22];
  double get bar => v[23];
  double get tear => v[24];
}

class OrbStep {
  final String e;
  final int ms;
  const OrbStep(this.e, this.ms);
}

class OrbMatch {
  final int pos;
  final List<OrbStep> chain;
  const OrbMatch(this.pos, this.chain);
}

class OrbParticle {
  final String kind;
  double x;
  double y;
  final double vx;
  final double vy;
  final double life;
  final double size;
  double age;
  OrbParticle(this.kind, this.x, this.y, this.vx, this.vy, this.life, this.size, this.age);
}

class _Rule {
  final List<String> words;
  final List<OrbStep> chain;
  const _Rule(this.words, this.chain);
}

class _Cue {
  final double start;
  final double end;
  final String e;
  const _Cue(this.start, this.end, this.e);
}

class _Timed {
  double left;
  final VoidCallback fn;
  _Timed(this.left, this.fn);
}

class OrbLibrary {
  final Map<String, OrbFace> faces;
  final List<_Rule> _rules;
  final Map<String, double> settings;

  OrbLibrary._(this.faces, this._rules, this.settings);

  static OrbLibrary? _cache;
  static final OrbFace neutralFace = OrbFace.neutral();
  static final RegExp _alnum = RegExp(r'[a-z0-9]');

  static String norm(String s) {
    const from = 'áàäâéèëêíìïîóòöôúùüûñ';
    const to = 'aaaaeeeeiiiioooouuuun';
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final ch = String.fromCharCode(r);
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString();
  }

  static Future<OrbLibrary> load([String path = 'assets/orb_expressions.json']) async {
    final cached = _cache;
    if (cached != null) return cached;
    String raw;
    try {
      raw = await rootBundle.loadString(path);
    } catch (_) {
      raw = orbDefaultJson;
    }
    OrbLibrary lib;
    try {
      lib = _parse(raw);
    } catch (_) {
      lib = _parse(orbDefaultJson);
    }
    return _cache = lib;
  }

  static OrbLibrary _parse(String raw) {
    final j = jsonDecode(raw) as Map;
    final faces = <String, OrbFace>{};
    final rawFaces = j['faces'];
    if (rawFaces is Map) {
      rawFaces.forEach((k, v) {
        if (v is Map) faces[k.toString()] = OrbFace.fromMap(v);
      });
    }
    final rules = <_Rule>[];
    final rawRules = j['rules'];
    if (rawRules is List) {
      for (final r in rawRules) {
        if (r is! Map) continue;
        final rawWords = r['words'] is List ? r['words'] as List : [];
        final words = [for (final w in rawWords) norm(w.toString())];
        final rawChain = r['chain'] is List ? r['chain'] as List : [];
        final chain = [
          for (final s in rawChain)
            if (s is Map) OrbStep((s['e'] ?? 'neutral').toString(), (s['ms'] as num?)?.toInt() ?? 1000),
        ];
        rules.add(_Rule(words, chain));
      }
    }
    final settings = <String, double>{};
    final rawSettings = j['settings'];
    if (rawSettings is Map) {
      rawSettings.forEach((k, v) {
        if (v is num) settings[k.toString()] = v.toDouble();
      });
    }
    return OrbLibrary._(faces, rules, settings);
  }

  OrbFace face(String n) => faces[n] ?? faces['neutral'] ?? neutralFace;

  static int _find(String t, String w) {
    if (w.isEmpty) return -1;
    final boundary = _alnum.hasMatch(w[0]);
    var from = 0;
    while (true) {
      final i = t.indexOf(w, from);
      if (i < 0) return -1;
      if (!boundary || i == 0 || !_alnum.hasMatch(t[i - 1])) return i;
      from = i + 1;
    }
  }

  List<OrbMatch> match(String text, {int max = 5}) {
    final t = norm(text);
    final found = <OrbMatch>[];
    for (final r in _rules) {
      var best = -1;
      for (final w in r.words) {
        final i = _find(t, w);
        if (i >= 0 && (best < 0 || i < best)) best = i;
      }
      if (best >= 0) found.add(OrbMatch(best, r.chain));
    }
    found.sort((a, b) => a.pos.compareTo(b.pos));
    return found.length > max ? found.sublist(0, max) : found;
  }
}

class OrbController extends ChangeNotifier {
  static const List _spots = [
    [-0.9, -0.55], [0.9, -0.55], [-0.9, 0.35], [0.9, 0.35],
    [-0.95, 0.0], [0.95, 0.0], [0.0, -0.65], [0.0, 0.35],
    [-0.65, 0.25], [0.65, 0.25], [0.0, 0.0],
  ];

  static const Map<String, String> _emotes = {
    'love': 'heart',
    'shy': 'heart',
    'surprised': 'exclaim',
    'curious': 'question',
    'confused': 'question',
    'scared': 'sweat',
    'worried': 'sweat',
    'angry': 'anger',
    'furious': 'anger',
    'annoyed': 'anger',
    'hum': 'note',
    'happy': 'spark',
    'joy': 'spark',
    'laugh': 'spark',
  };

  OrbLibrary? lib;
  OrbStyleData style = OrbStyleStore.current;
  final math.Random _rng = math.Random();
  final OrbFace face = OrbFace.neutral();
  final List<int> symbols = [0, 1, 2, 3];
  final List<OrbParticle> particles = [];

  double time = 0;
  double breath = 1;
  double blink = 1;
  double shakeX = 0;
  double gazeX = 0;
  double gazeY = 0;
  double notice = 0;
  double tiltExtra = 0;
  double sway = 0;
  double level = 0;
  double anger = 0;
  double idleFor = 0;
  Offset? center;
  Size screen = const Size(360, 800);
  OrbPhase phase = OrbPhase.idle;
  bool asleep = false;
  bool furious = false;

  double _furyHold = 0;
  double _furyEmit = 0;
  double _bounceY = 0;
  double _bounceV = 0;
  double _shake = 0;
  double _wiggle = 0;
  double _pop = 0;
  double _blinkIn = 2.5;
  double _blinkP = -1;
  double _idleIn = 1.0;
  double _cueClock = 0;
  double _symT = 0;
  double _speakLookIn = 0;
  double _levelIn = 0;
  double _levelTarget = 0;
  double _jx = 0;
  double _jy = 0;
  double _jvx = 0;
  double _jvy = 0;
  double _jtx = 0;
  double _jty = 0;
  double _jIn = 0.5;
  double _gtx = 0;
  double _gty = 0;
  double _gvx = 0;
  double _gvy = 0;
  double _followUntil = 0;
  double _wokeAt = -10;
  bool _wasFollowing = false;
  bool _cueText = false;
  bool _disposed = false;
  String? _lastCue;
  List<_Cue> _cues = [];
  final List<_Timed> _timers = [];
  bool _customStylePinned = false;

  OrbController() {
    OrbStyleStore.version.addListener(_onGlobalStyleChange);
    OrbStyleStore.init().then((_) {
      if (!_disposed && !_customStylePinned) {
        style = OrbStyleStore.current;
        notifyListeners();
      }
    });
    OrbLibrary.load().then((l) {
      if (!_disposed) lib = l;
    }).catchError((Object _) {});
  }

  void _onGlobalStyleChange() {
    if (_disposed || _customStylePinned) return;
    style = OrbStyleStore.current;
    notifyListeners();
  }

  void applyStyle(OrbStyleData next, {bool pin = false}) {
    style = next;
    _customStylePinned = pin;
    notifyListeners();
  }

  bool get speaking => phase == OrbPhase.speaking;
  double get lookX => gazeX + _jx;
  double get lookY => gazeY + _jy;

  double get offsetY =>
      face.oy + _bounceY + math.sin(time * 1.4) * 0.006 + (speaking ? math.sin(time * 13) * 0.005 : 0.0);
  double get scaleX => face.sx * breath * (1 + _bounceY * 0.3 + level * 0.03 - _pop * 0.035);
  double get scaleY => face.sy * breath * (1 - _bounceY * 0.5 + level * 0.045 + _pop * 0.06);

  double _s(String k, double d) => lib?.settings[k] ?? d;
  OrbFace _f(String n) => lib?.face(n) ?? OrbLibrary.neutralFace;

  void _setCues(List<_Cue> c, bool text) {
    _cues = c;
    _cueClock = 0;
    _cueText = text;
  }

  void _cue(String e, double d) => _setCues([_Cue(0, d, e)], false);

  _Cue? _activeCue() {
    for (final c in _cues) {
      if (_cueClock >= c.start && _cueClock < c.end) return c;
    }
    return null;
  }

  bool get _scriptOk => time >= _followUntil && !asleep && !furious && phase == OrbPhase.idle;

  void _after(double s, VoidCallback f) {
    _timers.add(_Timed(s, () {
      if (_scriptOk) f();
    }));
  }

  void _cancelScript() => _timers.clear();

  void _spawn(String kind) {
    final n = (kind == 'heart' || kind == 'spark') ? 3 : 1;
    for (var i = 0; i < n; i++) {
      final side = _rng.nextBool() ? 1.0 : -1.0;
      final x = side * (0.3 + _rng.nextDouble() * 0.14);
      final y = -0.16 - _rng.nextDouble() * 0.2;
      double vy = -0.13;
      double vx = side * 0.02;
      double life = 1.3 + _rng.nextDouble() * 0.4;
      double size = 0.05 + _rng.nextDouble() * 0.02;
      if (kind == 'exclaim' || kind == 'question') {
        vy = -0.03;
        vx = 0;
        size = 0.075;
        life = 1.5;
      } else if (kind == 'sweat') {
        vy = 0.09;
        vx = 0;
        size = 0.035;
        life = 1.3;
      } else if (kind == 'anger') {
        vy = 0;
        vx = 0;
        size = 0.06;
        life = 1.2;
      }
      particles.add(OrbParticle(kind, x, y, vx, vy, life, size, -i * 0.2));
    }
    if (particles.length > 14) particles.removeRange(0, particles.length - 14);
  }

  void _onCueStart(String name) {
    _pop = 1;
    final k = _emotes[name];
    if (k != null && _rng.nextDouble() < 0.85) _spawn(k);
  }

  void _wake() {
    asleep = false;
    idleFor = 0;
    _wokeAt = time;
    _cancelScript();
    _cue('surprised', 0.8);
    _bounceV = -1.8;
  }

  void _pickGaze() {
    if (_rng.nextDouble() < 0.55) {
      final s = _spots[_rng.nextInt(_spots.length)] as List;
      _gtx = (s[0] as num).toDouble();
      _gty = (s[1] as num).toDouble();
    } else {
      _gtx = _rng.nextDouble() * 1.8 - 0.9;
      _gty = _rng.nextDouble() * 1.0 - 0.6;
    }
  }

  void _pickCorner() {
    final s = _spots[_rng.nextInt(8)] as List;
    _gtx = (s[0] as num).toDouble();
    _gty = (s[1] as num).toDouble();
  }

  double _side() => _rng.nextBool() ? -1.0 : 1.0;

  void _idleAct() {
    final r = _rng.nextDouble();
    if (r < 0.16) {
      _pickGaze();
    } else if (r < 0.24) {
      _cue('curious', 1.6);
      _gtx = (0.55 + _rng.nextDouble() * 0.35) * _side();
      _gty = -0.35;
    } else if (r < 0.33) {
      _cue('happy', 1.5);
      _bounceV = -1.9;
    } else if (r < 0.39) {
      _wiggle = 1;
      _gtx = 0;
      _gty = -0.1;
    } else if (r < 0.45) {
      _bounceV = -1.5;
      _after(0.28, () => _bounceV = -1.2);
    } else if (r < 0.52) {
      _cue('wink', 1.1);
      _bounceV = 0.8;
      _gtx = 0.2 * _side();
      _gty = -0.05;
    } else if (r < 0.59) {
      _cue('laugh', 1.4);
      _bounceV = -1.9;
    } else if (r < 0.66) {
      _cue('hum', 2.0);
      _gtx = 0.35 * _side();
      _gty = -0.25;
      _after(0.9, () => _gtx = -_gtx);
    } else if (r < 0.72) {
      _cue('sarcastic', 1.6);
      _gtx = (0.65 + _rng.nextDouble() * 0.25) * _side();
      _gty = -0.05;
    } else if (r < 0.78) {
      _cue('love', 1.7);
      _bounceV = -1.3;
    } else if (r < 0.85) {
      _gtx = -0.9;
      _gty = -0.1;
      _after(0.55, () {
        _gtx = 0.9;
        _gty = -0.1;
      });
      _after(1.1, () {
        _gtx = 0;
        _gty = -0.5;
      });
      _after(1.7, () {
        _gtx = 0;
        _gty = 0;
      });
    } else if (r < 0.92) {
      _gtx = 0.85 * _side();
      _gty = 0.05;
      _after(0.75, () {
        _gtx = 0;
        _gty = 0;
        _cue('surprised', 0.75);
        _bounceV = -1.5;
      });
    } else if (r < 0.97) {
      _pickCorner();
      _after(0.75, _pickCorner);
      _after(1.5, _pickCorner);
    } else {
      _gtx = 0;
      _gty = 0;
    }
  }

  void bump(String kind) {
    switch (kind) {
      case 'hop':
        _bounceV = -1.9;
        break;
      case 'nod':
        _bounceV = 0.9;
        break;
      case 'wiggle':
        _wiggle = 1;
        break;
    }
  }

  void activity() {
    idleFor = 0;
    if (asleep) _wake();
  }

  void setPhase(OrbPhase p) {
    if (p == phase) {
      activity();
      return;
    }
    phase = p;
    _cancelScript();
    activity();
    if (!_cueText) _setCues([], false);
  }

  void setSpeaking(bool v) {
    if (v) {
      setPhase(OrbPhase.speaking);
    } else if (phase == OrbPhase.speaking) {
      setPhase(OrbPhase.idle);
    }
  }

  void pointerAt(Offset p, {bool down = false}) {
    if (asleep) {
      _wake();
      return;
    }
    idleFor = 0;
    _cancelScript();
    final c = center;
    if (c == null) return;
    final s = math.min(screen.width, screen.height) * 0.42;
    var dx = (p.dx - c.dx) / s;
    var dy = (p.dy - c.dy) / s;
    final d = math.sqrt(dx * dx + dy * dy);
    if (d > 1) {
      dx /= d;
      dy /= d;
    }
    _gtx = dx.clamp(-0.95, 0.95).toDouble();
    _gty = dy.clamp(-0.7, 0.42).toDouble();
    _followUntil = time + 4.5;
    if (down) notice = 1;
  }

  void lookAt(Offset p) => pointerAt(p);

  void play(String expr, {int ms = 1200}) {
    activity();
    _cancelScript();
    _cue(expr, ms / 1000);
  }

  void playChain(List<OrbStep> steps) {
    activity();
    _cancelScript();
    final cues = <_Cue>[];
    var t = 0.0;
    for (final s in steps) {
      cues.add(_Cue(t, t + s.ms / 1000, s.e));
      t += s.ms / 1000;
    }
    _setCues(cues, false);
  }

  void reactToText(String text, {int? speechMs}) {
    activity();
    final l = lib;
    if (l == null) return;
    final m = l.match(text);
    if (m.isEmpty) return;
    _cancelScript();
    final total = (speechMs ?? text.length * 62) / 1000;
    final len = math.max(1, OrbLibrary.norm(text).length);
    final cues = <_Cue>[];
    var cursor = 0.0;
    for (final x in m) {
      var t = math.max(cursor, x.pos / len * total);
      for (final s in x.chain) {
        final d = s.ms / 1000;
        cues.add(_Cue(t, t + d, s.e));
        t += d;
      }
      cursor = t;
    }
    _setCues(cues, true);
  }

  void poke() {
    if (asleep) {
      _wake();
      return;
    }
    if (time - _wokeAt < 0.6) return;
    idleFor = 0;
    notice = 1;
    _cancelScript();
    if (furious) {
      _furyHold = _s('furyHold', 4);
      return;
    }
    anger += _s('angerPerTap', 0.17);
    if (anger >= 1) {
      anger = 1;
      furious = true;
      _furyHold = _s('furyHold', 4);
      _setCues([], false);
      _shake = 1;
      _bounceV = -2.4;
      _spawn('anger');
      return;
    }
    if (anger < 0.35) {
      final choices = ['happy', 'joy', 'wink', 'love'];
      final n = choices[_rng.nextInt(choices.length)];
      if (!_cueText) _cue(n, 1.0);
      _bounceV = -1.9;
    } else {
      if (!_cueText) _setCues([], false);
      _shake = math.max(_shake, 0.3 + anger * 0.5);
      _bounceV = -0.7;
      if (anger > 0.6) _spawn('anger');
    }
  }

  void tick(double dt) {
    if (dt <= 0) return;
    if (dt > 0.1) dt = 0.1;
    time += dt;
    if (phase == OrbPhase.idle) {
      idleFor += dt;
    } else {
      idleFor = 0;
    }
    final sleepAfter = _s('sleepAfter', 60);
    if (!asleep && !furious && phase == OrbPhase.idle && idleFor > sleepAfter) {
      asleep = true;
      _cancelScript();
      _setCues([], false);
    }
    if (furious) {
      _furyHold -= dt;
      _furyEmit -= dt;
      if (_furyEmit <= 0) {
        _furyEmit = 1.1;
        _spawn('anger');
      }
      if (_furyHold <= 0) {
        furious = false;
        anger = _s('furyRecover', 0.55);
      }
    } else if (anger > 0) {
      anger = math.max(0.0, anger - _s('angerDecay', 0.14) * dt);
    }
    if (_cues.isNotEmpty) {
      _cueClock += dt;
      if (_cueClock > _cues.last.end) _setCues([], false);
    }
    if (_timers.isNotEmpty) {
      final due = <_Timed>[];
      for (final t in _timers) {
        t.left -= dt;
        if (t.left <= 0) due.add(t);
      }
      if (due.isNotEmpty) {
        _timers.removeWhere(due.contains);
        for (final t in due) {
          t.fn();
        }
      }
    }

    final following = time < _followUntil;
    if (following) {
      _wasFollowing = true;
    } else if (_wasFollowing) {
      _wasFollowing = false;
      _pickGaze();
      _idleIn = 0.8 + _rng.nextDouble() * 1.2;
    }
    if (!following) {
      if (asleep) {
        _gtx = 0;
        _gty = 0.35;
      } else if (phase == OrbPhase.thinking) {
        _gtx = -0.3;
        _gty = -0.5;
      } else if (phase == OrbPhase.listening) {
        _gtx = 0;
        _gty = -0.08;
      } else if (phase == OrbPhase.speaking) {
        _speakLookIn -= dt;
        if (_speakLookIn <= 0) {
          _speakLookIn = 1.1 + _rng.nextDouble() * 1.8;
          _gtx = (_rng.nextDouble() - 0.5) * 0.8;
          _gty = (_rng.nextDouble() - 0.5) * 0.45 - 0.05;
        }
      }
    }
    if (lib != null &&
        phase == OrbPhase.idle &&
        !asleep &&
        !furious &&
        !following &&
        _cues.isEmpty &&
        _timers.isEmpty &&
        anger < 0.25) {
      _idleIn -= dt;
      if (_idleIn <= 0) {
        _idleIn = _s('idleMin', 1.0) + _rng.nextDouble() * _s('idleSpan', 2.0);
        _idleAct();
      }
    }

    _blinkIn -= dt;
    if (_blinkIn <= 0 && _blinkP < 0) {
      _blinkP = 0;
      _blinkIn = _rng.nextDouble() < 0.18 ? 0.3 : 1.9 + _rng.nextDouble() * 2.8;
    }
    var open = 1.0;
    if (_blinkP >= 0) {
      _blinkP += dt / 0.15;
      if (_blinkP >= 1) {
        _blinkP = -1;
      } else {
        open = 1 - math.sin(_blinkP * math.pi) * 0.94;
      }
    }
    blink = asleep ? 1.0 : open;

    final cue = _activeCue();
    final cueName = cue?.e;
    if (cueName != _lastCue) {
      _lastCue = cueName;
      if (cueName != null) _onCueStart(cueName);
    }
    if (cueName == 'scared') _shake = math.max(_shake, 0.3);

    OrbFace target;
    if (asleep) {
      target = _f('sleep');
    } else if (furious) {
      target = _f('furious');
    } else {
      if (cue != null) {
        target = _f(cue.e);
      } else if (phase == OrbPhase.thinking) {
        target = _f('think');
      } else if (phase == OrbPhase.listening) {
        target = _f('curious');
      } else if (phase == OrbPhase.speaking) {
        target = _f('talk');
      } else {
        var base = _f('neutral');
        if (anger > 0.02) {
          base = anger < 0.5
              ? OrbFace.mix(base, _f('annoyed'), anger / 0.5)
              : OrbFace.mix(_f('annoyed'), _f('angry'), (anger - 0.5) / 0.5);
        } else {
          final d = ((idleFor - sleepAfter * 0.82) / (sleepAfter * 0.18)).clamp(0.0, 1.0).toDouble();
          if (d > 0) base = OrbFace.mix(base, _f('drowsy'), d);
        }
        target = base;
      }
    }
    final k = 1 - math.exp(-dt * (asleep ? 4.0 : (furious ? 16.0 : 14.0)));
    for (var i = 0; i < face.v.length; i++) {
      face.v[i] += (target.v[i] - face.v[i]) * k;
    }

    final gk = following ? 140.0 : 28.0;
    final gc = following ? 16.0 : 9.0;
    _gvx += ((_gtx - gazeX) * gk - _gvx * gc) * dt;
    _gvy += ((_gty - gazeY) * gk - _gvy * gc) * dt;
    gazeX += _gvx * dt;
    gazeY += _gvy * dt;

    _jIn -= dt;
    if (_jIn <= 0) {
      _jIn = 0.3 + _rng.nextDouble() * 0.9;
      final amp = asleep ? 0.0 : 1.0;
      _jtx = (_rng.nextDouble() - 0.5) * 0.12 * amp;
      _jty = (_rng.nextDouble() - 0.5) * 0.08 * amp;
    }
    _jvx += ((_jtx - _jx) * 220 - _jvx * 22) * dt;
    _jvy += ((_jty - _jy) * 220 - _jvy * 22) * dt;
    _jx += _jvx * dt;
    _jy += _jvy * dt;

    notice = math.max(0.0, notice - dt * 2.2);
    _pop = math.max(0.0, _pop - dt * 3.2);
    _wiggle = math.max(0.0, _wiggle - dt / 0.9);
    tiltExtra = math.sin(time * 26) * 0.1 * _wiggle;
    sway = (math.sin(time * 0.7) * 0.014 + math.sin(time * 1.9) * 0.007) * (asleep ? 0.4 : 1.0);

    if (speaking) {
      _levelIn -= dt;
      if (_levelIn <= 0) {
        _levelIn = 0.07 + _rng.nextDouble() * 0.11;
        _levelTarget = _rng.nextDouble() < 0.22 ? 0.08 : 0.3 + _rng.nextDouble() * 0.7;
      }
      level += (_levelTarget - level) * (1 - math.exp(-dt * 18));
    } else {
      level += (0 - level) * (1 - math.exp(-dt * 10));
    }

    if (phase == OrbPhase.thinking) {
      _symT += dt;
      if (_symT >= 0.1) {
        _symT = 0;
        for (var i = 0; i < symbols.length; i++) {
          symbols[i] = _rng.nextInt(8);
        }
      }
    }

    if (particles.isNotEmpty) {
      for (final p in particles) {
        p.age += dt;
        if (p.age >= 0) {
          p.x += p.vx * dt;
          p.y += p.vy * dt;
        }
      }
      particles.removeWhere((p) => p.age > p.life);
    }

    _bounceV += (-190 * _bounceY - 15 * _bounceV) * dt;
    _bounceY += _bounceV * dt;
    if (furious) {
      _shake = math.max(_shake, 0.4);
    } else {
      _shake = math.max(0.0, _shake - dt * 1.6);
    }
    shakeX = math.sin(time * 55) * 0.014 * math.max(_shake, face.sh);
    breath = 1 + (asleep ? 0.03 : 0.018) * math.sin(time * (asleep ? 1.05 : 1.3));
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    OrbStyleStore.version.removeListener(_onGlobalStyleChange);
    super.dispose();
  }
}
