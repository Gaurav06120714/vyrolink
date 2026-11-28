import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vl_host/vl_host.dart';
import 'package:vyro_link/app/services.dart';
import 'package:vyro_link/features/chats/chats_screen.dart';
import 'package:vyro_link/features/conversation/conversation_screen.dart';

import 'fake_host.dart';
import 'new_features_test.dart' show app;
import 'widgets_test.dart' show settle;

class _Host extends FakeHost {
  final drafts = <String, String>{};
  final deleted = <String>[];
  String? sharedName;
  String? sharedText;

  @override
  Future<String?> draft(Uint8List contactId) async => drafts[idKey(contactId)];

  @override
  Future<void> saveDraft(Uint8List contactId, String text) async => drafts[idKey(contactId)] = text;

  @override
  Future<void> deleteForMe(Uint8List messageId) async {
    deleted.add(idKey(messageId));
    messages.removeWhere((m) => idKey(m.messageId) == idKey(messageId));
  }

  @override
  Future<void> shareFile(String name, Uint8List data) async {
    sharedName = name;
    sharedText = utf8.decode(data);
  }
}

/// 150 messages: more than two pages, so the oldest are not loaded at first.
_Host _long() => _Host()
  ..contactsList.add(contact(1, 'Asha'))
  ..messages.addAll([for (var i = 1; i <= 150; i++) message(i, 1, 'note $i', outgoing: i.isEven, at: 1790000000 + i)]);

void main() {
  testWidgets('opening from search jumps to an old message and highlights it', (t) async {
    final host = _long();
    await t.pumpWidget(
      app(AppServices(host), ConversationScreen(contactId: id(1), initialName: 'Asha', jumpTo: id(3))),
    );
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    final target = find.text('note 3');
    expect(target, findsOneWidget, reason: 'older pages were loaded until it was in the list');
    final box = t.getRect(target);
    final screen = t.getRect(find.byType(Scaffold));
    expect(screen.contains(box.center), isTrue, reason: 'scrolled into view');
    expect(find.text('note 150'), findsNothing, reason: 'the newest is now off screen');
    expect(t.takeException(), isNull);
  });

  testWidgets('a message that is gone says so', (t) async {
    final host = _long();
    await t.pumpWidget(
      app(AppServices(host), ConversationScreen(contactId: id(1), initialName: 'Asha', jumpTo: id(200))),
    );
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('That message is no longer in this chat.'), findsOneWidget);
  });

  testWidgets('the chat list shows a draft in place of the last message', (t) async {
    final host = _Host()
      ..contactsList.addAll([contact(1, 'Asha'), contact(2, 'Ravi')])
      ..messages.addAll([message(1, 1, 'see you soon'), message(2, 2, 'ok')])
      ..drafts[idKey(id(1))] = 'bring the map ';
    await t.pumpWidget(app(AppServices(host), const ChatsScreen()));
    await settle(t);
    expect(find.text('Draft: bring the map', findRichText: true), findsOneWidget);
    expect(find.text('see you soon'), findsNothing);
    expect(find.text('ok'), findsOneWidget, reason: 'chats without a draft are unchanged');
  });

  test('a transcript is oldest first and leaves out deleted messages and places', () {
    final shared = Message(
      messageId: id(9),
      contactId: id(1),
      outgoing: true,
      body: '',
      createdAtSecs: 30,
      state: DeliveryState.queued,
      forwarded: false,
      deleted: false,
      edited: false,
      pinned: false,
      starred: false,
      location: LocationInfo(latE7: 170000000, lonE7: 780000000, accuracyM: 5, capturedMs: 0),
    );
    final text = chatTranscript('Asha', [
      message(1, 1, 'hi', outgoing: false, at: 10),
      message(2, 1, 'gone', at: 20, deleted: true),
      message(3, 1, 'hello', at: 25, edited: true),
      shared,
    ], (s) => 't$s');
    expect(
      text,
      'VYRO LINK chat with Asha\n\n'
      '[t10] Asha: hi\n'
      '[t25] You: hello (edited)\n'
      '[t30] You: [Shared a location]\n',
    );
    expect(text, isNot(contains('17.')), reason: 'no coordinates in the file');
  });

  testWidgets('export warns first, then saves the whole chat as text', (t) async {
    final host = _long();
    await t.pumpWidget(app(AppServices(host), ConversationScreen(contactId: id(1), initialName: 'Asha')));
    await settle(t);
    await t.tap(find.byTooltip('More'));
    await settle(t);
    await t.tap(find.text('Export chat'));
    await settle(t);
    expect(find.textContaining('not encrypted'), findsOneWidget);
    await t.tap(find.text('Export').last);
    await settle(t);
    expect(host.sharedName, 'VYRO LINK chat with Asha.txt');
    final lines = host.sharedText!.trim().split('\n');
    expect(lines.length, 152, reason: 'title, blank line, all 150 messages');
    expect(lines[2], endsWith('Asha: note 1'));
    expect(lines.last, endsWith('You: note 150'));
  });

  testWidgets('clear chat deletes every message on this device after confirming', (t) async {
    final host = _long();
    await t.pumpWidget(app(AppServices(host), ConversationScreen(contactId: id(1), initialName: 'Asha')));
    await settle(t);
    await t.tap(find.byTooltip('More'));
    await settle(t);
    await t.tap(find.text('Clear chat'));
    await settle(t);
    await t.tap(find.text('Cancel'));
    await settle(t);
    expect(host.deleted, isEmpty);

    await t.tap(find.byTooltip('More'));
    await settle(t);
    await t.tap(find.text('Clear chat'));
    await settle(t);
    await t.tap(find.text('Clear').last);
    await settle(t);
    expect(host.deleted.length, 150);
    expect(find.textContaining('note'), findsNothing);
  });
}
