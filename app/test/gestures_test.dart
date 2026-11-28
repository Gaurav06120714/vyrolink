import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro_link/app/services.dart';
import 'package:vyro_link/features/chats/chats_screen.dart';
import 'package:vyro_link/features/contacts/contacts_screen.dart';
import 'package:vyro_link/features/conversation/conversation_screen.dart';

import 'fake_host.dart';
import 'new_features_test.dart' show app;
import 'widgets_test.dart' show settle;

class _Host extends FakeHost {
  final reacted = <int>[];
  final readFor = <String>[];

  @override
  Future<void> react(Uint8List contactId, Uint8List messageId, int reaction) async => reacted.add(reaction);

  @override
  Future<int> markRead(Uint8List contactId) async {
    readFor.add(idKey(contactId));
    messages.removeWhere((m) => idKey(m.contactId) == idKey(contactId) && !m.outgoing);
    return 1;
  }
}

void main() {
  Future<(_Host, AppServices)> chat(WidgetTester t) async {
    final host = _Host()
      ..contactsList.add(contact(1, 'Asha'))
      ..messages.add(message(1, 1, 'hello', outgoing: false));
    final s = AppServices(host)..startup = await host.start();
    await t.pumpWidget(app(s, ConversationScreen(contactId: id(1), initialName: 'Asha')));
    await settle(t);
    return (host, s);
  }

  testWidgets('swiping a message sideways starts a reply', (t) async {
    await chat(t);
    await t.drag(find.text('hello'), const Offset(90, 0));
    await settle(t);
    expect(find.textContaining('Replying to'), findsOneWidget);
  });

  testWidgets('a short swipe does not reply', (t) async {
    await chat(t);
    await t.drag(find.text('hello'), const Offset(30, 0));
    await settle(t);
    expect(find.textContaining('Replying to'), findsNothing);
  });

  testWidgets('double-tap reacts with the first reaction', (t) async {
    final (host, _) = await chat(t);
    await t.tap(find.text('hello'));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.text('hello'));
    await settle(t);
    expect(host.reacted, [1]);
  });

  FakeHost twoChats() => _Host()
    ..contactsList.addAll([contact(1, 'Asha'), contact(2, 'Ravi')])
    ..messages.addAll([message(1, 1, 'hi', at: 1790000000), message(2, 2, 'unread one', outgoing: false)]);

  testWidgets('archiving hides a chat, and the archive brings it back', (t) async {
    final s = AppServices(twoChats());
    await t.pumpWidget(app(s, const ChatsScreen()));
    await settle(t);
    await t.longPress(find.text('Asha'));
    await settle(t);
    await t.tap(find.text('Archive'));
    await settle(t);
    expect(find.text('Asha'), findsNothing);
    expect(find.text('Archived (1)'), findsOneWidget);

    await t.tap(find.text('Archived (1)'));
    await settle(t);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Ravi'), findsNothing);
    await t.longPress(find.text('Asha'));
    await settle(t);
    await t.tap(find.text('Unarchive'));
    await settle(t);
    expect(find.text('Ravi'), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);
    expect(s.archivedChats.value, isEmpty);
  });

  testWidgets('mark as read clears the unread badge', (t) async {
    final host = twoChats() as _Host;
    await t.pumpWidget(app(AppServices(host), const ChatsScreen()));
    await settle(t);
    expect(find.text('1'), findsOneWidget);
    await t.longPress(find.text('Ravi'));
    await settle(t);
    await t.tap(find.text('Mark as read'));
    await settle(t);
    expect(host.readFor, [idKey(id(2))]);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('contacts can be searched by name', (t) async {
    await t.pumpWidget(app(AppServices(twoChats()), const ContactsScreen()));
    await settle(t);
    await t.enterText(find.byType(TextField), 'rav');
    await settle(t);
    expect(find.text('Ravi'), findsOneWidget);
    expect(find.text('Asha'), findsNothing);
    await t.enterText(find.byType(TextField), 'zz');
    await settle(t);
    expect(find.text('No contact called "zz"'), findsOneWidget);
  });
}
