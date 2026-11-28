import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:vl_host/vl_host.dart';

import '../../app/live.dart';
import '../../design/tokens.dart';
import '../../design/widgets/formatted_text.dart';
import '../../design/widgets/states.dart';
import '../../util/format.dart';
import 'attachment_view.dart';
import 'message_list.dart' show showLinkSheet;

/// Every photo, file and link in one chat, newest first, in three tabs.
class MediaScreen extends StatelessWidget {
  const MediaScreen({super.key, required this.contactId, required this.name});

  final Uint8List contactId;
  final String name;

  // ponytail: scans the newest 2000 messages; page it if chats grow past that.
  static const _scan = 2000;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: Text('Media and files · $name', maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Photos'),
            Tab(text: 'Files'),
            Tab(text: 'Links'),
          ],
        ),
      ),
      body: Live<List<Message>>(
        load: (api) async => [
          for (final m in await api.conversation(contactId, _scan))
            if (!m.deleted && (m.attachment != null || hasLink(m.body))) m,
        ],
        builder: (context, all) {
          final files = all.where((m) => m.attachment != null);
          return TabBarView(
            children: [
              _list(context, files.where((m) => m.attachment!.kind == attachmentImage).toList(), photos: true),
              _list(context, files.where((m) => m.attachment!.kind != attachmentImage).toList(), photos: false),
              _links(context, all),
            ],
          );
        },
      ),
    ),
  );

  /// One row per link, newest first, each opened through the same check as in the chat.
  Widget _links(BuildContext context, List<Message> ms) {
    final links = [
      for (final m in ms)
        for (final p in parseFormatting(m.body))
          if (p.fmt == Fmt.link) (url: p.text, m: m),
    ];
    if (links.isEmpty) {
      return EmptyState(
        icon: Icons.link_rounded,
        title: 'No links yet',
        body: 'Web links you and $name send appear here.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: Space.s),
      itemCount: links.length,
      itemBuilder: (context, i) {
        final (:url, :m) = links[i];
        return ListTile(
          leading: const Icon(Icons.link_rounded),
          title: Text(Uri.tryParse(url)?.host ?? url, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '$url\n${m.outgoing ? 'You' : name} · ${dayLabel(context, fromSecs(m.createdAtSecs))}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          isThreeLine: true,
          onTap: () => showLinkSheet(context, url),
        );
      },
    );
  }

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
