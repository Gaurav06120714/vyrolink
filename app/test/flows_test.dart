import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vl_host/vl_host.dart';
import 'package:vyro_link/features/conversation/conversation_screen.dart';

import 'fake_host.dart';
import 'widgets_test.dart' show settle;

/// Issue #23: the share flows a person goes through in a chat, end to end
/// against the fake host (the device run is integration_test/).
class _Host extends FakeHost {
  final polls = <(String, List<String>, bool)>[];
  final locations = <LocationInfo>[];
  LocationInfo? fix = LocationInfo(latE7: 174123500, lonE7: 785654300, accuracyM: 9, capturedMs: 0);

  @override
  Future<Uint8List> sendPoll(Uint8List contactId, String question, List<String> options, bool multi) async {
    polls.add((question, options, multi));
    return id(40);
  }

  @override
  Future<LocationInfo?> currentLocation() async => fix;

  @override
  Future<Uint8List> sendLocation(Uint8List contactId, LocationInfo fix) async {
    locations.add(fix);
    return id(41);
  }

  @override
  Future<String> paperMessage(Uint8List messageId) async => 'VL1:PAPER';
}

void main() {
  Future<_Host> open(WidgetTester t, {List<Message> messages = const []}) async {
    final host = _Host()
      ..contactsList.add(contact(1, 'Asha'))
      ..messages.addAll(messages);
    await t.pumpWidget(harness(host, ConversationScreen(contactId: id(1), initialName: 'Asha')));
    await settle(t);
    return host;
  }

  Future<void> share(WidgetTester t, String choice) async {
    await t.tap(find.byTooltip('Attach or share'));
    await settle(t);
    await t.tap(find.text(choice));
    await settle(t);
  }

  testWidgets('a poll is written and sent with its answers', (t) async {
    final host = await open(t);
    await share(t, 'Poll');
    expect(find.text('New poll'), findsOneWidget);
    final send = find.widgetWithText(FilledButton, 'Send poll');
    expect(t.widget<FilledButton>(send).onPressed, isNull, reason: 'needs a question and two answers');
    await t.enterText(find.widgetWithText(TextField, 'Question'), 'Start time?');
    await t.enterText(find.widgetWithText(TextField, 'Answer 1'), '7:00');
    await t.enterText(find.widgetWithText(TextField, 'Answer 2'), '8:00');
    await t.tap(find.text('Allow several answers'));
    await settle(t);
    await t.tap(send);
    await settle(t);
    final (question, options, multi) = host.polls.single;
    expect((question, multi), ('Start time?', true));
    expect(options, ['7:00', '8:00']);
  });

  testWidgets('location is sent only after the person confirms', (t) async {
    final host = await open(t);
    await share(t, 'Location');
    expect(find.text('Share your location with Asha?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await settle(t);
    expect(host.locations, isEmpty);

    await share(t, 'Location');
    await t.tap(find.text('Share'));
    await settle(t);
    expect(host.locations.single.accuracyM, 9);
  });

  testWidgets('with location off, nothing is sent and the person is told why', (t) async {
    final host = await open(t);
    host.fix = null;
    await share(t, 'Location');
    await t.tap(find.text('Share'));
    await settle(t);
    expect(host.locations, isEmpty);
    expect(find.textContaining('Location is off or not allowed'), findsOneWidget);
  });

  testWidgets('an undelivered message can be shown as a QR code', (t) async {
    await open(t, messages: [message(2, 1, 'meet at noon', state: DeliveryState.acceptedByRelay)]);
    await t.longPress(find.text('meet at noon'));
    await settle(t);
    await t.tap(find.text('Show as QR code'));
    await settle(t);
    expect(find.textContaining('Asha'), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
