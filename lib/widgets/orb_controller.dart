import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'orb_data.dart';

class OrbFace {
  static const List<String> keys = [
    'ew', 'eh', 'sp', 'ey', 'lx', 'ly', 'cl', 'cr', 'lid', 'brow',
    'smile', 'heart', 'tilt', 'sx', 'sy', 'oy', 'tint', 'zz',
  ];
  static const List<double> _base = [
    0.092, 0.2, 0.154, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0,
  ];

  final List<double> v;
  OrbFace(this.v);

  factory OrbFace.neutral() => OrbFace(List<double>.of(_base));

  factory OrbFace.fromMap(Map<String, dynamic> m) {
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

class OrbLibrary {
  final Map<String, OrbFace> faces;
  final List<String> idle;
  final List<_Rule> _rules;
  final Map<String, double> settings;

  OrbLibrary._(this.faces, this.idle, this._rules, this.settings);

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
    } catch (e) {
      debugPrint('Orb: JSON inválido, usando el integrado: $e');
      lib = _parse(orbDefaultJson);
    }
    return _cache = lib;
  }

  static OrbLibrary _parse(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final faces = <String, OrbFace>{};
    ((j['faces'] as Map<String, dynamic>?) ?? {}).forEach((k, v) {
      faces[k] = OrbFace.fromMap(Map<String, dynamic>.from(v as Map));
    });
    final idle = ((j['idle'] as List?) ?? []).map((e) => e.toString()).toList();
    final rules = <_Rule>[];
    for (final r in ((j['rules'] as List?) ?? [])) {
      final m = r as Map<String, dynamic>;
      final words = [for (final w in (m['words'] as List)) norm(w.toString())];
      final chain = [
        for (final s in (m['chain'] as List)) OrbStep(s['e'] as String, (s['ms'] as num).toInt()),
      ];
      rules.add(_Rule(words, chain));
    }
    final settings = <String, double>{};
    ((j['settings'] as Map<String, dynamic>?) ?? {}).forEach((k, v) {
      if (v is num) settings[k] = v.toDouble();
    });
    return OrbLibrary._(faces, idle, rules, settings);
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
  OrbLibrary? lib;
  final math.Random _rng = math.Random();
  final OrbFace face = OrbFace.neutral();
  double time = 0;
  double breath = 1;
  double blink = 1;
  double shakeX = 0;
  bool speaking = false;
  bool asleep = false;
  bool furious = false;
  double anger = 0;
  double idleFor = 0;
  double _furyHold = 0;
  double _bounceY = 0;
  double _bounceV = 0;
  double _shake = 0;
  double _blinkIn = 2.5;
  double _blinkP = -1;
  double _idleIn = 2;
  double _cueClock = 0;
  bool _cueText = false;
  bool _disposed = false;
  List<_Cue> _cues = [];

  OrbController() {
    OrbLibrary.load().then((l) {
      if (!_disposed) lib = l;
    }).catchError((Object e) {
      debugPrint('Orb: $e');
    });
  }

  double get offsetY =>
      face.oy + _bounceY + math.sin(time * 1.1) * 0.004 + (speaking ? math.sin(time * 13) * 0.005 : 0.0);
  double get scaleX => face.sx * breath * (1 + _bounceY * 0.3);
  double get scaleY => face.sy * breath * (1 - _bounceY * 0.5);
  double get driftX => asleep ? 0.0 : (math.sin(time * 0.9) * 0.010 + math.sin(time * 2.3) * 0.004) * (furious ? 0.2 : 1.0);
  double get driftY => asleep ? 0.0 : (math.sin(time * 0.7 + 1.0) * 0.006 + math.sin(time * 1.9) * 0.002) * (furious ? 0.2 : 1.0);
  double get sway => asleep ? 0.0 : math.sin(time * 0.6) * 0.025;

  double _s(String k, double d) => lib?.settings[k] ?? d;

  OrbFace _f(String n) => lib?.face(n) ?? OrbLibrary.neutralFace;

  void _setCues(List<_Cue> c, bool text) {
    _cues = c;
    _cueClock = 0;
    _cueText = text;
  }

  _Cue? _activeCue() {
    for (final c in _cues) {
      if (_cueClock >= c.start && _cueClock < c.end) return c;
    }
    return null;
  }

  void activity() {
    idleFor = 0;
    if (asleep) {
      asleep = false;
      _setCues([const _Cue(0, 0.7, 'surprised')], false);
    }
  }

  void setSpeaking(bool v) {
    speaking = v;
    if (v) activity();
  }

  void play(String expr, {int ms = 1200}) {
    activity();
    _setCues([_Cue(0, ms / 1000, expr)], false);
  }

  void playChain(List<OrbStep> steps) {
    activity();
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
      asleep = false;
      idleFor = 0;
      _setCues([const _Cue(0, 0.7, 'surprised'), const _Cue(0.7, 1.8, 'happy')], false);
      _bounceV = -1.8;
      return;
    }
    idleFor = 0;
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
      return;
    }
    if (anger < 0.35) {
      final n = _rng.nextDouble() < 0.12 ? 'love' : (_rng.nextBool() ? 'happy' : 'joy');
      if (!_cueText) _setCues([_Cue(0, 1.0, n)], false);
      _bounceV = -1.9;
    } else {
      if (!_cueText) _setCues([], false);
      _shake = math.max(_shake, 0.3 + anger * 0.5);
      _bounceV = -0.7;
    }
  }

  void tick(double dt) {
    if (dt <= 0) return;
    if (dt > 0.1) dt = 0.1;
    time += dt;
    if (speaking) {
      idleFor = 0;
    } else {
      idleFor += dt;
    }
    final sleepAfter = _s('sleepAfter', 30);
    if (!asleep && !furious && !speaking && idleFor > sleepAfter) {
      asleep = true;
      _setCues([], false);
    }
    if (furious) {
      _furyHold -= dt;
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
    final l = lib;
    if (l != null &&
        l.idle.isNotEmpty &&
        !asleep &&
        !furious &&
        !speaking &&
        _cues.isEmpty &&
        anger < 0.25) {
      _idleIn -= dt;
      if (_idleIn <= 0) {
        _idleIn = 2.5 + _rng.nextDouble() * 3.5;
        _setCues([_Cue(0, 1.2 + _rng.nextDouble(), l.idle[_rng.nextInt(l.idle.length)])], false);
        if (_rng.nextDouble() < 0.3) _bounceV = -0.9;
      }
    }
    _blinkIn -= dt;
    if (_blinkIn <= 0 && _blinkP < 0) {
      _blinkP = 0;
      _blinkIn = _rng.nextDouble() < 0.15 ? 0.35 : 2.5 + _rng.nextDouble() * 3.5;
    }
    var open = 1.0;
    if (_blinkP >= 0) {
      _blinkP += dt / 0.16;
      if (_blinkP >= 1) {
        _blinkP = -1;
      } else {
        open = 1 - math.sin(_blinkP * math.pi) * 0.93;
      }
    }
    blink = asleep ? 1.0 : open;

    OrbFace target;
    if (asleep) {
      target = _f('sleep');
    } else if (furious) {
      target = _f('furious');
    } else {
      final cue = _activeCue();
      if (cue != null) {
        target = _f(cue.e);
      } else {
        var base = _f('neutral');
        if (anger > 0.02) {
          base = anger < 0.5
              ? OrbFace.mix(base, _f('annoyed'), anger / 0.5)
              : OrbFace.mix(_f('annoyed'), _f('angry'), (anger - 0.5) / 0.5);
        } else {
          final d = ((idleFor - sleepAfter * 0.7) / (sleepAfter * 0.3)).clamp(0.0, 1.0).toDouble();
          if (d > 0) base = OrbFace.mix(base, _f('drowsy'), d);
        }
        target = base;
      }
    }
    final k = 1 - math.exp(-dt * (asleep ? 4.0 : (furious ? 16.0 : 12.0)));
    for (var i = 0; i < face.v.length; i++) {
      face.v[i] += (target.v[i] - face.v[i]) * k;
    }

    _bounceV += (-190 * _bounceY - 15 * _bounceV) * dt;
    _bounceY += _bounceV * dt;
    if (furious) {
      _shake = math.max(_shake, 0.4);
    } else {
      _shake = math.max(0.0, _shake - dt * 1.6);
    }
    shakeX = math.sin(time * 55) * 0.014 * _shake;
    breath = 1 + (asleep ? 0.03 : 0.016) * math.sin(time * (asleep ? 1.05 : 1.57));
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
