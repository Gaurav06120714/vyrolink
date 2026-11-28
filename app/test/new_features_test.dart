import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro_link/app/services.dart';
import 'package:vyro_link/design/theme.dart';
import 'package:vyro_link/features/chats/chats_screen.dart';
import 'package:vyro_link/features/conversation/conversation_screen.dart';
import 'package:vyro_link/features/settings/settings_screen.dart';

import 'fake_host.dart';
import 'widgets_test.dart' show settle;

Widget app(AppServices s, Widget child) => AppScope(
  services: s,
  child: MaterialApp(theme: buildTheme(Brightness.light, TargetPlatform.iOS), home: child),
);

void main() {
  FakeHost twoChats() => FakeHost()
    ..contactsList.addAll([contact(1, 'Asha'), contact(2, 'Ravi')])
    ..messages.addAll([
      message(1, 1, 'old and read', at: 1790000000),
      message(2, 2, 'newest, unread', outgoing: false, at: 1790000900),
    ]);

  double top(WidgetTester t, String name) => t.getTopLeft(find.text(name)).dy;

  testWidgets('a pinned chat moves to the top and stays pinned after a restart', (t) async {
    final host = twoChats();
    final s = AppServices(host);
    await t.pumpWidget(app(s, const ChatsScreen()));
    await settle(t);
    expect(top(t, 'Ravi'), lessThan(top(t, 'Asha')), reason: 'newest first');

    await t.longPress(find.text('Asha'));
    await settle(t);
    await t.tap(find.text('Pin to top'));
    await settle(t);
    expect(top(t, 'Asha'), lessThan(top(t, 'Ravi')));
    expect(find.byIcon(Icons.push_pin_rounded), findsOneWidget);

    final again = AppServices(host);
    await again.loadPreferences();
    expect(again.pinnedChats.value, {idKey(id(1))});
  });

  testWidgets('the Unread filter shows only chats with unread messages', (t) async {
    await t.pumpWidget(app(AppServices(twoChats()), const ChatsScreen()));
    await settle(t);
    await t.tap(find.text('Unread'));
    await settle(t);
    expect(find.text('Ravi'), findsOneWidget);
    expect(find.text('Asha'), findsNothing);
    await t.tap(find.text('All'));
    await settle(t);
    expect(find.text('Asha'), findsOneWidget);
  });

  testWidgets('appearance can be set to dark and is remembered', (t) async {
    final host = FakeHost()..hasIdentity = true;
    final s = AppServices(host);
    await t.pumpWidget(app(s, const SettingsScreen()));
    await settle(t);
    await t.scrollUntilVisible(find.text('Appearance'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Same as phone'), findsOneWidget);
    await t.tap(find.text('Appearance'));
    await settle(t);
    await t.tap(find.text('Dark'));
    await settle(t);
    expect(s.themeMode.value, ThemeMode.dark);
    expect(host.settings[AppServices.themeKey], 'dark');

    final again = AppServices(host);
    await again.loadPreferences();
    expect(again.themeMode.value, ThemeMode.dark);
  });

  testWidgets('Esc cancels a reply in progress', (t) async {
    final host = FakeHost()
      ..contactsList.add(contact(1, 'Asha'))
      ..messages.add(message(1, 1, 'hello', outgoing: false));
    await t.pumpWidget(app(AppServices(host), ConversationScreen(contactId: id(1), initialName: 'Asha')));
    await settle(t);
    await t.longPress(find.text('hello'));
    await settle(t);
    await t.tap(find.text('Reply'));
    await settle(t);
    expect(find.textContaining('Replying to'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(find.textContaining('Replying to'), findsNothing);
  });
}
