import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class ChatConversation {
  final String id;
  final String title;
  final int updated;
  final List<Map<String, String>> messages;

  const ChatConversation({
    required this.id,
    required this.title,
    required this.updated,
    required this.messages,
  });

  factory ChatConversation.fromJson(Map<String, dynamic> j) {
    return ChatConversation(
      id: j['id'].toString(),
      title: (j['title'] ?? 'Chat').toString(),
      updated: (j['updated'] as num?)?.toInt() ?? 0,
      messages: [
        for (final m in ((j['messages'] as List?) ?? []))
          {
            'role': (m['role'] ?? 'user').toString(),
            'text': (m['text'] ?? '').toString(),
          },
      ],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'updated': updated,
        'messages': messages,
      };
}

class ChatStore {
  static const String _key = 'orbit_chats';
  static const int _max = 50;

  static Future<List<ChatConversation>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = (jsonDecode(raw) as List)
          .map((e) => ChatConversation.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      list.sort((a, b) => b.updated.compareTo(a.updated));
      return list;
    } catch (_) {
      return [];
    }
  }

  static Future<void> _write(List<ChatConversation> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(list.map((c) => c.toJson()).toList()));
  }

  static Future<void> save(ChatConversation c) async {
    final all = await loadAll();
    all.removeWhere((x) => x.id == c.id);
    all.insert(0, c);
    await _write(all.take(_max).toList());
  }

  static Future<void> delete(String id) async {
    final all = await loadAll();
    all.removeWhere((x) => x.id == id);
    await _write(all);
  }
}
