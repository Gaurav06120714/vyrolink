import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro_link/app/services.dart';
import 'package:vyro_link/features/conversation/conversation_screen.dart';
import 'package:vyro_link/features/settings/quick_replies_screen.dart';

import 'fake_host.dart';
import 'new_features_test.dart' show app;
import 'widgets_test.dart' show settle;

FakeHost _chat(int count) => FakeHost()
  ..contactsList.add(contact(1, 'Asha'))
  // Odd notes come from Asha; the fake counts every incoming one as unread.
  ..messages.addAll([
    for (var i = 1; i <= count; i++) message(i, 1, 'note $i', outgoing: i.isEven, at: 1790000000 + i),
  ]);

Future<void> _open(WidgetTester t, AppServices s) async {
  await t.pumpWidget(app(s, ConversationScreen(contactId: id(1), initialName: 'Asha')));
  for (var i = 0; i < 40; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('a few unread: the new-messages line shows, the chat stays at the bottom', (t) async {
    await _open(t, AppServices(_chat(4)));
    expect(find.text('2 new messages'), findsOneWidget);
    final line = t.getRect(find.text('2 new messages'));
    expect(line.top, lessThan(t.getRect(find.text('note 1')).top), reason: 'above the oldest unread');
    expect(find.text('note 4'), findsOneWidget);
  });

  testWidgets('many unread: the chat opens at the first new message', (t) async {
    await _open(t, AppServices(_chat(150)));
    expect(find.text('75 new messages'), findsOneWidget, reason: 'scrolled up to the line');
    expect(find.text('note 150'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('typing / offers matching quick replies and fills the box', (t) async {
    final s = AppServices(_chat(2));
    await s.setQuickReplies(['On my way', 'Sorry, running late']);
    await _open(t, s);
    await t.enterText(find.byType(TextField), '/lat');
    await t.pump();
    expect(find.text('Sorry, running late'), findsOneWidget);
    expect(find.text('On my way'), findsNothing, reason: 'only matches are listed');
    await t.tap(find.text('Sorry, running late'));
    await t.pump();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'Sorry, running late');
    expect(find.byIcon(Icons.bolt_rounded), findsNothing, reason: 'the list closes once filled');
  });

  testWidgets('quick replies are added and deleted in Settings and saved', (t) async {
    final host = FakeHost();
    final s = AppServices(host);
    await t.pumpWidget(app(s, const QuickRepliesScreen()));
    await settle(t);
    expect(find.text('No quick replies yet'), findsOneWidget);
    await t.tap(find.byTooltip('Add quick reply'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'Call me when free');
    await t.tap(find.text('Save'));
    await settle(t);
    expect(find.text('Call me when free'), findsOneWidget);
    expect(host.settings[AppServices.quickRepliesKey], '["Call me when free"]');

    await t.tap(find.byTooltip('Delete'));
    await settle(t);
    expect(host.settings.containsKey(AppServices.quickRepliesKey), isFalse);
    expect(find.text('No quick replies yet'), findsOneWidget);
  });

  testWidgets('chat text size scales message text', (t) async {
    final s = AppServices(_chat(2));
    await s.setChatTextScale(1.3);
    await _open(t, s);
    final scaler = MediaQuery.textScalerOf(t.element(find.text('note 1')));
    expect(scaler.scale(16), closeTo(16 * 1.3, 0.01));
    final composer = MediaQuery.textScalerOf(t.element(find.byType(TextField)));
    expect(composer.scale(16), 16, reason: 'only the messages change size');
  });

  test('preferences load back, and an unreadable quick-reply list does not break startup', () async {
    final host = FakeHost()
      ..settings[AppServices.chatTextKey] = '1.15'
      ..settings[AppServices.quickRepliesKey] = 'not json';
    final s = AppServices(host);
    await s.loadPreferences();
    expect(s.chatTextScale.value, 1.15);
    expect(s.quickReplies.value, isEmpty);
  });
}
