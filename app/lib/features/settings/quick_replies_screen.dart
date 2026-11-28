import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../design/tokens.dart';
import '../../design/widgets/states.dart';

/// Saved phrases. In a chat, type "/" and pick one to fill the message box.
/// Kept on this device only, like every other setting.
class QuickRepliesScreen extends StatelessWidget {
  const QuickRepliesScreen({super.key});

  static const maxReplies = 20;
  static const maxLength = 200;

  Future<void> _edit(BuildContext context, List<String> replies, [int? index]) async {
    final s = context.services;
    final text = await askName(
      context,
      title: index == null ? 'New quick reply' : 'Edit quick reply',
      initial: index == null ? '' : replies[index],
      maxLength: maxLength,
      sentences: true,
    );
    if (text == null || text.isEmpty) return;
    final next = [...replies];
    index == null ? next.add(text) : next[index] = text;
    await s.setQuickReplies(next);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.services;
    final c = VlColors.of(context);
    return ValueListenableBuilder<List<String>>(
      valueListenable: s.quickReplies,
      builder: (context, replies, _) => Scaffold(
        appBar: AppBar(title: const Text('Quick replies')),
        floatingActionButton: replies.length >= maxReplies
            ? null
            : FloatingActionButton(
                heroTag: null,
                tooltip: 'Add quick reply',
                onPressed: () => _edit(context, replies),
                child: const Icon(Icons.add_rounded),
              ),
        body: replies.isEmpty
            ? const EmptyState(
                icon: Icons.bolt_rounded,
                title: 'No quick replies yet',
                body: 'Save phrases you send often. In a chat, type / to pick one.',
              )
            : ReorderableListView.builder(
                padding: const EdgeInsets.only(bottom: 96),
                itemCount: replies.length,
                // `to` is the final position, already adjusted for the removal.
                onReorderItem: (from, to) {
                  final next = [...replies];
                  next.insert(to, next.removeAt(from));
                  s.setQuickReplies(next);
                },
                itemBuilder: (context, i) => ListTile(
                  key: ValueKey('$i:${replies[i]}'),
                  title: Text(replies[i], maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: () => _edit(context, replies, i),
                  trailing: IconButton(
                    tooltip: 'Delete',
                    icon: Icon(Icons.delete_outline_rounded, color: c.text2),
                    onPressed: () => s.setQuickReplies([...replies]..removeAt(i)),
                  ),
                ),
              ),
      ),
    );
  }
}
