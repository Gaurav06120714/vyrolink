import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// One piece of a message: plain text, a style, or a web link.
enum Fmt { plain, bold, italic, strike, code, link }

typedef Piece = ({Fmt fmt, String text});

// ponytail: one level only; "*bold _and italic_*" shows the inner markers. Nest if people ask.
final _token = RegExp(
  r'(https?://[^\s<>"]+)' // 1 link
  r'|`([^`\n]+)`' // 2 code
  r'|(?<![\w*])\*(?=\S)([^*\n]*?\S)\*(?![\w*])' // 3 *bold*
  r'|(?<![\w_])_(?=\S)([^_\n]*?\S)_(?![\w_])' // 4 _italic_
  r'|(?<![\w~])~(?=\S)([^~\n]*?\S)~(?![\w~])', // 5 ~strike~
);

/// Punctuation that ends a sentence rather than a link: "see https://x.org."
final _trailing = RegExp(r'''[.,!?;:'")\]]+$''');

/// Splits chat text into pieces: *bold*, _italic_, ~strike~, `code` and
/// http(s) links. Markers inside words (snake_case, 2*3*4) stay as typed.
List<Piece> parseFormatting(String text) {
  final out = <Piece>[];
  var at = 0;
  void plain(String s) {
    if (s.isNotEmpty) out.add((fmt: Fmt.plain, text: s));
  }

  for (final m in _token.allMatches(text)) {
    plain(text.substring(at, m.start));
    at = m.end;
    if (m.group(1) case final link?) {
      final tail = _trailing.firstMatch(link)?.group(0) ?? '';
      out.add((fmt: Fmt.link, text: link.substring(0, link.length - tail.length)));
      plain(tail);
    } else if (m.group(2) case final s?) {
      out.add((fmt: Fmt.code, text: s));
    } else if (m.group(3) case final s?) {
      out.add((fmt: Fmt.bold, text: s));
    } else if (m.group(4) case final s?) {
      out.add((fmt: Fmt.italic, text: s));
    } else {
      out.add((fmt: Fmt.strike, text: m.group(5)!));
    }
  }
  plain(text.substring(at));
  return out;
}

/// Whether a message has a link (its bubble then lets screen readers reach it).
bool hasLink(String text) => parseFormatting(text).any((p) => p.fmt == Fmt.link);

/// Message text with formatting applied. Links are underlined and call
/// [onLink] when tapped; nothing opens without the person's say-so.
class FormattedText extends StatefulWidget {
  const FormattedText(this.text, {super.key, required this.style, this.onLink, this.linkColor});

  final String text;
  final TextStyle style;
  final Color? linkColor;
  final void Function(String url)? onLink;

  @override
  State<FormattedText> createState() => _FormattedTextState();
}

class _FormattedTextState extends State<FormattedText> {
  final _taps = <TapGestureRecognizer>[];

  void _clear() {
    for (final r in _taps) {
      r.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final base = widget.style;
    TapGestureRecognizer tap(String url) {
      final r = TapGestureRecognizer()..onTap = () => widget.onLink!(url);
      _taps.add(r);
      return r;
    }

    final spans = [
      for (final p in parseFormatting(widget.text))
        switch (p.fmt) {
          Fmt.plain => TextSpan(text: p.text),
          Fmt.bold => TextSpan(
            text: p.text,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Fmt.italic => TextSpan(
            text: p.text,
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
          Fmt.strike => TextSpan(
            text: p.text,
            style: const TextStyle(decoration: TextDecoration.lineThrough),
          ),
          Fmt.code => TextSpan(
            text: p.text,
            style: TextStyle(
              fontFamily: 'monospace',
              fontFamilyFallback: const ['Menlo', 'Courier'],
              backgroundColor: (base.color ?? Colors.black).withValues(alpha: 0.10),
            ),
          ),
          Fmt.link => TextSpan(
            text: p.text,
            style: TextStyle(color: widget.linkColor ?? base.color, decoration: TextDecoration.underline),
            recognizer: widget.onLink == null ? null : tap(p.text),
          ),
        },
    ];
    return Text.rich(TextSpan(style: base, children: spans));
  }
}
