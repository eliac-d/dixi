import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'orb_data.dart';

enum OrbPhase { idle, listening, thinking, speaking }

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
  static const List<List<double>> _spots = [
    [-1, -0.8], [1, -0.8], [-1, 0.8], [1, 0.8],
    [-1, 0.1], [1, 0.1], [0, -0.9], [0, 0.9],
    [-0.8, 0.7], [0.8, 0.7], [0, 0.7], [-0.6, 0.5], [0.6, 0.5], [0, 0],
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
  double _idleIn = 1.2;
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
  double _jIn = 0.6;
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

  OrbController() {
    OrbLibrary.load().then((l) {
      if (!_disposed) lib = l;
    }).catchError((Object e) {
      debugPrint('Orb: $e');
    });
  }

  bool get speaking => phase == OrbPhase.speaking;
  double get lookX => gazeX + _jx;
  double get lookY => gazeY + _jy;

  double get offsetY =>
      face.oy + _bounceY + math.sin(time * 1.1) * 0.004 + (speaking ? math.sin(time * 13) * 0.005 : 0.0);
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
    if (k != null && _rng.nextDouble() < 0.9) _spawn(k);
  }

  void _wake() {
    asleep = false;
    idleFor = 0;
    _wokeAt = time;
    _cancelScript();
    _cue('surprised', 0.9);
    _bounceV = -1.8;
  }

  void _pickGaze() {
    if (_rng.nextDouble() < 0.55) {
      final s = _spots[_rng.nextInt(_spots.length)];
      _gtx = s[0];
      _gty = s[1];
    } else {
      _gtx = _rng.nextDouble() * 2 - 1;
      _gty = _rng.nextDouble() * 1.3 - 0.6;
    }
  }

  void _pickCorner() {
    final s = _spots[_rng.nextInt(8)];
    _gtx = s[0];
    _gty = s[1];
  }

  double _side() => _rng.nextBool() ? -1.0 : 1.0;

  void _idleAct() {
    final r = _rng.nextDouble();
    if (r < 0.16) {
      _pickGaze();
    } else if (r < 0.23) {
      _cue('sarcastic', 1.9);
      _gtx = (0.6 + _rng.nextDouble() * 0.3) * _side();
      _gty = -0.1;
    } else if (r < 0.30) {
      _cue('happy', 1.5);
      _bounceV = -1.9;
    } else if (r < 0.34) {
      _wiggle = 1;
    } else if (r < 0.38) {
      _bounceV = 0.9;
    } else if (r < 0.44) {
      _cue('curious', 1.7);
      _gtx = (_rng.nextDouble() - 0.5) * 1.2;
      _gty = -0.45;
    } else if (r < 0.47) {
      _cue('sleepy', 1.4);
      _gtx = 0;
      _gty = 0.5;
    } else if (r < 0.51) {
      _cue('surprised', 0.9);
      _bounceV = -1.2;
    } else if (r < 0.56) {
      _cue('love', 1.8);
    } else if (r < 0.60) {
      _cue('wink', 1.1);
      _bounceV = 0.9;
    } else if (r < 0.64) {
      _cue('laugh', 1.4);
      _bounceV = -1.9;
    } else if (r < 0.70) {
      _gtx = -1;
      _gty = -0.1;
      _after(0.7, () {
        _gtx = 1;
        _gty = -0.1;
      });
      _after(1.4, () {
        _gtx = 0;
        _gty = -0.8;
      });
      _after(2.1, () {
        _gtx = 0;
        _gty = 0;
      });
    } else if (r < 0.75) {
      _gtx = 0.9 * _side();
      _gty = 0.1;
      _after(0.9, () {
        _gtx = 0;
        _gty = 0;
        _cue('surprised', 0.8);
        _bounceV = -1.4;
      });
    } else if (r < 0.79) {
      _cue('scared', 1.3);
    } else if (r < 0.84) {
      _cue('hum', 2.2);
      _gtx = 0.3 * _side();
      _gty = -0.2;
    } else if (r < 0.89) {
      _cue('drowsy', 2.4);
      _gtx = -0.5 * _side();
      _gty = 0.55;
      _after(1.2, () {
        _gtx = -_gtx;
      });
    } else if (r < 0.95) {
      _pickCorner();
      _after(0.9, _pickCorner);
      _after(1.8, _pickCorner);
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
    _gtx = dx;
    _gty = dy;
    _followUntil = time + 6.5;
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
      final n = _rng.nextDouble() < 0.12 ? 'love' : (_rng.nextBool() ? 'happy' : 'joy');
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
    final sleepAfter = _s('sleepAfter', 50);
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
      _idleIn = 1.0 + _rng.nextDouble() * 1.5;
    }
    if (!following) {
      if (asleep) {
        _gtx = 0;
        _gty = 0.6;
      } else if (phase == OrbPhase.thinking) {
        _gtx = -0.3;
        _gty = -0.55;
      } else if (phase == OrbPhase.listening) {
        _gtx = 0;
        _gty = 0;
      } else if (phase == OrbPhase.speaking) {
        _speakLookIn -= dt;
        if (_speakLookIn <= 0) {
          _speakLookIn = 1.4 + _rng.nextDouble() * 2.2;
          _gtx = (_rng.nextDouble() - 0.5) * 0.7;
          _gty = (_rng.nextDouble() - 0.5) * 0.45;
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
        _idleIn = _s('idleMin', 1.3) + _rng.nextDouble() * _s('idleSpan', 2.4);
        _idleAct();
      }
    }

    _blinkIn -= dt;
    if (_blinkIn <= 0 && _blinkP < 0) {
      _blinkP = 0;
      _blinkIn = _rng.nextDouble() < 0.15 ? 0.35 : 2.2 + _rng.nextDouble() * 3.2;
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
          final d = ((idleFor - sleepAfter * 0.7) / (sleepAfter * 0.3)).clamp(0.0, 1.0).toDouble();
          if (d > 0) base = OrbFace.mix(base, _f('drowsy'), d);
        }
        target = base;
      }
    }
    final k = 1 - math.exp(-dt * (asleep ? 4.0 : (furious ? 16.0 : 13.0)));
    for (var i = 0; i < face.v.length; i++) {
      face.v[i] += (target.v[i] - face.v[i]) * k;
    }

    final gk = following ? 130.0 : 24.0;
    final gc = following ? 16.0 : 9.0;
    _gvx += ((_gtx - gazeX) * gk - _gvx * gc) * dt;
    _gvy += ((_gty - gazeY) * gk - _gvy * gc) * dt;
    gazeX += _gvx * dt;
    gazeY += _gvy * dt;

    _jIn -= dt;
    if (_jIn <= 0) {
      _jIn = 0.35 + _rng.nextDouble() * 1.1;
      final amp = asleep ? 0.0 : 1.0;
      _jtx = (_rng.nextDouble() - 0.5) * 0.14 * amp;
      _jty = (_rng.nextDouble() - 0.5) * 0.1 * amp;
    }
    _jvx += ((_jtx - _jx) * 220 - _jvx * 22) * dt;
    _jvy += ((_jty - _jy) * 220 - _jvy * 22) * dt;
    _jx += _jvx * dt;
    _jy += _jvy * dt;

    notice = math.max(0.0, notice - dt * 2.2);
    _pop = math.max(0.0, _pop - dt * 3.2);
    _wiggle = math.max(0.0, _wiggle - dt / 0.9);
    tiltExtra = math.sin(time * 26) * 0.1 * _wiggle;
    sway = (math.sin(time * 0.6) * 0.012 + math.sin(time * 1.7) * 0.006) * (asleep ? 0.4 : 1.0);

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
    breath = 1 + (asleep ? 0.03 : 0.016) * math.sin(time * (asleep ? 1.05 : 1.2));
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
