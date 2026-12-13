import 'dart:convert';
import 'package:flutter/services.dart';
import 'action_service.dart';
import 'api_service.dart';

typedef JsonMap = Map<String, dynamic>;
typedef ChatMsg = Map<String, String>;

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
    return out.replaceAll(RegExp(r'[¿?¡!.,]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _resolveAlias(String rawTarget, JsonMap aliases) {
    final norm = _normalize(rawTarget);
    if (aliases.containsKey(norm)) {
      return aliases[norm].toString();
    }
    final cleaned = norm
        .replaceFirst(RegExp(r'^(la|el|las|los)\s+'), '')
        .trim();
    if (aliases.containsKey(cleaned)) {
      return aliases[cleaned].toString();
    }
    if (cleaned.isEmpty) return '';
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }

  static String _fill(String template, String target) {
    return template.replaceAll('{target}', target).trim();
  }

  static String _formatDateTime() {
    final now = DateTime.now();
    const days = [
      'lunes',
      'martes',
      'miércoles',
      'jueves',
      'viernes',
      'sábado',
      'domingo',
    ];
    const months = [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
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
    final match = RegExp(r'\b(\d{1,2})(?::(\d{2}))?\s*(am|pm|de la manana|de la tarde|de la noche)?\b')
        .firstMatch(norm);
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
    final label = '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
    return (hour: hour, minute: minute, label: label);
  }

  static Future<String> process({
    required String userText,
    required List<ChatMsg> history,
    required void Function(String status) onStatus,
  }) async {
    final config = await _loadConfig();
    final intents = (config['intents'] as List?) ?? [];
    final aliases = JsonMap.from((config['appAliases'] as Map?) ?? {});
    final actionLabels = JsonMap.from((config['actionLabels'] as Map?) ?? {});
    final norm = _normalize(userText);

    for (final item in intents) {
      if (item is! Map) continue;
      final keywords = ((item['keywords'] as List?) ?? []).map((e) => e.toString()).toList();
      final action = (item['action'] ?? '').toString();
      final extractTarget = item['extractTarget'] == true;
      final parser = item['parser']?.toString();
      final params = JsonMap.from((item['params'] as Map?) ?? {});

      String? matchedKw;
      for (final kw in keywords) {
        if (extractTarget) {
          if (norm.startsWith('$kw ') || norm == kw) {
            matchedKw = kw;
            break;
          }
        } else {
          if (norm.contains(kw)) {
            matchedKw = kw;
            break;
          }
        }
      }
      if (matchedKw == null) continue;

      if (action == 'localDateTime') {
        onStatus((item['status'] ?? 'Consultando reloj...').toString());
        return _formatDateTime();
      }

      if (parser == 'timer') {
        final parsed = _parseTimer(norm);
        if (parsed == null) continue;
        onStatus((item['status'] ?? 'Ejecutando...').toString());
        final ok = await ActionService.execute(
          action,
          params: {'seconds': parsed.seconds, 'label': 'Orbit'},
        );
        return _fill(
          (ok ? item['success'] : item['error']).toString(),
          parsed.label,
        );
      }

      if (parser == 'alarm') {
        final parsed = _parseAlarm(norm);
        if (parsed == null) continue;
        onStatus((item['status'] ?? 'Ejecutando...').toString());
        final ok = await ActionService.execute(
          action,
          params: {'hour': parsed.hour, 'minute': parsed.minute, 'label': 'Orbit'},
        );
        return _fill(
          (ok ? item['success'] : item['error']).toString(),
          parsed.label,
        );
      }

      String target = '';
      if (extractTarget) {
        final after = norm.substring(matchedKw.length).trim();
        if (after.isEmpty) continue;
        target = action == 'openApp' ? _resolveAlias(after, aliases) : after;
      }

      onStatus(_fill((item['status'] ?? 'Ejecutando...').toString(), target));
      final ok = await ActionService.execute(action, params: params, target: target);
      return _fill((ok ? item['success'] : item['error']).toString(), target);
    }

    onStatus('Pensando...');
    final rawReply = await ApiService.sendChat(history);
    final tag = ActionService.extractTag(rawReply);
    if (tag == null) return rawReply;

    final labelMap = JsonMap.from(
      (actionLabels[tag.command] as Map?) ?? {},
    );
    final targetDisplay = tag.command == 'openApp'
        ? _resolveAlias(tag.value, aliases)
        : tag.value;

    onStatus(
      _fill(
        (labelMap['status'] ?? 'Ejecutando...').toString(),
        targetDisplay,
      ),
    );

    final ok = await ActionService.execute(tag.command, target: targetDisplay);
    final cleanReply = ActionService.stripTags(rawReply);
    if (ok) {
      if (cleanReply.isNotEmpty) return cleanReply;
      return _fill(
        (labelMap['success'] ?? 'Listo.').toString(),
        targetDisplay,
      );
    }
    return _fill(
      (labelMap['error'] ?? 'No pude completar esa acción.').toString(),
      targetDisplay,
    );
  }
}
