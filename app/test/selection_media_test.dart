import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vl_host/vl_host.dart';
import 'package:vyro_link/app/services.dart';
import 'package:vyro_link/features/conversation/conversation_screen.dart';
import 'package:vyro_link/features/conversation/media_screen.dart';

import 'fake_host.dart';
import 'features_test.dart' show withAttachment;
import 'new_features_test.dart' show app;
import 'widgets_test.dart' show settle;

class _Host extends FakeHost {
  final starred = <String, bool>{};
  final deleted = <String>[];

  @override
  Future<void> setStarred(Uint8List messageId, bool starred) async => this.starred[idKey(messageId)] = starred;

  @override
  Future<void> deleteForMe(Uint8List messageId) async {
    deleted.add(idKey(messageId));
    messages.removeWhere((m) => idKey(m.messageId) == idKey(messageId));
  }
}

void main() {
  Future<_Host> open(WidgetTester t) async {
    final host = _Host()
      ..contactsList.add(contact(1, 'Asha'))
      ..messages.addAll([
        message(1, 1, 'first', outgoing: false, at: 1790000000),
        message(2, 1, 'second', at: 1790000060),
        message(3, 1, 'third', outgoing: false, at: 1790000120),
      ]);
    await t.pumpWidget(app(AppServices(host), ConversationScreen(contactId: id(1), initialName: 'Asha')));
    await settle(t);
    return host;
  }

  Future<void> select(WidgetTester t, String first, List<String> more) async {
    await t.longPress(find.text(first));
    await settle(t);
    await t.tap(find.text('Select'));
    await settle(t);
    for (final m in more) {
      await t.tap(find.text(m));
      await settle(t);
    }
  }

  testWidgets('select messages, then copy them oldest first', (t) async {
    await open(t);
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await select(t, 'third', ['first']);
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: 'no composer while selecting');
    await t.tap(find.byTooltip('Copy'));
    await settle(t);
    expect(copied, 'first\nthird');
    expect(find.text('2 selected'), findsNothing);
  });

  testWidgets('tapping a selected message unselects it; none left ends selection', (t) async {
    await open(t);
    await select(t, 'second', []);
    expect(find.text('1 selected'), findsOneWidget);
    await t.tap(find.text('second'));
    await settle(t);
    expect(find.textContaining('selected'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('star and delete work on the whole selection', (t) async {
    final host = await open(t);
    await select(t, 'first', ['second']);
    await t.tap(find.byTooltip('Star'));
    await settle(t);
    expect(host.starred, {idKey(id(1)): true, idKey(id(2)): true});
    // Let the "Starred" notice go, so it does not cover the newest message.
    await t.pump(const Duration(seconds: 6));
    await settle(t);

    await select(t, 'first', ['third']);
    await t.tap(find.byTooltip('Delete for me'));
    await settle(t);
    expect(find.text('Delete 2 messages from this phone?'), findsOneWidget);
    await t.tap(find.text('Delete').last);
    await settle(t);
    expect(host.deleted, [idKey(id(1)), idKey(id(3))]);
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);
  });

  testWidgets('media and files lists photos and files apart', (t) async {
    AttachmentInfo info(int kind, String name) => AttachmentInfo(
      kind: kind,
      name: name,
      totalLen: 900,
      chunkCount: 1,
      receivedChunks: 1,
      complete: true,
      deliveredChunks: 1,
    );
    final host = FakeHost()
      ..contactsList.add(contact(1, 'Asha'))
      ..messages.addAll([
        withAttachment(5, outgoing: false, info: info(2, 'route.pdf')),
        withAttachment(6, outgoing: true, info: info(1, 'photo.jpg')),
        message(7, 1, 'just text'),
      ]);
    await t.pumpWidget(app(AppServices(host), MediaScreen(contactId: id(1), name: 'Asha')));
    await settle(t);
    expect(find.textContaining('You ·'), findsOneWidget, reason: 'one photo, sent by me');
    await t.tap(find.text('Files'));
    await settle(t);
    expect(find.text('route.pdf'), findsOneWidget);
    expect(find.text('just text'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
