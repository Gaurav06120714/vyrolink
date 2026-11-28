import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vl_host/vl_host.dart';
import 'package:vyro_link/app/services.dart';
import 'package:vyro_link/features/chats/chats_screen.dart';
import 'package:vyro_link/features/conversation/conversation_screen.dart';
import 'package:vyro_link/features/groups/group_screen.dart';

import 'fake_host.dart';
import 'new_features_test.dart' show app;
import 'widgets_test.dart' show settle;

Uint8List _fp(int n) => Uint8List.fromList(List.filled(32, n));

/// A group "Trip" with me, Asha (also a contact) and Ravi (not paired), and
/// 150 messages: more than two pages, so the oldest are not loaded at first.
class _Host extends FakeHost {
  final group = Group(
    groupId: id(200),
    name: 'Trip',
    epoch: 1,
    creatorFingerprint: Uint8List(32),
    left: false,
    members: [
      GroupMember(fingerprint: Uint8List(32), name: 'Me'),
      GroupMember(fingerprint: _fp(1), name: 'Asha'),
      GroupMember(fingerprint: _fp(2), name: 'Ravi'),
    ],
  );
  final chronological = [
    for (var i = 1; i <= 150; i++)
      GroupMessage(
        groupMsgId: id(i),
        authorFingerprint: i.isEven ? Uint8List(32) : _fp(1),
        outgoing: i.isEven,
        body: i == 3 ? 'meet at the station' : 'note $i',
        createdAtSecs: 1790000000 + i,
      ),
  ];
  String? sharedName, sharedText;

  _Host() {
    contactsList.add(contact(1, 'Asha'));
  }

  @override
  Future<List<Group>> groups() async => [group];

  @override
  Future<List<GroupMessage>> groupMessages(Uint8List groupId, int limit) async =>
      chronological.reversed.take(limit).toList();

  @override
  Future<GroupDelivery> groupDelivery(Uint8List groupMsgId) async => GroupDelivery(delivered: 0, sent: 0);

  @override
  Future<void> shareFile(String name, Uint8List data) async {
    sharedName = name;
    sharedText = utf8.decode(data);
  }
}

Future<_Host> _open(WidgetTester t) async {
  final host = _Host();
  await t.pumpWidget(app(AppServices(host), GroupScreen(groupId: id(200), initialName: 'Trip')));
  await settle(t);
  return host;
}

Future<void> _menu(WidgetTester t, String item) async {
  await t.tap(find.byTooltip('More'));
  await settle(t);
  await t.tap(find.text(item));
  await settle(t);
}

void main() {
  testWidgets('search in group finds an old message and jumps to it', (t) async {
    await _open(t);
    expect(find.text('meet at the station'), findsNothing, reason: 'not loaded yet');
    await _menu(t, 'Search in group');
    await t.enterText(find.byType(TextField).last, 'STATION');
    await settle(t);
    await t.tap(find.descendant(of: find.byType(ListTile), matching: find.text('meet at the station')));
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    final target = find.text('meet at the station');
    expect(target, findsOneWidget, reason: 'older pages were loaded');
    expect(t.getRect(find.byType(Scaffold).first).contains(t.getRect(target).center), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('export writes the group as text with authors', (t) async {
    final host = await _open(t);
    await _menu(t, 'Export chat');
    expect(find.textContaining('not encrypted'), findsOneWidget);
    await t.tap(find.text('Export'));
    await settle(t);
    expect(host.sharedName, 'VYRO LINK group Trip.txt');
    final lines = host.sharedText!.split('\n');
    expect(lines.first, 'VYRO LINK group Trip');
    expect(lines.where((l) => l.endsWith('Asha: note 1')), hasLength(1), reason: 'oldest first');
    expect(lines.where((l) => l.endsWith('You: note 150')), hasLength(1));
  });

  testWidgets('mute from the group menu', (t) async {
    final host = await _open(t);
    final s = AppScope.of(t.element(find.byType(GroupScreen)));
    await _menu(t, 'Mute notifications');
    expect(s.mutedChats.value, contains(idKey(id(200))));
    expect(host.settings[AppServices.mutedChatsKey], idKey(id(200)));
    await _menu(t, 'Unmute notifications');
    expect(s.mutedChats.value, isEmpty);
  });

  testWidgets('group details: tap a paired member to message them alone', (t) async {
    await _open(t);
    await _menu(t, 'Group details');
    expect(find.byIcon(Icons.chat_bubble_outline_rounded), findsOneWidget, reason: 'Asha only: Ravi is not paired');
    final ravi = t.widget<ListTile>(find.ancestor(of: find.text('Ravi'), matching: find.byType(ListTile)));
    expect(ravi.onTap, isNull);
    await t.tap(find.text('Asha').last);
    await settle(t);
    expect(find.byType(ConversationScreen), findsOneWidget);
  });

  testWidgets('chat list Groups filter shows only groups', (t) async {
    final host = _Host();
    host.messages.add(message(1, 1, 'hello', outgoing: false));
    await t.pumpWidget(app(AppServices(host), const ChatsScreen()));
    await settle(t);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Trip'), findsOneWidget);
    await t.tap(find.text('Groups'));
    await settle(t);
    expect(find.text('Asha'), findsNothing);
    expect(find.text('Trip'), findsOneWidget);
  });
}
