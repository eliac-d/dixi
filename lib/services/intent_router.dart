static Future<String> _fallbackChat(
  List<ChatMsg> history,
  void Function(String status) onStatus,
) async {
  onStatus('Pensando...');
  try {
    final rawReply = await ApiService.sendChat(history);
    final tag = ActionService.extractTag(rawReply);
    if (tag == null) return rawReply;

    final labelMap = JsonMap.from(
      (_config?['actionLabels'] as Map?)?[tag.command] as Map? ?? {},
    );
    final targetDisplay = tag.value;
    onStatus(
      _fill((labelMap['status'] ?? 'Ejecutando...').toString(), targetDisplay),
    );
    final ok =
        await ActionService.execute(tag.command, target: targetDisplay);
    final cleanReply = ActionService.stripTags(rawReply);
    if (ok) {
      if (cleanReply.isNotEmpty) return cleanReply;
      return _fill(
          (labelMap['success'] ?? 'Listo.').toString(), targetDisplay);
    }
    return _fill(
        (labelMap['error'] ?? 'No pude completar esa acción.').toString(),
        targetDisplay);
  } catch (e) {
    final msg = e.toString().replaceFirst('Exception: ', '').trim();
    final lower = msg.toLowerCase();
    if (lower.contains('modelo local') || lower.contains('sin conexión')) {
      return msg;
    }
    return 'No tengo conexión ahora mismo y no reconocí esa orden.';
  }
}