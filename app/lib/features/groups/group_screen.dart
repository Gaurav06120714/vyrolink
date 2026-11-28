import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vl_host/vl_host.dart';

import '../../app/failure.dart';
import '../../app/live.dart';
import '../../app/routes.dart';
import '../../app/services.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/states.dart';
import '../../util/format.dart';
import '../chats/chats_screen.dart';
import '../conversation/composer.dart';
import '../conversation/conversation_screen.dart' show groupTranscript;
import '../conversation/message_list.dart';
import '../conversation/share_view.dart';
import 'new_group_screen.dart';

/// A small group (ADR-024): pairwise copies to each member; delivery is shown
/// as how many members' phones confirmed with authenticated receipts.
class GroupScreen extends StatefulWidget {
  const GroupScreen({super.key, required this.groupId, required this.initialName});

  final Uint8List groupId;
  final String initialName;

  @override
  State<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends State<GroupScreen> {
  static const _page = 60;

  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  late final AppServices _s = context.services;

  Group? _group;
  List<GroupMessage> _messages = const [];
  List<Contact> _contacts = const [];
  Uint8List? _me;
  final _keys = <String, GlobalKey>{};
  String? _highlight;
  Timer? _highlightTimer;
  GroupDelivery? _delivery;
  GroupMessage? _replyTo;
  int _limit = _page;
  bool _loaded = false;
  VlFailure? _error;

  /// The chat that was open before this one; this group's messages do not pop up while it is open.
  String? _previousOpen;

  @override
  void initState() {
    super.initState();
    _previousOpen = _s.openChat.value;
    _s.openChat.value = idKey(widget.groupId);
    _s.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    if (_s.openChat.value == idKey(widget.groupId)) _s.openChat.value = _previousOpen;
    _s.changes.removeListener(_load);
    _highlightTimer?.cancel();
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  late final _load = Serial(_fetch).run;

  Future<void> _fetch() async {
    try {
      _me ??= await _s.call((api) => api.myFingerprint());
      final group = (await _s.call((api) => api.groups()))
          .where((g) => idKey(g.groupId) == idKey(widget.groupId))
          .firstOrNull;
      final messages = group == null
          ? <GroupMessage>[]
          : await _s.call((api) => api.groupMessages(widget.groupId, _limit));
      final newestMine = messages.where((m) => m.outgoing).firstOrNull;
      final delivery = newestMine == null ? null : await _s.call((api) => api.groupDelivery(newestMine.groupMsgId));
      final contacts = await _s.call((api) => api.contacts());
      if (!mounted) return;
      final live = {for (final m in messages) idKey(m.groupMsgId)};
      _keys.removeWhere((k, _) => !live.contains(k));
      setState(() {
        _group = group;
        _messages = messages;
        _contacts = contacts;
        _delivery = delivery;
        _loaded = true;
        _error = null;
      });
    } on VlFailure catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  String _author(Uint8List fp) =>
      _group?.members.where((m) => idKey(m.fingerprint) == idKey(fp)).firstOrNull?.name ?? 'Former member';

  /// Scrolls to a message and flashes it, loading older pages until it is in the list.
  Future<void> _jump(Uint8List id) async {
    final key = idKey(id);
    bool have() => _messages.any((m) => idKey(m.groupMsgId) == key);
    while (!have() && _messages.length >= _limit && mounted) {
      _limit += 500;
      await _load();
    }
    if (!mounted) return;
    if (!have()) return showMessage(context, 'That message is no longer in this group.');
    await scrollToBubble(_scroll, () => _keys[key]);
    if (!mounted) return;
    setState(() => _highlight = key);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _highlight = null);
    });
  }

  Future<void> _search() async {
    final all = _s.call((api) => api.groupMessages(widget.groupId, 1000000));
    final id = await showModalBottomSheet<Uint8List>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => _GroupSearch(messages: all, author: (m) => m.outgoing ? 'You' : _author(m.authorFingerprint)),
    );
    if (id != null) await _jump(id);
  }

  /// Saves the group's messages as plain text, after saying the file is not protected.
  Future<void> _export() async {
    final name = _group?.name ?? widget.initialName;
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (d) => AlertDialog.adaptive(
        title: const Text('Export this group?'),
        content: const Text(
          'This saves the messages as a plain text file. The file is not encrypted: anyone who opens it can read it.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Export')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final all = await _s.call((api) => api.groupMessages(widget.groupId, 1000000));
      if (!mounted) return;
      final text = groupTranscript(
        name,
        all.reversed,
        (m) => _author(m.authorFingerprint),
        (secs) => fullStamp(context, secs),
      );
      await _s.call((api) => api.shareFile('VYRO LINK group $name.txt', Uint8List.fromList(utf8.encode(text))));
    } on VlFailure catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _toggleMute() async {
    final muted = _s.mutedChats.value.contains(idKey(widget.groupId));
    await _s.toggleMuted(idKey(widget.groupId));
    if (mounted) showMessage(context, muted ? 'Notifications on for this group' : 'Muted. Messages still arrive.');
  }

  Future<bool> _send(String text) async {
    try {
      await _s.mutate((api) => api.sendGroupMessage(widget.groupId, text, _replyTo?.groupMsgId));
      setState(() => _replyTo = null);
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return true;
    } on VlFailure catch (e) {
      if (mounted) showMessage(context, e.message);
      return false;
    }
  }

  void _actions(BubbleData b) {
    final m = _messages.where((x) => idKey(x.groupMsgId) == b.key).firstOrNull;
    if (m == null) return;
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!(_group?.left ?? true))
              ListTile(
                leading: const Icon(Icons.reply_rounded),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.pop(sheet);
                  setState(() => _replyTo = m);
                  _focus.requestFocus();
                },
              ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy'),
              onTap: () {
                Navigator.pop(sheet);
                Clipboard.setData(ClipboardData(text: m.body));
                showMessage(context, 'Copied');
              },
            ),
          ],
        ),
      ),
    );
  }

  void _info() => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheet) => _GroupInfo(group: _group!, me: _me!, contacts: _contacts),
  );

  /// ADR-035: a poll goes to every member as its own encrypted copy.
  Future<void> _poll() async {
    final p = await composePoll(context);
    if (p == null || !mounted) return;
    try {
      await context.services.mutate((api) => api.sendGroupPoll(widget.groupId, p.question, p.options, p.multi));
    } on VlFailure catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    final t = Theme.of(context).textTheme;
    final group = _group;
    final name = group?.name ?? widget.initialName;
    final d = _delivery;
    final status = d == null
        ? null
        : d.sent == 0
        ? null
        : d.delivered == d.sent
        ? 'Delivered to everyone'
        : 'Delivered to ${d.delivered} of ${d.sent}';
    final items = [
      for (final m in _messages)
        BubbleData(
          id: m.groupMsgId,
          outgoing: m.outgoing,
          body: m.body,
          createdAtSecs: m.createdAtSecs,
          author: m.outgoing ? null : _author(m.authorFingerprint),
          status: m.outgoing ? status : null,
          replyTo: m.replyTo,
          poll: m.poll,
        ),
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        centerTitle: false,
        title: InkWell(
          borderRadius: BorderRadius.circular(Radii.card),
          onTap: group == null ? null : _info,
          child: Padding(
            padding: const EdgeInsets.all(Space.xs),
            child: Row(
              children: [
                Avatar(name: name, seed: widget.groupId, size: 36, group: true),
                const SizedBox(width: Space.m),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(name, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (group != null)
                        Text(
                          group.members
                              .map((m) => idKey(m.fingerprint) == idKey(_me ?? Uint8List(0)) ? 'You' : m.name)
                              .join(', '),
                          style: t.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (group != null && !group.left)
            IconButton(tooltip: 'New poll', onPressed: _poll, icon: const Icon(Icons.poll_outlined)),
          if (group != null)
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) => switch (v) {
                'search' => _search(),
                'mute' => _toggleMute(),
                'export' => _export(),
                _ => _info(),
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'search', child: Text('Search in group')),
                PopupMenuItem(
                  value: 'mute',
                  child: Text(
                    _s.mutedChats.value.contains(idKey(widget.groupId)) ? 'Unmute notifications' : 'Mute notifications',
                  ),
                ),
                const PopupMenuItem(value: 'export', child: Text('Export chat')),
                const PopupMenuItem(value: 'info', child: Text('Group details')),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          const RelayBanner(),
          Expanded(
            child: _error != null && !_loaded
                ? ErrorState(failure: _error!, onRetry: _load)
                : !_loaded
                ? const SizedBox.shrink()
                : group == null
                ? const EmptyState(
                    icon: Icons.group_off_outlined,
                    title: 'Group not found',
                    body: 'This group is no longer on this phone.',
                  )
                : MessageList(
                    items: items,
                    controller: _scroll,
                    reactionSet: const [],
                    onLongPress: _actions,
                    keyFor: (k) => _keys.putIfAbsent(k, GlobalKey.new),
                    highlight: _highlight,
                    onJump: _jump,
                    // Swipe to reply, unless I left the group.
                    onReply: (_group?.left ?? true)
                        ? null
                        : (b) {
                            final m = _messages.where((x) => idKey(x.groupMsgId) == b.key).firstOrNull;
                            if (m == null) return;
                            setState(() => _replyTo = m);
                            _focus.requestFocus();
                          },
                    onNearTop: () {
                      if (_messages.length >= _limit) {
                        _limit += _page;
                        _load();
                      }
                    },
                    header: _messages.length < _limit
                        ? Padding(
                            padding: const EdgeInsets.all(Space.l),
                            child: Text(
                              'Each message is encrypted separately for every member and travels phone to phone.',
                              style: t.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          )
                        : null,
                  ),
          ),
          if (group != null && group.left)
            Material(
              color: c.surface,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(Space.l),
                  child: Text(
                    'You are no longer a member of this group.',
                    style: t.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else if (group != null)
            Composer(
              controller: _text,
              focusNode: _focus,
              maxBytes: _s.startup.maxTextBytes,
              quickReplies: _s.quickReplies.value,
              onSend: _send,
              hint: 'Message $name',
              context: _replyTo == null
                  ? null
                  : ComposerContext(
                      icon: Icons.reply_rounded,
                      title: 'Replying to ${_replyTo!.outgoing ? 'yourself' : _author(_replyTo!.authorFingerprint)}',
                      text: _replyTo!.body,
                    ),
              onCancelContext: () => setState(() => _replyTo = null),
            ),
        ],
      ),
    );
  }
}

/// Searches every message in the group; picking one returns its id.
class _GroupSearch extends StatefulWidget {
  const _GroupSearch({required this.messages, required this.author});
  final Future<List<GroupMessage>> messages;
  final String Function(GroupMessage m) author;

  @override
  State<_GroupSearch> createState() => _GroupSearchState();
}

class _GroupSearchState extends State<_GroupSearch> {
  String _q = '';

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.85,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(Space.l),
          child: TextField(
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search in group'),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<GroupMessage>>(
            future: widget.messages,
            builder: (context, snap) {
              if (snap.hasError) return const Center(child: Text('Could not load messages.'));
              final all = snap.data;
              if (all == null) return const Center(child: CircularProgressIndicator());
              if (_q.isEmpty) return const SizedBox.shrink();
              final hits = all.where((m) => (m.poll?.question ?? m.body).toLowerCase().contains(_q)).take(200).toList();
              if (hits.isEmpty) return const Center(child: Text('No messages found'));
              return ListView.builder(
                itemCount: hits.length,
                itemBuilder: (context, i) => ListTile(
                  title: Text(widget.author(hits[i])),
                  subtitle: Text(hits[i].poll?.question ?? hits[i].body, maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: Text(shortStamp(context, hits[i].createdAtSecs), style: Theme.of(context).textTheme.bodySmall),
                  onTap: () => Navigator.pop(context, hits[i].groupMsgId),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _GroupInfo extends StatelessWidget {
  const _GroupInfo({required this.group, required this.me, required this.contacts});
  final Group group;
  final Uint8List me;
  final List<Contact> contacts;

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    final t = Theme.of(context).textTheme;
    final creator = idKey(group.creatorFingerprint) == idKey(me);
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + Space.l),
      children: [
        Center(
          child: Avatar(name: group.name, seed: group.groupId, size: 64, group: true),
        ),
        const SizedBox(height: Space.m),
        Text(group.name, style: t.headlineSmall, textAlign: TextAlign.center),
        SectionHeader('${group.members.length} members'),
        for (final m in group.members)
          Builder(
            builder: (context) {
              // A member I have also paired with: tap to message them alone.
              final contact = idKey(m.fingerprint) == idKey(me)
                  ? null
                  : contacts.where((x) => !x.blocked && idKey(x.fingerprint) == idKey(m.fingerprint)).firstOrNull;
              return ListTile(
                leading: Avatar(name: m.name, seed: m.fingerprint, size: 40),
                title: Text(idKey(m.fingerprint) == idKey(me) ? 'You' : m.name),
                subtitle: idKey(m.fingerprint) == idKey(group.creatorFingerprint) ? const Text('Creator') : null,
                trailing: contact == null
                    ? null
                    : Icon(Icons.chat_bubble_outline_rounded, color: c.text2, semanticLabel: 'Message ${m.name}'),
                onTap: contact == null
                    ? null
                    : () {
                        Navigator.pop(context);
                        Routes.conversation(context, contact);
                      },
              );
            },
          ),
        if (!group.left) ...[
          if (creator)
            ListTile(
              leading: const Icon(Icons.group_outlined),
              title: const Text('Change members'),
              onTap: () {
                Navigator.pop(context);
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NewGroupScreen(group: group)));
              },
            ),
          ListTile(
            leading: Icon(Icons.logout_rounded, color: c.err),
            title: Text('Leave group', style: TextStyle(color: c.err)),
            onTap: () async {
              final ok = await showAdaptiveDialog<bool>(
                context: context,
                builder: (d) => AlertDialog.adaptive(
                  title: const Text('Leave this group?'),
                  content: const Text(
                    'Members are told when your message reaches them. You keep the messages on this phone.',
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                    TextButton(
                      onPressed: () => Navigator.pop(d, true),
                      style: TextButton.styleFrom(foregroundColor: c.err),
                      child: const Text('Leave'),
                    ),
                  ],
                ),
              );
              if (ok == true && context.mounted) {
                try {
                  await context.services.mutate((api) => api.leaveGroup(group.groupId));
                  if (context.mounted) Navigator.pop(context);
                } on VlFailure catch (e) {
                  if (context.mounted) showMessage(context, e.message);
                }
              }
            },
          ),
        ],
        Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Text(
            'Only the creator can change members. A member could send different text to different people; '
            'VYRO LINK cannot detect that in groups (same as other pairwise group designs).',
            style: t.bodySmall,
          ),
        ),
      ],
    );
  }
}
