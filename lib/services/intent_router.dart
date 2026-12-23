import 'dart:convert';
import 'package:flutter/services.dart';
import 'action_service.dart';
import 'api_service.dart';
import 'permission_service.dart';

typedef JsonMap = Map<String, dynamic>;
typedef ChatMsg = Map<String, String>;

class _Candidate {
  final JsonMap intent;
  final double score;
  final bool verb;
  final bool object;
  final List<String> verbs;
  final List<String> objects;
  _Candidate({
    required this.intent,
    required this.score,
    required this.verb,
    required this.object,
    required this.verbs,
    required this.objects,
  });
}

class IntentRouter {
  static JsonMap? _config;

  static Future<JsonMap> _loadConfig() async {
    if (_config != null) return _config!;
    final raw = await rootBundle.loadString('assets/intents.json');
    _config = JsonMap.from(jsonDecode(raw) as Map);
    return _config!;
  }

  static String _normalize(String input) {
    const accents = 'áéíóúüñÁÉÍÓÚÜÑ';
    const plain = 'aeiouunAEIOUUN';
    var out = input.toLowerCase().trim();
    for (var i = 0; i < accents.length; i++) {
      out = out.replaceAll(accents[i], plain[i]);
    }
    return out
        .replaceAll(RegExp(r'[¿?¡!.,;:]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static List<String> _tokens(String norm) =>
      norm.isEmpty ? [] : norm.split(' ');

  static String _resolveAlias(String rawTarget, JsonMap aliases) {
    final norm = _normalize(rawTarget);
    if (aliases.containsKey(norm)) return aliases[norm].toString();
    final cleaned =
        norm.replaceFirst(RegExp(r'^(la|el|las|los)\s+'), '').trim();
    if (aliases.containsKey(cleaned)) return aliases[cleaned].toString();
    if (cleaned.isEmpty) return '';
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }

  static String _fill(String template, String target) =>
      template.replaceAll('{target}', target).trim();

  static String _formatDateTime() {
    final now = DateTime.now();
    const days = [
      'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'
    ];
    const months = [
      'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
      'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'
    ];
    final dayName = days[now.weekday - 1];
    final monthName = months[now.month - 1];
    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final period = now.hour >= 12 ? 'p. m.' : 'a. m.';
    final min = now.minute.toString().padLeft(2, '0');
    return 'Son las $hour12:$min $period del $dayName ${now.day} de $monthName de ${now.year}.';
  }

  static ({int seconds, String label})? _parseTimer(String norm) {
    final match = RegExp(
      r'(\d+)\s*(horas?|hrs?|h|minutos?|mins?|m|segundos?|segs?|s)\b',
    ).firstMatch(norm);
    if (match == null) return null;
    final amount = int.tryParse(match.group(1) ?? '') ?? 0;
    if (amount <= 0) return null;
    final unit = match.group(2) ?? 'm';
    if (unit.startsWith('h')) {
      return (seconds: amount * 3600, label: '$amount ${amount == 1 ? 'hora' : 'horas'}');
    }
    if (unit.startsWith('s')) {
      return (seconds: amount, label: '$amount ${amount == 1 ? 'segundo' : 'segundos'}');
    }
    return (seconds: amount * 60, label: '$amount ${amount == 1 ? 'minuto' : 'minutos'}');
  }

  static ({int hour, int minute, String label})? _parseAlarm(String norm) {
    final match = RegExp(
      r'\b(\d{1,2})(?::(\d{2}))?\s*(am|pm|de la manana|de la tarde|de la noche)?\b',
    ).firstMatch(norm);
    if (match == null) return null;
    var hour = int.tryParse(match.group(1) ?? '');
    final minute = int.tryParse(match.group(2) ?? '0') ?? 0;
    if (hour == null || hour > 23 || minute > 59) return null;
    final suffix = match.group(3) ?? '';
    if ((suffix.contains('pm') || suffix.contains('tarde') || suffix.contains('noche')) &&
        hour < 12) {
      hour += 12;
    } else if ((suffix.contains('am') || suffix.contains('manana')) && hour == 12) {
      hour = 0;
    }
    final label =
        '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
    return (hour: hour, minute: minute, label: label);
  }

  static List<String> _groupList(JsonMap groups, List<dynamic>? refs) {
    final out = <String>[];
    for (final r in refs ?? const []) {
      final key = r.toString();
      final list = (groups[key] as List?) ?? const [];
      for (final item in list) {
        out.add(_normalize(item.toString()));
      }
    }
    return out;
  }

  static bool _matchVerb(String norm, List<String> tokens, List<String> verbs) {
    for (final v in verbs) {
      if (v.isEmpty) continue;
      if (v.contains(' ')) {
        if (norm.contains(v)) return true;
      } else {
        for (final t in tokens) {
          if (t.endsWith('s') && !v.endsWith('s')) continue;
          if (t == v || t.startsWith(v)) return true;
        }
      }
    }
    return false;
  }

  static bool _matchObject(String norm, List<String> tokens, List<String> objects) {
    for (final o in objects) {
      if (o.isEmpty) continue;
      if (o.contains(' ')) {
        if (norm.contains(o)) return true;
      } else {
        if (tokens.any((t) => t == o || t.startsWith(o))) return true;
      }
    }
    return false;
  }

  static ({double score, bool verb, bool object}) _scoreIntent({
    required String norm,
    required List<String> tokens,
    required JsonMap intent,
    required JsonMap verbGroups,
    required JsonMap objectGroups,
  }) {
    final match = JsonMap.from((intent['match'] as Map?) ?? {});
    final verbs = _groupList(verbGroups, match['verbs'] as List?);
    final objects = _groupList(objectGroups, match['objects'] as List?);

    final verbOk = verbs.isEmpty ? false : _matchVerb(norm, tokens, verbs);
    final objectOk = objects.isEmpty ? true : _matchObject(norm, tokens, objects);

    double score = 0;
    if (verbs.isEmpty) {
      score = objectOk ? 0.4 : 0;
    } else if (objects.isEmpty) {
      score = verbOk ? 0.6 : 0;
    } else {
      if (verbOk && objectOk) {
        score = 1.0;
      } else if (!verbOk && objectOk) {
        score = 0.4;
      } else {
        score = 0;
      }
    }
    return (score: score, verb: verbOk, object: objectOk);
  }

  static String _extractTarget({
    required String norm,
    required List<String> verbs,
    required List<String> objects,
    required String action,
    required JsonMap aliases,
  }) {
    var s = norm;

    for (final v in verbs) {
      if (v.isEmpty) continue;
      if (v.contains(' ')) {
        if (s.contains(v)) {
          s = s.replaceFirst(v, ' ').trim();
          break;
        }
      } else {
        final parts = s.split(' ');
        final idx = parts.indexWhere((t) => t.startsWith(v));
        if (idx >= 0) {
          parts.removeAt(idx);
          s = parts.join(' ').trim();
          break;
        }
      }
    }

    const prefixes = [
      'a la', 'al', 'a', 'la', 'el', 'los', 'las', 'de', 'del', 'en',
      'por', 'para', 'mi', 'mis', 'un', 'una', 'numero', 'telefono',
      'contacto', 'aplicacion de', 'app de', 'la aplicacion de', 'la app de'
    ];

    bool changed = true;
    while (changed) {
      changed = false;
      for (final p in prefixes) {
        if (s.startsWith('$p ')) {
          s = s.substring(p.length + 1).trim();
          changed = true;
          break;
        }
        if (s == p) {
          s = '';
          changed = true;
          break;
        }
      }
    }

    for (final o in objects) {
      if (o.isEmpty) continue;
      if (o.contains(' ')) {
        s = s.replaceAll(o, ' ').trim();
      } else {
        final parts = s.split(' ');
        parts.removeWhere((t) => t == o || t.startsWith(o));
        s = parts.join(' ').trim();
      }
    }

    changed = true;
    while (changed) {
      changed = false;
      for (final p in prefixes) {
        if (s.startsWith('$p ')) {
          s = s.substring(p.length + 1).trim();
          changed = true;
          break;
        }
        if (s == p) {
          s = '';
          changed = true;
          break;
        }
      }
    }

    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.isEmpty) return '';
    if (action == 'openApp') return _resolveAlias(s, aliases);
    return s;
  }

  static bool _hasTimeKeyword(String norm) {
    final tokens = _tokens(norm);
    const keys = {
      'hora', 'horas', 'tiempo', 'fecha', 'dia', 'dias', 'mes', 'ano', 'anio',
      'hoy', 'ahora', 'reloj', 'calendario', 'semana', 'manana'
    };
    return tokens.any((t) => keys.contains(t));
  }

  static Future<String> process({
    required String userText,
    required List<ChatMsg> history,
    required void Function(String status) onStatus,
    void Function(String text)? onToken,
  }) async {
    final config = await _loadConfig();
    final intents = (config['intents'] as List?) ?? [];
    final aliases = JsonMap.from((config['appAliases'] as Map?) ?? {});
    final verbGroups = JsonMap.from((config['verbGroups'] as Map?) ?? {});
    final objectGroups = JsonMap.from((config['objectGroups'] as Map?) ?? {});
    final fillers = ((config['fillers'] as List?) ?? [])
        .map((e) => _normalize(e.toString()))
        .where((e) => e.isNotEmpty)
        .toSet();

    final norm = _normalize(userText);
    final allTokens = _tokens(norm);
    final tokens = allTokens.where((t) => !fillers.contains(t)).toList();

    _Candidate? best;

    for (final item in intents) {
      if (item is! Map) continue;
      final intent = JsonMap.from(item);
      final action = (intent['action'] ?? '').toString();
      final parser = intent['parser']?.toString();
      final match = JsonMap.from((intent['match'] as Map?) ?? {});

      final sc = _scoreIntent(
        norm: norm,
        tokens: tokens,
        intent: intent,
        verbGroups: verbGroups,
        objectGroups: objectGroups,
      );

      final verbs = _groupList(verbGroups, match['verbs'] as List?);
      final objects = _groupList(objectGroups, match['objects'] as List?);

      if (parser == 'timer' || parser == 'alarm') {
        if (sc.score >= 0.4) {
          if (parser == 'timer') {
            final parsed = _parseTimer(norm);
            if (parsed != null) {
              onStatus((intent['status'] ?? 'Ejecutando...').toString());
              final ok = await ActionService.execute(
                action,
                params: {'seconds': parsed.seconds, 'label': 'Orbit'},
              );
              return _fill((ok ? intent['success'] : intent['error']).toString(), parsed.label);
            }
          } else {
            final parsed = _parseAlarm(norm);
            if (parsed != null) {
              onStatus((intent['status'] ?? 'Ejecutando...').toString());
              final ok = await ActionService.execute(
                action,
                params: {'hour': parsed.hour, 'minute': parsed.minute, 'label': 'Orbit'},
              );
              return _fill((ok ? intent['success'] : intent['error']).toString(), parsed.label);
            }
          }
        }
        continue;
      }

      if (sc.score <= 0) continue;

      final cand = _Candidate(
        intent: intent,
        score: sc.score,
        verb: sc.verb,
        object: sc.object,
        verbs: verbs,
        objects: objects,
      );

      if (best == null ||
          cand.score > best.score ||
          (cand.score == best.score && cand.objects.length > best.objects.length)) {
        best = cand;
      }
    }

    if (best == null || best.score < 0.45) {
      return _fallbackChat(history, onStatus, onToken: onToken);
    }

    final minScore = ((best.intent['match'] as Map?)?['minScore'] as num?)?.toDouble() ?? 0.7;
    if (best.score < minScore) {
      return _fallbackChat(history, onStatus, onToken: onToken);
    }

    final action = (best.intent['action'] ?? '').toString();
    final params = JsonMap.from((best.intent['params'] as Map?) ?? {});
    final extractTarget = best.intent['extractTarget'] == true;

    if (action == 'localDateTime') {
      if (!_hasTimeKeyword(norm)) {
        return _fallbackChat(history, onStatus, onToken: onToken);
      }
      onStatus((best.intent['status'] ?? 'Consultando...').toString());
      return _formatDateTime();
    }

    if (action == 'getBattery') {
      onStatus((best.intent['status'] ?? 'Consultando batería...').toString());
      final battery = await ActionService.getBattery();
      return _fill(
        (battery != null ? best.intent['success'] : best.intent['error']).toString(),
        battery ?? '',
      );
    }

    String target = '';
    if (extractTarget) {
      target = _extractTarget(
        norm: norm,
        verbs: best.verbs,
        objects: best.objects,
        action: action,
        aliases: aliases,
      );
      if (target.isEmpty && action != 'openMaps') {
        return '¿A quién o qué quieres que me refiera?';
      }
    }

    if (action == 'dialPhoneDirect') {
      final lowerTarget = target.toLowerCase();
      const q = ['como', 'que', 'cual', 'cuando', 'donde', 'quien', 'cuanto'];
      if (q.any((w) => lowerTarget == w || lowerTarget.startsWith('$w '))) {
        return _fallbackChat(history, onStatus, onToken: onToken);
      }
      final okPhone = await PermissionService.ensureCallPhone();
      if (!okPhone) return 'Necesito permiso de teléfono para llamar.';
      final isDigits = RegExp(r'^[0-9+\s-]{5,}$').hasMatch(target);
      if (!isDigits) {
        await PermissionService.ensureContacts();
      }
    } else if (action == 'takePhoto') {
      final okCam = await PermissionService.ensureCamera();
      if (!okCam) return 'Necesito permiso de cámara para tomar la foto.';
    }

    onStatus(_fill((best.intent['status'] ?? 'Ejecutando...').toString(), target));
    final ok = await ActionService.execute(action, params: params, target: target);
    final baseMsg = _fill((ok ? best.intent['success'] : best.intent['error']).toString(), target);
    if (ok && action == 'takePhoto' && ActionService.lastPhotoPath != null && ActionService.lastPhotoPath!.isNotEmpty) {
      final path = ActionService.lastPhotoPath!;
      ActionService.lastPhotoPath = null;
      return '$baseMsg\n\n[file://$path]';
    }
    return baseMsg;
  }

  static Future<String> _fallbackChat(
    List<ChatMsg> history,
    void Function(String status) onStatus, {
    void Function(String text)? onToken,
  }) async {
    onStatus('Pensando...');
    try {
      final rawReply = await ApiService.sendChat(history, onToken: onToken);
      final tag = ActionService.extractTag(rawReply);
      if (tag == null) return rawReply;

      final labelMap = JsonMap.from((_config?['actionLabels'] as Map?)?[tag.command] as Map? ?? {});
      final targetDisplay = tag.value;
      onStatus(_fill((labelMap['status'] ?? 'Ejecutando...').toString(), targetDisplay));
      final ok = await ActionService.execute(tag.command, target: targetDisplay);
      final cleanReply = ActionService.stripTags(rawReply);
      if (ok) {
        final msg = cleanReply.isNotEmpty
            ? cleanReply
            : _fill((labelMap['success'] ?? 'Listo.').toString(), targetDisplay);
        if (tag.command == 'takePhoto' && ActionService.lastPhotoPath != null && ActionService.lastPhotoPath!.isNotEmpty) {
          final path = ActionService.lastPhotoPath!;
          ActionService.lastPhotoPath = null;
          return '$msg\n\n[file://$path]';
        }
        return msg;
      }
      return _fill((labelMap['error'] ?? 'No pude completar esa acción.').toString(), targetDisplay);
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '').trim();
      final lower = msg.toLowerCase();
      if (lower.contains('modelo local') ||
          lower.contains('sin conexión') ||
          lower.contains('memoria') ||
          lower.contains('tiempo') ||
          lower.contains('tardó') ||
          lower.contains('usuario no autenticado') ||
          lower.contains('missingplugin') ||
          lower.contains('error ')) {
        return msg;
      }
      if (msg.isNotEmpty) {
        return 'No pude responder ahora mismo: $msg';
      }
      return 'No tengo conexión ahora mismo y no reconocí esa orden.';
    }
  }
}
