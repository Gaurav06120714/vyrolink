import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro_link/app/services.dart';
import 'package:vyro_link/design/widgets/formatted_text.dart';
import 'package:vyro_link/features/conversation/conversation_screen.dart';
import 'package:vyro_link/features/conversation/media_screen.dart';
import 'package:vyro_link/features/home/home_shell.dart';
import 'package:vyro_link/features/search/search_screen.dart';

import 'fake_host.dart';
import 'new_features_test.dart' show app;
import 'widgets_test.dart' show settle;

class _Host extends FakeHost {
  final opened = <String>[];

  @override
  Future<void> openLink(String url) async => opened.add(url);
}

List<(Fmt, String)> _p(String s) => [for (final p in parseFormatting(s)) (p.fmt, p.text)];

/// Taps the start of the span with [text] inside the rich text that holds it.
Future<void> _tapSpan(WidgetTester t, String text) async {
  final rich = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains(text));
  final box = t.renderObject<RenderParagraph>(rich);
  final plain = box.text.toPlainText();
  final at = plain.indexOf(text);
  final rect = box.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 1)).first.toRect();
  await t.tapAt(box.localToGlobal(rect.center));
}

void main() {
  group('parseFormatting', () {
    test('styles', () {
      expect(_p('a *b* _c_ ~d~ `e`'), [
        (Fmt.plain, 'a '),
        (Fmt.bold, 'b'),
        (Fmt.plain, ' '),
        (Fmt.italic, 'c'),
        (Fmt.plain, ' '),
        (Fmt.strike, 'd'),
        (Fmt.plain, ' '),
        (Fmt.code, 'e'),
      ]);
    });

    test('markers inside words and maths stay as typed', () {
      expect(_p('snake_case_name and 2*3*4'), [(Fmt.plain, 'snake_case_name and 2*3*4')]);
      expect(_p('* not bold *'), [(Fmt.plain, '* not bold *')]);
      expect(_p('`*not bold in code*`'), [(Fmt.code, '*not bold in code*')]);
    });

    test('links stop before sentence punctuation; other schemes are not links', () {
      expect(_p('see https://example.org/a?b=1.'), [
        (Fmt.plain, 'see '),
        (Fmt.link, 'https://example.org/a?b=1'),
        (Fmt.plain, '.'),
      ]);
      expect(_p('(http://x.io)'), [(Fmt.plain, '('), (Fmt.link, 'http://x.io'), (Fmt.plain, ')')]);
      expect(hasLink('javascript:alert(1) file:///etc/passwd'), isFalse);
    });
  });

  Future<_Host> chat(WidgetTester t, String body) async {
    final host = _Host()
      ..contactsList.add(contact(1, 'Asha'))
      ..messages.add(message(1, 1, body, outgoing: false));
    await t.pumpWidget(app(AppServices(host), ConversationScreen(contactId: id(1), initialName: 'Asha')));
    await settle(t);
    return host;
  }

  testWidgets('bold shows in the bubble without its stars', (t) async {
    await chat(t, 'meet at *6 pm*');
    expect(find.text('meet at 6 pm', findRichText: true), findsOneWidget);
    expect(find.textContaining('*'), findsNothing);
  });

  testWidgets('a link opens only after the full address is shown and Open is chosen', (t) async {
    final host = await chat(t, 'map: https://example.org/trail/7');
    await _tapSpan(t, 'https://');
    await settle(t);
    expect(find.text('Open this link?'), findsOneWidget);
    expect(find.text('example.org'), findsOneWidget);
    expect(find.text('https://example.org/trail/7'), findsOneWidget, reason: 'the full address');
    expect(host.opened, isEmpty, reason: 'nothing opens on the first tap');
    await t.tap(find.text('Open'));
    await settle(t);
    expect(host.opened, ['https://example.org/trail/7']);
  });

  testWidgets('copy link copies without opening', (t) async {
    final host = await chat(t, 'https://example.org');
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await _tapSpan(t, 'https://');
    await settle(t);
    await t.tap(find.text('Copy link'));
    await settle(t);
    expect(copied, 'https://example.org');
    expect(host.opened, isEmpty);
  });

  testWidgets('the Links tab lists every link in the chat', (t) async {
    final host = _Host()
      ..contactsList.add(contact(1, 'Asha'))
      ..messages.addAll([
        message(1, 1, 'two: https://a.example/x and http://b.example', outgoing: false),
        message(2, 1, 'no link here'),
      ]);
    await t.pumpWidget(app(AppServices(host), MediaScreen(contactId: id(1), name: 'Asha')));
    await settle(t);
    await t.tap(find.text('Links'));
    await settle(t);
    expect(find.text('a.example'), findsOneWidget);
    expect(find.text('b.example'), findsOneWidget);
    await t.tap(find.text('b.example'));
    await settle(t);
    expect(find.text('Open this link?'), findsOneWidget);
  });

  testWidgets('keyboard: Ctrl+K searches, ⌘/ lists the shortcuts', (t) async {
    final host = FakeHost()..hasIdentity = true;
    await t.pumpWidget(app(AppServices(host), const HomeShell()));
    await settle(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.slash);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await settle(t);
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    expect(find.text('Search messages'), findsOneWidget);
    await t.tap(find.text('Close'));
    await settle(t);

    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t);
    expect(find.byType(SearchScreen), findsOneWidget);
  });
}
