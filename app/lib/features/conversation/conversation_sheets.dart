part of 'conversation_screen.dart';

// The conversation's sheets and dialogs: message actions, forward, timer,
// pinned and starred lists. Split out of conversation_screen.dart to keep it
// readable; they share its state.
extension _Sheets on _ConversationScreenState {
  void _actions(BubbleData b) {
    final m = _find(b);
    if (m == null) return;
    HapticFeedback.selectionClick();
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final age = now - m.createdAtSecs;
    final mine = _reactions[b.key]?.where((r) => r.fromMe).firstOrNull?.reaction ?? 0;
    final set = _s.startup.reactions;
    final name = _contact?.displayName ?? widget.initialName;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) {
        void close() => Navigator.pop(sheet);
        return SingleChildScrollView(
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(sheet).bottom + Space.s),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!m.deleted && set.isNotEmpty)
                LayoutBuilder(
                  // One row of 48 dp targets; scrolls sideways only on very narrow screens.
                  builder: (context, box) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: Space.s),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth - Space.l),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (var i = 0; i < set.length; i++)
                            _ReactionButton(
                              emoji: set[i],
                              selected: mine == i + 1,
                              onTap: () {
                                close();
                                _run((api) => api.react(widget.contactId, m.messageId, mine == i + 1 ? 0 : i + 1));
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!m.deleted) ...[
                ListTile(
                  leading: const Icon(Icons.reply_rounded),
                  title: const Text('Reply'),
                  onTap: () {
                    close();
                    _startReply(m);
                  },
                ),
                if (m.body.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.copy_rounded),
                    title: const Text('Copy'),
                    onTap: () {
                      close();
                      Clipboard.setData(ClipboardData(text: m.body));
                      showMessage(context, 'Copied');
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.checklist_rounded),
                  title: const Text('Select'),
                  onTap: () {
                    close();
                    _startSelect(m);
                  },
                ),
                if (m.outgoing && age < _ConversationScreenState.editWindowSecs && m.attachment == null)
                  ListTile(
                    leading: const Icon(Icons.edit_rounded),
                    title: const Text('Edit'),
                    onTap: () {
                      close();
                      _startEdit(m);
                    },
                  ),
                if (m.attachment == null)
                  ListTile(
                    leading: const Icon(Icons.shortcut_rounded),
                    title: const Text('Forward'),
                    onTap: () {
                      close();
                      _forward(m);
                    },
                  ),
                ListTile(
                  leading: Icon(m.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded),
                  title: Text(m.pinned ? 'Unpin' : 'Pin'),
                  onTap: () {
                    close();
                    _run((api) => api.setPinned(m.messageId, !m.pinned));
                  },
                ),
                ListTile(
                  leading: Icon(m.starred ? Icons.star_outline_rounded : Icons.star_rounded),
                  title: Text(m.starred ? 'Remove star' : 'Star'),
                  onTap: () {
                    close();
                    _run((api) => api.setStarred(m.messageId, !m.starred));
                  },
                ),
              ],
              if (m.outgoing && !m.deleted && m.state != DeliveryState.delivered && m.attachment == null)
                ListTile(
                  leading: const Icon(Icons.qr_code_2_rounded),
                  title: const Text('Show as QR code'),
                  subtitle: const Text('For when Bluetooth can\'t reach them'),
                  onTap: () {
                    close();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PaperScreen(messageId: m.messageId, recipient: name),
                      ),
                    );
                  },
                ),
              if (m.outgoing)
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text('Delivery details'),
                  onTap: () {
                    close();
                    Routes.deliveryDetails(context, m.messageId);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Delete for me'),
                onTap: () {
                  close();
                  _run((api) => api.deleteForMe(m.messageId), 'Deleted from this phone');
                },
              ),
              if (m.outgoing && !m.deleted && age < _ConversationScreenState.deleteWindowSecs)
                ListTile(
                  leading: Icon(Icons.delete_forever_outlined, color: VlColors.of(context).err),
                  title: Text('Delete for everyone', style: TextStyle(color: VlColors.of(context).err)),
                  onTap: () async {
                    close();
                    final ok = await _confirm(
                      'Delete for everyone?',
                      'VYRO LINK asks $name\'s phone to delete it when the request arrives. If they have already read or copied it, it cannot be recalled.',
                      'Delete',
                    );
                    if (ok) _run((api) => api.deleteForEveryone(widget.contactId, m.messageId));
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showAdaptiveDialog<bool>(
        context: context,
        builder: (c) => AlertDialog.adaptive(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              style: TextButton.styleFrom(foregroundColor: VlColors.of(c).err),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _forward(Message m) async {
    final contacts = (await _s.call((api) => api.contacts())).where((c) => !c.blocked).toList();
    if (!mounted) return;
    final target = await showModalBottomSheet<Contact>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.s),
            child: Text('Forward to', style: Theme.of(sheet).textTheme.headlineSmall),
          ),
          for (final c in contacts)
            ListTile(
              leading: Avatar(name: c.displayName, seed: c.contactId, size: 40),
              title: Text(c.displayName),
              onTap: () => Navigator.pop(sheet, c),
            ),
        ],
      ),
    );
    if (target == null) return;
    await _run((api) => api.sendMessage(target.contactId, m.body, null, true), 'Forwarded to ${target.displayName}');
  }

  void _chooseTimer() => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (sheet) => RadioGroup<int>(
      groupValue: _timer,
      onChanged: (v) {
        Navigator.pop(sheet);
        if (v != null) _run((api) => api.setDisappearingTimer(widget.contactId, v));
      },
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.s),
            child: Text('Disappearing messages', style: Theme.of(sheet).textTheme.headlineSmall),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.s),
            child: Text(
              'New messages are removed from both phones this long after they are read. Someone can still copy or photograph a message before then.',
              style: Theme.of(sheet).textTheme.bodySmall,
            ),
          ),
          for (final e in timerChoices.entries) RadioListTile<int>(value: e.key, title: Text(e.value)),
        ],
      ),
    ),
  );

  void _showFlagged(bool pinned) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheet) => FutureBuilder<List<Message>>(
      future: _s.call((api) => api.flagged(widget.contactId, pinned)),
      builder: (context, snap) {
        final items = snap.data ?? const <Message>[];
        return ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.s),
              child: Text(
                pinned ? 'Pinned messages' : 'Starred messages',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            if (snap.hasData && items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: Text(
                  pinned ? 'Long-press a message and choose Pin.' : 'Long-press a message and choose Star.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            for (final m in items)
              ListTile(
                leading: Icon(pinned ? Icons.push_pin_rounded : Icons.star_rounded),
                title: Text(m.body, maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${m.outgoing ? 'You' : _contact?.displayName ?? ''} · ${fullStamp(context, m.createdAtSecs)}',
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _FirstNotice extends StatelessWidget {
  const _FirstNotice({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xl, Space.l, Space.l),
      child: Container(
        padding: const EdgeInsets.all(Space.l),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(Radii.card)),
        child: Column(
          children: [
            Icon(Icons.lock_outline_rounded, color: c.text2, size: 20),
            const SizedBox(height: Space.s),
            Text(
              kIsWeb
                  ? 'Messages are end-to-end encrypted here and pass through the VYRO LINK mailbox, which cannot '
                        'read them. You will see Delivered only when $name\'s device confirms it.'
                  : 'Messages are end-to-end encrypted and travel phone to phone, so they can take a while. '
                        'You will see Delivered only when $name\'s phone confirms it.',
              style: t.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReactionButton extends StatelessWidget {
  const _ReactionButton({required this.emoji, required this.selected, required this.onTap});
  final String emoji;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? 'Remove reaction $emoji' : 'React $emoji',
      excludeSemantics: true,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: selected ? c.accent.withValues(alpha: 0.16) : null),
          child: Text(emoji, style: const TextStyle(fontSize: 24)),
        ),
      ),
    );
  }
}
