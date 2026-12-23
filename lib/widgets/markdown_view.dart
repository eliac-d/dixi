import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

String normalizeAiText(String raw) {
  var t = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (!t.contains('\n') && t.contains(r'\n')) {
    t = t.replaceAll(r'\n', '\n').replaceAll(r'\t', '  ');
  }
  return t.trim();
}

class AiMarkdown extends StatelessWidget {
  final String text;
  const AiMarkdown(this.text, {super.key});

  static const Color _line = Color(0xFF26262C);
  static const Color _surface2 = Color(0xFF1C1C21);
  static const Color _text = Color(0xFFECECF1);
  static const Color _muted = Color(0xFFB5B5C0);

  Future<void> _open(String? href) async {
    final uri = Uri.tryParse(href ?? '');
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _openPhotoViewer(BuildContext context, File file) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.92),
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.of(ctx).pop(),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Image.file(
                    file,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Material(
                      color: Colors.white.withOpacity(0.14),
                      shape: const CircleBorder(),
                      child: IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const base = TextStyle(color: _text, fontSize: 16, height: 1.55);
    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: base,
      a: const TextStyle(
        color: Color(0xFF5EEAD4),
        fontSize: 16,
        height: 1.55,
        decoration: TextDecoration.underline,
      ),
      strong: base.copyWith(fontWeight: FontWeight.w700, color: Colors.white),
      em: base.copyWith(fontStyle: FontStyle.italic),
      del: base.copyWith(decoration: TextDecoration.lineThrough, color: _muted),
      h1: base.copyWith(fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white),
      h2: base.copyWith(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
      h3: base.copyWith(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white),
      h4: base.copyWith(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
      h5: base.copyWith(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
      h6: base.copyWith(fontSize: 15, fontWeight: FontWeight.w600, color: _muted),
      code: const TextStyle(
        fontFamily: 'monospace',
        fontSize: 14,
        color: _text,
        backgroundColor: _surface2,
      ),
      codeblockPadding: EdgeInsets.zero,
      codeblockDecoration: const BoxDecoration(color: Colors.transparent),
      listBullet: base,
      blockSpacing: 12,
      listIndent: 22,
      blockquote: base.copyWith(color: _muted),
      blockquotePadding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
      blockquoteDecoration: const BoxDecoration(
        color: Color(0x08FFFFFF),
        border: Border(left: BorderSide(color: Color(0xFF3B3B44), width: 3)),
        borderRadius: BorderRadius.only(
          topRight: Radius.circular(8),
          bottomRight: Radius.circular(8),
        ),
      ),
      horizontalRuleDecoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _line, width: 1)),
      ),
      tableHead: base.copyWith(fontWeight: FontWeight.w700, color: Colors.white, fontSize: 14.5),
      tableBody: base.copyWith(fontSize: 14.5),
      tableBorder: TableBorder.all(color: _line, width: 1, borderRadius: BorderRadius.circular(8)),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    );

    return MarkdownBody(
      data: normalizeAiText(text),
      selectable: true,
      softLineBreak: true,
      fitContent: false,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      styleSheet: sheet,
      builders: {'code': CodeBlockBuilder()},
      onTapLink: (t, href, title) => _open(href),
      imageBuilder: (uri, title, alt) {
        if (uri.scheme == 'file') {
          final file = File(uri.toFilePath());
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: GestureDetector(
              onTap: () => _openPhotoViewer(context, file),
              child: Container(
                constraints: const BoxConstraints(maxHeight: 280),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFF7C6BFF).withOpacity(0.42),
                    width: 1.2,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.file(
                  file,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  errorBuilder: (context, error, stack) => Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      alt ?? 'No se pudo mostrar la foto',
                      style: const TextStyle(color: _muted, fontSize: 14),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.network(
              uri.toString(),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => Text(
                alt ?? 'Imagen',
                style: const TextStyle(color: _muted, fontSize: 14),
              ),
            ),
          ),
        );
      },
    );
  }
}

class CodeBlockBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final text = element.textContent;
    final cls = element.attributes['class'] ?? '';
    final isBlock = cls.startsWith('language-') || text.contains('\n');
    if (!isBlock) return null;
    final lang = cls.startsWith('language-') ? cls.substring(9) : '';
    final code = text.replaceAll(RegExp(r'\n+$'), '');
    return CodeBlockView(code: code, lang: lang);
  }
}

class CodeBlockView extends StatefulWidget {
  final String code;
  final String lang;
  const CodeBlockView({super.key, required this.code, required this.lang});

  @override
  State<CodeBlockView> createState() => _CodeBlockViewState();
}

class _CodeBlockViewState extends State<CodeBlockView> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF0F0F12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF26262C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 2, 4, 2),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFF26262C))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.lang.isEmpty ? 'código' : widget.lang,
                    style: const TextStyle(color: Color(0xFF8A8A96), fontSize: 12.5),
                  ),
                ),
                TextButton(
                  onPressed: _copy,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: const Color(0xFF8A8A96),
                  ),
                  child: Text(_copied ? 'Copiado' : 'Copiar', style: const TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(14),
            child: Text(
              widget.code,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13.5,
                height: 1.5,
                color: Color(0xFFE6E6EC),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
