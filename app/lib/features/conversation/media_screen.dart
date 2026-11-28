import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:vl_host/vl_host.dart';

import '../../app/live.dart';
import '../../design/tokens.dart';
import '../../design/widgets/states.dart';
import '../../util/format.dart';
import 'attachment_view.dart';

/// Every photo and file in one chat, newest first, in two tabs.
class MediaScreen extends StatelessWidget {
  const MediaScreen({super.key, required this.contactId, required this.name});

  final Uint8List contactId;
  final String name;

  // ponytail: scans the newest 2000 messages; page it if chats grow past that.
  static const _scan = 2000;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: Text('Media and files · $name', maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Photos'),
            Tab(text: 'Files'),
          ],
        ),
      ),
      body: Live<List<Message>>(
        load: (api) async => [
          for (final m in await api.conversation(contactId, _scan))
            if (!m.deleted && m.attachment != null) m,
        ],
        builder: (context, all) => TabBarView(
          children: [
            _list(context, all.where((m) => m.attachment!.kind == attachmentImage).toList(), photos: true),
            _list(context, all.where((m) => m.attachment!.kind != attachmentImage).toList(), photos: false),
          ],
        ),
      ),
    ),
  );

  Widget _list(BuildContext context, List<Message> ms, {required bool photos}) {
    if (ms.isEmpty) {
      return EmptyState(
        icon: photos ? Icons.photo_outlined : Icons.description_outlined,
        title: photos ? 'No photos yet' : 'No files yet',
        body: photos ? 'Photos you and $name share appear here.' : 'Files you and $name share appear here.',
      );
    }
    final t = Theme.of(context).textTheme;
    final c = VlColors.of(context);
    return ListView.separated(
      padding: EdgeInsets.symmetric(horizontal: Space.gutter(context), vertical: Space.m),
      itemCount: ms.length,
      separatorBuilder: (_, _) => const SizedBox(height: Space.l),
      itemBuilder: (context, i) {
        final m = ms[i];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${m.outgoing ? 'You' : name} · ${dayLabel(context, fromSecs(m.createdAtSecs))}',
              style: t.labelMedium!.copyWith(color: c.text2),
            ),
            const SizedBox(height: Space.xs),
            AttachmentView(messageId: m.messageId, info: m.attachment!, onBubble: false),
            if (m.body.isNotEmpty) ...[const SizedBox(height: Space.xs), Text(m.body, style: t.bodyMedium)],
          ],
        );
      },
    );
  }
}
