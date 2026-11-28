import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vl_host/vl_host.dart';
import 'package:vyro_link/app/new_messages.dart';
import 'package:vyro_link/app/services.dart';
import 'package:vyro_link/features/chats/chats_screen.dart';
import 'package:vyro_link/features/home/home_shell.dart';
import 'package:vyro_link/features/settings/notifications_screen.dart';

import 'fake_host.dart';
import 'new_features_test.dart' show app;
import 'widgets_test.dart' show settle;

ChatEntry _direct(Message? last) =>
    ChatEntry.direct(ConversationSummary(contact: contact(1, 'Asha'), last: last, unread: 1));

Message _with(int n, {AttachmentInfo? attachment, LocationInfo? location, String body = ''}) => Message(
  messageId: id(n),
  contactId: id(1),
  outgoing: false,
  body: body,
  createdAtSecs: 1790000000 + n,
  state: DeliveryState.received,
  forwarded: false,
  deleted: false,
  edited: false,
  pinned: false,
  starred: false,
  attachment: attachment,
  location: location,
);

void main() {
  group('NewMessageWatch', () {
    test('the first look announces nothing; a new incoming message is announced once', () {
      final w = NewMessageWatch();
      expect(w.diff([_direct(message(1, 1, 'old', outgoing: false))]), isEmpty);
      final a = w.diff([_direct(message(2, 1, 'hello', outgoing: false))]);
      expect(a.single.name, 'Asha');
      expect(a.single.preview, 'hello');
      expect(w.diff([_direct(message(2, 1, 'hello', outgoing: false))]), isEmpty, reason: 'same message again');
    });

    test('my own messages are not announced', () {
      final w = NewMessageWatch()..diff([_direct(null)]);
      expect(w.diff([_direct(message(3, 1, 'sent by me'))]), isEmpty);
    });

    test('photos and places are described, never shown as coordinates', () {
      final w = NewMessageWatch()..diff([_direct(null)]);
      final photo = AttachmentInfo(
        kind: 1,
        name: 'a.jpg',
        totalLen: 1,
        chunkCount: 1,
        receivedChunks: 1,
        complete: true,
        deliveredChunks: 1,
      );
      expect(w.diff([_direct(_with(4, attachment: photo))]).single.preview, 'Photo');
      final place = LocationInfo(latE7: 170000000, lonE7: 780000000, accuracyM: 5, capturedMs: 0);
      expect(w.diff([_direct(_with(5, location: place))]).single.preview, 'Shared a location');
    });

    test('group messages are announced with who wrote them', () {
      final g = Group(
        groupId: id(9),
        name: 'Trek',
        epoch: 1,
        creatorFingerprint: id(7),
        left: false,
        members: [GroupMember(fingerprint: id(7), name: 'Ravi')],
      );
      GroupMessage gm(int n, {bool outgoing = false}) => GroupMessage(
        groupMsgId: id(n),
        authorFingerprint: id(7),
        outgoing: outgoing,
        body: 'start at 6',
        createdAtSecs: 1790000000 + n,
      );
      final w = NewMessageWatch()..diff([ChatEntry.group(g, gm(1))]);
      final a = w.diff([ChatEntry.group(g, gm(2))]).single;
      expect(a.name, 'Trek');
      expect(a.preview, 'Ravi: start at 6');
      expect(w.diff([ChatEntry.group(g, gm(3, outgoing: true))]), isEmpty);
    });
  });

  group('in the app', () {
    Future<(FakeHost, AppServices)> home(WidgetTester t) async {
      final host = FakeHost()
        ..hasIdentity = true
        ..contactsList.add(contact(1, 'Asha'))
        ..messages.add(message(1, 1, 'old', outgoing: false));
      final s = AppServices(host);
      await t.pumpWidget(app(s, const HomeShell()));
      await settle(t);
      return (host, s);
    }

    Future<void> arrive(WidgetTester t, FakeHost host, AppServices s, int n, String body) async {
      host.messages.add(message(n, 1, body, outgoing: false, at: 1790000000 + n));
      s.bump();
      await settle(t);
    }

    testWidgets('a new message pops up with Open; old ones never do', (t) async {
      final (host, s) = await home(t);
      expect(find.byType(SnackBar), findsNothing);
      await arrive(t, host, s, 2, 'are you near the gate?');
      expect(find.text('Asha: are you near the gate?'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('muted chats and the chat on screen do not pop up', (t) async {
      final (host, s) = await home(t);
      await s.toggleMuted(idKey(id(1)));
      await arrive(t, host, s, 2, 'muted one');
      expect(find.byType(SnackBar), findsNothing);
      expect(host.settings[AppServices.mutedChatsKey], idKey(id(1)), reason: 'the phone hosts read this');

      await s.toggleMuted(idKey(id(1)));
      s.openChat.value = idKey(id(1));
      await arrive(t, host, s, 3, 'while reading');
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  testWidgets('the preview switch is off by default and saved for the hosts', (t) async {
    final host = FakeHost();
    final s = AppServices(host);
    await t.pumpWidget(app(s, const NotificationsScreen()));
    await settle(t);
    expect(find.text('Off: only "You have a new message"'), findsOneWidget);
    await t.tap(find.text('Show name and message'));
    await settle(t);
    expect(host.settings[AppServices.notifyPreviewKey], '1');
    expect(find.textContaining('anyone who can see your screen'), findsOneWidget);
    await t.tap(find.text('Show name and message'));
    await settle(t);
    expect(host.settings.containsKey(AppServices.notifyPreviewKey), isFalse);
  });
}
