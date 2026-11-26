import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vl_host/vl_host.dart';
import 'package:vyro_link/features/contacts/contact_screen.dart';
import 'package:vyro_link/features/contacts/contacts_screen.dart';
import 'package:vyro_link/features/conversation/conversation_screen.dart';
import 'package:vyro_link/features/network/network_screen.dart';
import 'package:vyro_link/features/settings/settings_screen.dart';

import 'fake_host.dart';
import 'widgets_test.dart' show settle;

/// Issue #13: every main screen, in both themes, at 200 % text and right to left.
void main() {
  FakeHost host() => FakeHost()
    ..contactsList.addAll([contact(1, 'Asha', verified: true), contact(2, 'A very long contact name that wraps')])
    ..messages.addAll([
      message(1, 1, 'hello there, this is a longer message to wrap', outgoing: false),
      message(2, 1, 'on my way', state: DeliveryState.delivered),
    ]);

  final screens = <String, Widget Function()>{
    'settings': () => const Scaffold(body: SettingsScreen()),
    'contacts': () => const Scaffold(body: ContactsScreen()),
    'contact': () => ContactScreen(contactId: id(1)),
    'network': () => const NetworkScreen(),
    'conversation': () => ConversationScreen(contactId: id(1), initialName: 'Asha'),
  };

  for (final MapEntry(key: name, value: screen) in screens.entries) {
    for (final brightness in Brightness.values) {
      testWidgets('$name meets tap-target, label and contrast guidelines ($brightness)', (t) async {
        final handle = t.ensureSemantics();
        await t.pumpWidget(harness(host(), screen(), brightness: brightness));
        await settle(t);
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(t, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }

    testWidgets('$name has no overflow at 200 % text, right to left', (t) async {
      t.view
        ..physicalSize = const Size(390, 844) * 3
        ..devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2), size: Size(390, 844)),
          child: harness(host(), Directionality(textDirection: TextDirection.rtl, child: screen())),
        ),
      );
      await settle(t);
      expect(t.takeException(), isNull);
    });
  }
}
