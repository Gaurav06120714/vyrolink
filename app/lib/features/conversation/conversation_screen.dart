import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vl_host/vl_host.dart';

import '../../app/failure.dart';
import '../../app/routes.dart';
import '../../app/live.dart';
import '../../app/services.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/states.dart';
import '../../util/format.dart';
import '../chats/chats_screen.dart';
import 'attachment_view.dart';
import 'paper_screen.dart';
import 'share_view.dart';
import 'composer.dart';
import 'media_screen.dart';
import 'message_list.dart';

part 'conversation_sheets.dart';

/// Doc 16 screen 7: one-to-one conversation.
class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.contactId, required this.initialName, this.jumpTo});

  final Uint8List contactId;
  final String initialName;

  /// Open scrolled to this message (from search), highlighted.
  final Uint8List? jumpTo;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> with WidgetsBindingObserver {
  static const _page = 60;
  static const editWindowSecs = 24 * 3600;
  static const deleteWindowSecs = 72 * 3600;

  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  late final AppServices _s = context.services;

  Contact? _contact;
  List<Message> _messages = const [];
  Map<String, List<Reaction>> _reactions = const {};
  int _timer = 0;
  int _limit = _page;
  bool _loaded = false;
  bool _loadingMore = false;
  bool _pageOnly = false;

  /// Selection mode: keys of the chosen messages (empty when not selecting).
  final _picked = <String>{};
  VlFailure? _error;
  Message? _replyTo;
  Message? _editing;
  Timer? _draftTimer;
  bool _showJump = false;

  /// Jump to a message: a key per message on screen, and the one to flash.
  final _keys = <String, GlobalKey>{};
  String? _highlight;
  Timer? _highlightTimer;

  /// The oldest message that was unread when the chat opened, and how many
  /// were unread: a "New messages" line sits above it until the chat closes.
  Message? _firstNew;
  int _newCount = 0;

  /// The chat that was open before this one (a chat opened from another).
  String? _previousOpen;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _previousOpen = _s.openChat.value;
    _s.openChat.value = idKey(widget.contactId);
    _s.changes.addListener(_reload);
    _scroll.addListener(() {
      final show = _scroll.hasClients && _scroll.offset > 400;
      if (show != _showJump) setState(() => _showJump = show);
    });
    _text.addListener(_scheduleDraft);
    _restoreDraft();
    final target = widget.jumpTo;
    _reload().then((_) {
      if (!mounted) return;
      if (target != null) {
        _jump(target);
      } else if (_firstNew != null && _newCount > 5) {
        // ponytail: "more than 5" stands in for "off screen"; measure the list if it misjudges.
        _jump(_firstNew!.messageId, flash: false);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_s.openChat.value == idKey(widget.contactId)) _s.openChat.value = _previousOpen;
    _s.changes.removeListener(_reload);
    _draftTimer?.cancel();
    _highlightTimer?.cancel();
    // The chat list shows drafts: save the last one and refresh it if it changed.
    final saved = _editing == null ? _saveDraft() : Future<void>.value();
    if (_draftChanged) {
      final s = _s;
      saved.then((_) => s.bump());
    }
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  /// What the host holds as this chat's draft, to skip saves that change nothing.
  String _storedDraft = '';
  bool _draftChanged = false;

  Future<void> _restoreDraft() async {
    try {
      final d = await _s.call((api) => api.draft(widget.contactId));
      if (d != null && _text.text.isEmpty && mounted) _text.text = _storedDraft = d;
    } on VlFailure {
      // A missing draft is not worth an error.
    }
  }

  void _scheduleDraft() {
    if (_editing != null) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 700), _saveDraft);
  }

  Future<void> _saveDraft() async {
    final text = _text.text;
    if (text == _storedDraft) return;
    _storedDraft = text;
    _draftChanged = true;
    try {
      await _s.call((api) => api.saveDraft(widget.contactId, text));
    } on VlFailure {
      // Drafts are best effort.
    }
  }

  late final _load = Serial(_fetch).run;

  /// A full reload: data changed, the screen opened or the app came back.
  Future<void> _reload() {
    _pageOnly = false;
    return _load();
  }

  /// Scrolls to a message and flashes it, loading older pages until it is
  /// in the list. The list is lazy, so it walks up from the newest message
  /// until the message is built, then centres it.
  Future<void> _jump(Uint8List messageId, {bool flash = true}) async {
    final key = idKey(messageId);
    bool have() => _messages.any((m) => idKey(m.messageId) == key);
    // ponytail: pages of 500 until found; a host "position of message" call would make this one step.
    while (!have() && _messages.length >= _limit && mounted) {
      _limit += 500;
      _pageOnly = true;
      await _load();
    }
    if (!mounted) return;
    if (!have()) {
      showMessage(context, 'That message is no longer in this chat.');
      return;
    }
    setState(_picked.clear);
    await WidgetsBinding.instance.endOfFrame;
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(0);
    for (var i = 0; i < 400 && mounted; i++) {
      final ctx = _keys[key]?.currentContext;
      if (ctx != null) {
        if (!ctx.mounted) break;
        await Scrollable.ensureVisible(ctx, alignment: 0.5, duration: Motion.nav, curve: Curves.easeOutCubic);
        break;
      }
      final p = _scroll.position;
      if (p.pixels >= p.maxScrollExtent) break;
      _scroll.jumpTo(math.min(p.pixels + p.viewportDimension * 0.8, p.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || !flash) return;
    setState(() => _highlight = key);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _highlight = null);
    });
  }

  Future<void> _fetch() async {
    // Paging alone (nothing changed): keep the contact, timer and known
    // reactions, and fetch reactions only for the older messages.
    final pageOnly = _pageOnly && _contact != null;
    _pageOnly = false;
    try {
      final contact = pageOnly
          ? _contact
          : (await _s.call((api) => api.contacts()))
                .where((c) => idKey(c.contactId) == idKey(widget.contactId))
                .firstOrNull;
      final messages = await _s.call((api) => api.conversation(widget.contactId, _limit));
      final known = pageOnly ? {for (final m in _messages) idKey(m.messageId)} : const <String>{};
      final ids = [
        for (final m in messages)
          if (!m.deleted && !known.contains(idKey(m.messageId))) m.messageId,
      ];
      final reactions = {
        if (pageOnly) ..._reactions,
        for (final r in await _s.call((api) => api.reactionsFor(ids))) idKey(r.messageId): r.reactions,
      };
      final timer = pageOnly
          ? _timer
          : contact == null
          ? 0
          : await _s.call((api) => api.disappearingTimer(widget.contactId));
      // First load only, before it marks them read: where the new messages start.
      final unread = _loaded || contact == null
          ? 0
          : (await _s.call((api) => api.conversationSummaries()))
                    .where((c) => idKey(c.contact.contactId) == idKey(widget.contactId))
                    .firstOrNull
                    ?.unread ??
                0;
      if (!mounted) return;
      if (unread > 0) {
        final incoming = messages.where((m) => !m.outgoing && !m.deleted).take(unread).toList();
        _firstNew = incoming.lastOrNull;
        _newCount = unread;
      }
      setState(() {
        _contact = contact;
        _messages = messages;
        _reactions = reactions;
        _timer = timer;
        _loaded = true;
        _error = null;
        _loadingMore = false;
      });
      final visible = ModalRoute.of(context)?.isCurrent ?? true;
      final foreground = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (!pageOnly && contact != null && visible && foreground && messages.any((m) => !m.outgoing)) {
        final n = await _s.call((api) => api.markRead(widget.contactId));
        if (n > 0) _s.bump();
      }
    } on VlFailure catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _loadMore() {
    if (_loadingMore || _messages.length < _limit) return;
    _loadingMore = true;
    _limit += _page;
    _pageOnly = true;
    _load();
  }

  Future<bool> _send(String text) async {
    try {
      final editing = _editing;
      if (editing != null) {
        await _s.mutate((api) => api.editMessage(widget.contactId, editing.messageId, text));
      } else {
        await _s.mutate((api) => api.sendMessage(widget.contactId, text, _replyTo?.messageId, false));
        _draftTimer?.cancel();
        _storedDraft = '';
        _draftChanged = true;
        _s.call((api) => api.saveDraft(widget.contactId, '')).ignore();
      }
      setState(() {
        _replyTo = null;
        _editing = null;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return true;
    } on VlFailure catch (e) {
      if (mounted) showMessage(context, e.message);
      return false;
    }
  }

  Future<void> _attach() async {
    final choice = await chooseShare(context);
    if (choice == null || !mounted) return;
    if (choice == shareLocation) return _shareLocation();
    if (choice == sharePoll) return _sendPoll();
    final picked = await pickAttachment(context, choice);
    if (picked == null) return;
    final (file, kind, caption) = picked;
    try {
      await _s.mutate(
        (api) => api.sendAttachment(widget.contactId, kind, file.name, file.data!, caption, _replyTo?.messageId),
      );
      HapticFeedback.lightImpact();
      if (!mounted) return;
      setState(() => _replyTo = null);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on VlFailure catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  /// ADR-034: one fix, only after the person confirms whom it goes to.
  Future<void> _shareLocation() async {
    final name = _contact?.displayName ?? widget.initialName;
    final ok = await _confirmShare(name);
    if (!ok || !mounted) return;
    try {
      final fix = await _s.call((api) => api.currentLocation());
      if (!mounted) return;
      if (fix == null) {
        showMessage(context, 'Location is off or not allowed for VYRO LINK. Turn it on in Settings to share it.');
        return;
      }
      await _s.mutate((api) => api.sendLocation(widget.contactId, fix));
      HapticFeedback.lightImpact();
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    } on VlFailure catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<bool> _confirmShare(String name) async =>
      await showAdaptiveDialog<bool>(
        context: context,
        builder: (c) => AlertDialog.adaptive(
          title: Text('Share your location with $name?'),
          content: const Text(
            'Your current position is sent once, end-to-end encrypted. Phones that carry it cannot read it. '
            'VYRO LINK does not track you or share it again.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Share')),
          ],
        ),
      ) ??
      false;

  Future<void> _sendPoll() async {
    final p = await composePoll(context);
    if (p == null || !mounted) return;
    await _run((api) => api.sendPoll(widget.contactId, p.question, p.options, p.multi));
    if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
  }

  Message? _find(BubbleData b) => _messages.where((m) => idKey(m.messageId) == b.key).firstOrNull;

  Future<void> _run(Future<void> Function(VlHostApi api) op, [String? done]) async {
    try {
      await _s.mutate(op);
      if (done != null && mounted) showMessage(context, done);
    } on VlFailure catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  /// Double-tap: the first reaction, or remove it if it is already mine.
  void _quickReact(BubbleData b) {
    final m = _find(b);
    if (m == null || _s.startup.reactions.isEmpty) return;
    final mine = _reactions[b.key]?.where((r) => r.fromMe).firstOrNull?.reaction ?? 0;
    HapticFeedback.lightImpact();
    _run((api) => api.react(widget.contactId, m.messageId, mine == 1 ? 0 : 1));
  }

  void _startSelect(Message m) => setState(() => _picked.add(idKey(m.messageId)));

  void _togglePick(BubbleData b) =>
      setState(() => _picked.contains(b.key) ? _picked.remove(b.key) : _picked.add(b.key));

  /// The chosen messages, oldest first, that still exist.
  List<Message> get _pickedMessages => [
    for (final m in _messages.reversed)
      if (_picked.contains(idKey(m.messageId))) m,
  ];

  Future<void> _copyPicked() async {
    final text = [
      for (final m in _pickedMessages)
        if (!m.deleted && m.body.isNotEmpty) m.body,
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(_picked.clear);
    showMessage(context, 'Copied');
  }

  /// Stars all of them, or unstars all if every one is already starred.
  Future<void> _starPicked() async {
    final ms = _pickedMessages.where((m) => !m.deleted).toList();
    final star = !ms.every((m) => m.starred);
    setState(_picked.clear);
    await _run((api) async {
      for (final m in ms) {
        await api.setStarred(m.messageId, star);
      }
    }, star ? 'Starred' : 'Unstarred');
  }

  Future<void> _deletePicked() async {
    final ms = _pickedMessages;
    final ok = await _confirm(
      'Delete ${ms.length == 1 ? 'this message' : '${ms.length} messages'} from this ${kIsWeb ? 'browser' : 'phone'}?',
      'They stay on $_name\'s ${kIsWeb ? 'device' : 'phone'}.',
      'Delete',
    );
    if (!ok || !mounted) return;
    setState(_picked.clear);
    await _run((api) async {
      for (final m in ms) {
        await api.deleteForMe(m.messageId);
      }
    }, 'Deleted');
  }

  String get _name => _contact?.displayName ?? widget.initialName;

  PreferredSizeWidget _selectionBar() => AppBar(
    leading: IconButton(
      tooltip: 'Cancel selection',
      icon: const Icon(Icons.close_rounded),
      onPressed: () => setState(_picked.clear),
    ),
    title: Text('${_picked.length} selected'),
    actions: [
      IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy_rounded), onPressed: _copyPicked),
      IconButton(tooltip: 'Star', icon: const Icon(Icons.star_outline_rounded), onPressed: _starPicked),
      IconButton(tooltip: 'Delete for me', icon: const Icon(Icons.delete_outline_rounded), onPressed: _deletePicked),
    ],
  );

  void _startReply(Message m) {
    setState(() {
      _editing = null;
      _replyTo = m;
    });
    _focus.requestFocus();
  }

  void _startEdit(Message m) {
    setState(() {
      _replyTo = null;
      _editing = m;
    });
    _text.text = m.body;
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    final t = Theme.of(context).textTheme;
    final contact = _contact;
    final name = contact?.displayName ?? widget.initialName;
    final subtitle = _timer > 0
        ? 'Disappearing: ${timerLabel(_timer)}'
        : (contact?.verified ?? false)
        ? 'Verified'
        : 'Not verified';

    final items = [for (final m in _messages) BubbleData.fromMessage(m, _reactions[idKey(m.messageId)] ?? const [])];

    // Messages deleted elsewhere drop out of the selection.
    final live = {for (final b in items) b.key};
    _picked.retainWhere(live.contains);
    _keys.removeWhere((k, _) => !live.contains(k));
    final selecting = _picked.isNotEmpty;

    return PopScope(
      // Back leaves selection mode first.
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_picked.clear);
      },
      child: Scaffold(
        appBar: selecting
            ? _selectionBar()
            : AppBar(
                titleSpacing: 0,
                centerTitle: false,
                title: Semantics(
                  button: true,
                  label: '$name, $subtitle. Contact details',
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(Radii.card),
                    onTap: () => Routes.contact(context, widget.contactId),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.xs, horizontal: Space.xs),
                      child: Row(
                        children: [
                          Avatar(name: name, seed: widget.contactId, size: 36),
                          const SizedBox(width: Space.m),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(name, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                                Row(
                                  children: [
                                    if (_timer > 0)
                                      Icon(Icons.timer_outlined, size: 13, color: c.text2)
                                    else
                                      VerifiedBadge(verified: contact?.verified ?? false, size: 13),
                                    const SizedBox(width: 4),
                                    Flexible(child: Text(subtitle, style: t.bodySmall, maxLines: 1)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_horiz_rounded),
                    onSelected: (v) => switch (v) {
                      'search' => Routes.search(context, contactId: widget.contactId),
                      'timer' => _chooseTimer(),
                      'pinned' => _showFlagged(true),
                      'starred' => _showFlagged(false),
                      'media' => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => MediaScreen(contactId: widget.contactId, name: name),
                        ),
                      ),
                      'export' => _exportChat(),
                      'clear' => _clearChat(),
                      'mute' => _s.toggleMuted(idKey(widget.contactId)),
                      _ => Routes.contact(context, widget.contactId),
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'search', child: Text('Search in chat')),
                      PopupMenuItem(
                        value: 'mute',
                        child: Text(
                          _s.mutedChats.value.contains(idKey(widget.contactId)) ? 'Unmute' : 'Mute notifications',
                        ),
                      ),
                      const PopupMenuItem(value: 'timer', child: Text('Disappearing messages')),
                      const PopupMenuItem(value: 'pinned', child: Text('Pinned messages')),
                      const PopupMenuItem(value: 'starred', child: Text('Starred messages')),
                      const PopupMenuItem(value: 'media', child: Text('Media and files')),
                      const PopupMenuItem(value: 'export', child: Text('Export chat')),
                      const PopupMenuItem(value: 'clear', child: Text('Clear chat')),
                      const PopupMenuItem(value: 'contact', child: Text('Contact details')),
                    ],
                  ),
                ],
              ),
        body: Column(
          children: [
            const RelayBanner(),
            Expanded(
              child: _error != null && !_loaded
                  ? ErrorState(failure: _error!, onRetry: _reload)
                  : !_loaded
                  ? const SizedBox.shrink()
                  : contact == null
                  ? const EmptyState(
                      icon: Icons.person_off_outlined,
                      title: 'Contact not found',
                      body: 'This contact is no longer on this phone.',
                    )
                  : Stack(
                      children: [
                        MessageList(
                          items: items,
                          controller: _scroll,
                          reactionSet: _s.startup.reactions,
                          onLongPress: selecting ? _togglePick : _actions,
                          onTap: selecting ? _togglePick : null,
                          selected: _picked,
                          onReply: (b) {
                            final m = _find(b);
                            if (m != null) _startReply(m);
                          },
                          onQuickReact: _quickReact,
                          onNearTop: _loadMore,
                          keyFor: (k) => _keys.putIfAbsent(k, GlobalKey.new),
                          highlight: _highlight,
                          onJump: _jump,
                          newFrom: _firstNew == null ? null : idKey(_firstNew!.messageId),
                          newCount: _newCount,
                          header: _messages.length < _limit ? _FirstNotice(name: name) : null,
                        ),
                        PositionedDirectional(
                          end: Space.l,
                          bottom: Space.l,
                          child: IgnorePointer(
                            ignoring: !_showJump,
                            child: ExcludeSemantics(
                              excluding: !_showJump,
                              child: AnimatedScale(
                                scale: _showJump ? 1 : 0,
                                duration: Motion.micro,
                                child: FloatingActionButton.small(
                                  heroTag: null,
                                  tooltip: 'Jump to newest',
                                  backgroundColor: c.surface,
                                  foregroundColor: c.text,
                                  onPressed: () =>
                                      _scroll.animateTo(0, duration: Motion.nav, curve: Curves.easeOutCubic),
                                  child: const Icon(Icons.keyboard_arrow_down_rounded),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            if (contact != null && contact.blocked)
              Material(
                color: c.surface,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('You blocked $name. You will not receive their messages.', style: t.bodyMedium),
                        ),
                        TextButton(
                          onPressed: () => _run((api) => api.setBlocked(widget.contactId, false), 'Unblocked'),
                          child: const Text('Unblock'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (contact != null && !selecting)
              Composer(
                controller: _text,
                focusNode: _focus,
                maxBytes: _s.startup.maxTextBytes,
                quickReplies: _s.quickReplies.value,
                onSend: _send,
                context: _editing != null
                    ? ComposerContext(icon: Icons.edit_rounded, title: 'Editing', text: _editing!.body)
                    : _replyTo != null
                    ? ComposerContext(
                        icon: Icons.reply_rounded,
                        title: 'Replying to ${_replyTo!.outgoing ? 'yourself' : name}',
                        text: _replyTo!.body,
                      )
                    : null,
                onAttach: _editing == null ? _attach : null,
                onCancelContext: () {
                  if (_editing != null) _text.clear();
                  setState(() {
                    _editing = null;
                    _replyTo = null;
                  });
                },
              ),
          ],
        ),
      ),
    );
  }
}
