import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vl_host/vl_host.dart';

import '../../app/failure.dart';
import '../../app/services.dart';
import '../../design/tokens.dart';
import '../../design/widgets/states.dart';

/// Whether notifications may appear, and how much they say.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  PermissionState? _permission;

  String get _where => kIsWeb ? 'browser' : 'phone';

  Future<void> _allow() async {
    final s = context.services;
    try {
      final p = await s.call((api) => api.requestNotificationPermission());
      if (!mounted) return;
      setState(() => _permission = p);
      showMessage(
        context,
        p == PermissionState.granted
            ? 'Notifications are on.'
            : 'Notifications are off. You can turn them on in your $_where settings.',
      );
    } on VlFailure catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.services;
    final c = VlColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: ListView(
        children: [
          Section(
            rows: [
              ListTile(
                leading: const Icon(Icons.notifications_active_outlined),
                title: const Text('Allow notifications'),
                subtitle: Text(switch (_permission) {
                  PermissionState.granted => 'On',
                  PermissionState.denied => 'Off. Turn them on in your $_where settings.',
                  PermissionState.restricted => 'Not available here',
                  _ => kIsWeb ? 'Alerts while this tab is in the background' : 'Alerts while the app is closed',
                }),
                onTap: _allow,
              ),
            ],
          ),
          const SectionHeader('What they show'),
          Section(
            rows: [
              ValueListenableBuilder<bool>(
                valueListenable: s.notifyPreview,
                builder: (context, on, _) => SwitchListTile(
                  secondary: const Icon(Icons.visibility_outlined),
                  title: const Text('Show name and message'),
                  subtitle: Text(
                    on ? 'For example "Asha: See you at 6"' : 'Off: only "You have a new message"',
                    style: TextStyle(color: c.text2),
                  ),
                  value: on,
                  onChanged: s.setNotifyPreview,
                ),
              ),
            ],
            footer:
                'Messages stay end-to-end encrypted. With names and messages on, anyone who can see your screen '
                'can read them in a notification. '
                '${kIsWeb ? '' : 'A locked Android phone still shows only "You have a new message"; an iPhone follows its own Show Previews setting. '}'
                'A shared location is never shown.',
          ),
          const SectionHeader('Inside the app'),
          const Section(
            rows: [
              ListTile(
                leading: Icon(Icons.chat_bubble_outline_rounded),
                title: Text('New messages pop up at the bottom'),
                subtitle: Text('Not for the chat you have open'),
              ),
              ListTile(
                leading: Icon(Icons.notifications_off_outlined),
                title: Text('Mute a chat'),
                subtitle: Text('Press and hold it in Chats, then Mute notifications'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
