import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:vl_host/vl_host.dart';

import '../../app/services.dart';
import '../../design/tokens.dart';
import '../../design/widgets/delivery.dart';
import '../../design/widgets/formatted_text.dart';
import '../../design/widgets/states.dart';
import '../../util/format.dart';
import 'attachment_view.dart';
import 'share_view.dart';

/// Scrolls a [MessageList] to a bubble that is in its items. The list is
/// lazy and reversed, so this walks up from the newest message until the
/// bubble is built ([bubble] then has a context), and centres it.
Future<void> scrollToBubble(ScrollController scroll, GlobalKey? Function() bubble) async {
  await WidgetsBinding.instance.endOfFrame;
  if (!scroll.hasClients) return;
  scroll.jumpTo(0);
  for (var i = 0; i < 400; i++) {
    final ctx = bubble()?.currentContext;
    if (ctx != null) {
      if (ctx.mounted) {
        await Scrollable.ensureVisible(ctx, alignment: 0.5, duration: Motion.nav, curve: Curves.easeOutCubic);
      }
      return;
    }
    if (!scroll.hasClients) return;
    final p = scroll.position;
    if (p.pixels >= p.maxScrollExtent) return;
    scroll.jumpTo(math.min(p.pixels + p.viewportDimension * 0.8, p.maxScrollExtent));
    await WidgetsBinding.instance.endOfFrame;
  }
}

/// What a bubble shows, for one-to-one and group messages alike.
class BubbleData {
  BubbleData({
    required this.id,
    required this.outgoing,
    required this.body,
    required this.createdAtSecs,
    this.author,
    this.state,
    this.status,
    this.deleted = false,
    this.edited = false,
    this.forwarded = false,
    this.pinned = false,
    this.starred = false,
    this.disappearsAtSecs,
    this.replyTo,
    this.reactions = const [],
    this.attachment,
    this.location,
    this.poll,
    this.intro,
  });

  factory BubbleData.fromMessage(Message m, List<Reaction> reactions) {
    final a = m.attachment;
    // A message with an attachment is fully delivered only when every chunk
    // has its own authenticated proof; until then say how many have it.
    final partial = a != null && m.outgoing && m.state == DeliveryState.delivered && a.deliveredChunks < a.chunkCount;
    return BubbleData(
      id: m.messageId,
      outgoing: m.outgoing,
      body: m.body,
      createdAtSecs: m.createdAtSecs,
      state: m.outgoing ? m.state : null,
      deleted: m.deleted,
      edited: m.edited,
      forwarded: m.forwarded,
      pinned: m.pinned,
      starred: m.starred,
      disappearsAtSecs: m.disappearsAtSecs,
      replyTo: m.replyTo,
      reactions: reactions,
      attachment: a,
      location: m.location,
      poll: m.poll,
      intro: m.intro,
      status: partial ? 'Message delivered · ${a.deliveredChunks} of ${a.chunkCount} file parts confirmed' : null,
    );
  }

  final Uint8List id;
  final bool outgoing;
  final String body;
  final int createdAtSecs;

  /// Sender name in groups (incoming only).
  final String? author;
  final DeliveryState? state;

  /// Status line under the newest outgoing message when there is no
  /// per-message state (groups: "Delivered to 2 of 3").
  final String? status;
  final bool deleted, edited, forwarded, pinned, starred;
  final int? disappearsAtSecs;
  final Uint8List? replyTo;
  final List<Reaction> reactions;
  final AttachmentInfo? attachment;
  final LocationInfo? location;
  final PollInfo? poll;
  final IntroInfo? intro;

  String get key => idKey(id);
}

/// Reversed, virtualised list (newest at the bottom) with day separators and
/// grouping of consecutive messages from the same side within 3 minutes.
class MessageList extends StatelessWidget {
  const MessageList({
    super.key,
    required this.items,
    required this.reactionSet,
    required this.onLongPress,
    this.onReply,
    this.onQuickReact,
    this.onTap,
    this.selected = const {},
    this.controller,
    this.onNearTop,
    this.header,
    this.keyFor,
    this.highlight,
    this.onJump,
    this.newFrom,
    this.newCount = 0,
  });

  /// Newest first.
  final List<BubbleData> items;
  final List<String> reactionSet;
  final void Function(BubbleData) onLongPress;

  /// Swipe a message sideways to reply to it.
  final void Function(BubbleData)? onReply;

  /// Double-tap a message to react with the first reaction (again to remove it).
  final void Function(BubbleData)? onQuickReact;

  /// Selection mode: a tap toggles a message, and [selected] holds their keys.
  final void Function(BubbleData)? onTap;
  final Set<String> selected;
  final ScrollController? controller;
  final VoidCallback? onNearTop;

  /// Shown above the oldest message (e.g. the first-message notice).
  final Widget? header;

  /// A key per message so the screen can scroll one into view.
  final GlobalKey Function(String key)? keyFor;

  /// The message just jumped to; it flashes briefly.
  final String? highlight;

  /// Tap a reply quote: go to the message it quotes.
  final void Function(Uint8List messageId)? onJump;

  /// The first message that was unread when the chat opened; a "New
  /// messages" line goes above it.
  final String? newFrom;
  final int newCount;

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    final byId = {for (final m in items) m.key: m};
    final newestOutgoing = items.where((m) => m.outgoing && !m.deleted).firstOrNull?.key;
    // Chat text size from Settings, on top of the phone's own text size.
    return ValueListenableBuilder<double>(
      valueListenable: context.services.chatTextScale,
      builder: (context, f, list) {
        if (f == 1) return list!;
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(mq.textScaler.scale(16) / 16 * f)),
          child: list!,
        );
      },
      child: _list(context, c, byId, newestOutgoing),
    );
  }

  Widget _list(BuildContext context, VlColors c, Map<String, BubbleData> byId, String? newestOutgoing) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (onNearTop != null && n.metrics.extentAfter < 600) onNearTop!();
        return false;
      },
      child: ListView.builder(
        controller: controller,
        reverse: true,
        padding: EdgeInsets.symmetric(horizontal: Space.gutter(context) - Space.xs, vertical: Space.m),
        itemCount: items.length + (header == null ? 0 : 1),
        itemBuilder: (context, i) {
          if (i == items.length) return header!;
          final m = items[i];
          final older = i + 1 < items.length ? items[i + 1] : null;
          final newer = i > 0 ? items[i - 1] : null;
          final day = fromSecs(m.createdAtSecs);
          final newDay = older == null || !_sameDay(fromSecs(older.createdAtSecs), day);
          final joinsOlder = !newDay && _joins(older, m);
          final joinsNewer = newer != null && _sameDay(fromSecs(newer.createdAtSecs), day) && _joins(m, newer);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (newDay) _DaySeparator(label: dayLabel(context, day)),
              if (m.key == newFrom) _NewMessages(count: newCount),
              AnimatedContainer(
                key: keyFor?.call(m.key),
                duration: Motion.nav,
                padding: EdgeInsets.only(top: joinsOlder ? 2 : Space.m),
                decoration: BoxDecoration(
                  color: c.accent.withValues(alpha: highlight == m.key ? 0.18 : 0),
                  borderRadius: BorderRadius.circular(Radii.card),
                ),
                child: Bubble(
                  data: m,
                  quoted: m.replyTo == null ? null : byId[idKey(m.replyTo!)],
                  hasQuote: m.replyTo != null,
                  tail: !joinsNewer,
                  showAuthor: !m.outgoing && m.author != null && !joinsOlder,
                  showStatus: m.key == newestOutgoing,
                  reactionSet: reactionSet,
                  onLongPress: () => onLongPress(m),
                  onReply: onReply == null || m.deleted || onTap != null ? null : () => onReply!(m),
                  onQuickReact: onQuickReact == null || m.deleted || onTap != null ? null : () => onQuickReact!(m),
                  onTap: onTap == null ? null : () => onTap!(m),
                  selected: selected.contains(m.key),
                  onQuoteTap: onJump == null || m.replyTo == null || onTap != null ? null : () => onJump!(m.replyTo!),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  static bool _joins(BubbleData older, BubbleData newer) =>
      older.outgoing == newer.outgoing &&
      older.author == newer.author &&
      (newer.createdAtSecs - older.createdAtSecs).abs() < 180;
}

class _DaySeparator extends StatelessWidget {
  const _DaySeparator({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.xl, bottom: Space.xs),
      child: Center(
        child: Semantics(
          header: true,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
            decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(Radii.chip)),
            child: Text(label, style: Theme.of(context).textTheme.labelMedium!.copyWith(color: c.text2)),
          ),
        ),
      ),
    );
  }
}

class _NewMessages extends StatelessWidget {
  const _NewMessages({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    final line = Expanded(child: Divider(color: c.accent.withValues(alpha: 0.5)));
    return Padding(
      padding: const EdgeInsets.only(top: Space.l),
      child: Semantics(
        header: true,
        child: Row(
          children: [
            line,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.m),
              child: Text(
                count == 1 ? '1 new message' : '$count new messages',
                style: Theme.of(context).textTheme.labelMedium!.copyWith(color: c.accent),
              ),
            ),
            line,
          ],
        ),
      ),
    );
  }
}

class Bubble extends StatelessWidget {
  const Bubble({
    super.key,
    required this.data,
    required this.quoted,
    required this.hasQuote,
    required this.tail,
    required this.showAuthor,
    required this.showStatus,
    required this.reactionSet,
    required this.onLongPress,
    this.onReply,
    this.onQuickReact,
    this.onTap,
    this.selected = false,
    this.onQuoteTap,
  });

  final BubbleData data;
  final BubbleData? quoted;
  final bool hasQuote, tail, showAuthor, showStatus;
  final List<String> reactionSet;
  final VoidCallback onLongPress;
  final VoidCallback? onReply, onQuickReact;

  /// Set only in selection mode.
  final VoidCallback? onTap;
  final bool selected;
  final VoidCallback? onQuoteTap;

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    final t = Theme.of(context).textTheme;
    final out = data.outgoing;
    final bg = data.deleted ? Colors.transparent : (out ? c.bubbleOut : c.bubbleIn);
    final fg = data.deleted ? c.text2 : (out ? c.onBubbleOut : c.text);
    final meta = fg.withValues(alpha: out && !data.deleted ? 0.78 : 1);
    const r = Radius.circular(Radii.bubble);
    const tailR = Radius.circular(Radii.bubbleTail);
    final radius = BorderRadiusDirectional.only(
      topStart: r,
      topEnd: r,
      bottomStart: !out && tail ? tailR : r,
      bottomEnd: out && tail ? tailR : r,
    );
    final time = timeOfDay(context, fromSecs(data.createdAtSecs));
    final info = data.state == null ? null : DeliveryInfo.of(data.state!);

    final body = data.deleted ? (out ? 'You deleted this message' : 'This message was deleted') : data.body;

    final att = data.deleted ? null : data.attachment;
    final semantics = [
      if (data.author != null && !out) data.author!,
      if (out) 'You',
      if (data.forwarded) 'Forwarded',
      if (att != null) att.kind == attachmentImage ? 'Photo' : 'File ${att.name}',
      body,
      time,
      if (data.edited) 'Edited',
      if (info != null) info.label,
      if (data.pinned) 'Pinned',
      if (data.starred) 'Starred',
      for (final r in data.reactions)
        if (r.reaction >= 1 && r.reaction <= reactionSet.length)
          '${r.fromMe ? 'You' : 'They'} reacted ${reactionSet[r.reaction - 1]}',
    ].join(', ');

    final maxWidth = MediaQuery.sizeOf(context).width * (MediaQuery.sizeOf(context).width >= 600 ? 0.6 : 0.8);

    // Cards with buttons (poll answers, Open in Maps, intro accept, attachment
    // save) must stay reachable by screen readers; plain bubbles read as one.
    final interactive =
        !data.deleted &&
        (att != null || data.location != null || data.poll != null || data.intro != null || hasLink(data.body));

    return Semantics(
      container: true,
      label: semantics,
      selected: onTap != null ? selected : null,
      onTap: onTap,
      excludeSemantics: !interactive,
      onLongPressHint: 'Message actions',
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Message actions'): onLongPress,
        const CustomSemanticsAction(label: 'Reply'): ?onReply,
      },
      child: _Selectable(
        selecting: onTap != null,
        selected: selected,
        onTap: onTap,
        child: _SwipeToReply(
          onReply: onReply,
          child: Align(
            alignment: out ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Column(
                crossAxisAlignment: out ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  if (showAuthor)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: Space.m, bottom: 2),
                      child: Text(data.author!, style: t.labelMedium!.copyWith(color: c.accent)),
                    ),
                  _HoverActions(
                    outgoing: out,
                    onActions: onLongPress,
                    child: GestureDetector(
                      // Not on cards with their own buttons: a double-tap
                      // recogniser would delay their taps.
                      onTap: onTap,
                      onDoubleTap: interactive ? null : onQuickReact,
                      onLongPress: onLongPress,
                      // Right-click with a mouse (web chat, desktop) opens the same actions.
                      onSecondaryTap: onLongPress,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 6),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: radius,
                          border: data.deleted ? Border.all(color: c.divider) : null,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (data.forwarded && !data.deleted)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.shortcut_rounded, size: 14, color: meta),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Forwarded',
                                      style: t.labelSmall!.copyWith(color: meta, fontStyle: FontStyle.italic),
                                    ),
                                  ],
                                ),
                              ),
                            if (hasQuote && !data.deleted)
                              _Quote(quoted: quoted, onBubble: out, onTap: quoted == null ? null : onQuoteTap),
                            if (att != null) AttachmentView(messageId: data.id, info: att, onBubble: out),
                            if (data.location != null && !data.deleted)
                              LocationCard(info: data.location!, onBubble: out, label: data.author ?? 'Shared location')
                            else if (data.poll != null && !data.deleted)
                              PollCard(pollId: data.id, poll: data.poll!, onBubble: out)
                            else if (data.intro != null && !data.deleted)
                              IntroCard(body: body, intro: data.intro!, onBubble: out)
                            else if (data.deleted)
                              Text(
                                body,
                                style: t.bodyLarge!.copyWith(color: fg, fontStyle: FontStyle.italic),
                              )
                            else if (body.isNotEmpty || att == null)
                              FormattedText(
                                body,
                                style: t.bodyLarge!.copyWith(color: fg),
                                // In selection mode a tap picks the message instead.
                                onLink: onTap == null ? (url) => showLinkSheet(context, url) : null,
                              ),
                            const SizedBox(height: 2),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (data.pinned) ...[
                                  Icon(Icons.push_pin_rounded, size: 12, color: meta),
                                  const SizedBox(width: 3),
                                ],
                                if (data.starred) ...[
                                  Icon(Icons.star_rounded, size: 12, color: meta),
                                  const SizedBox(width: 3),
                                ],
                                if (data.disappearsAtSecs != null) ...[
                                  Icon(Icons.timer_outlined, size: 12, color: meta),
                                  const SizedBox(width: 3),
                                ],
                                if (data.edited && !data.deleted)
                                  Text('Edited · ', style: t.bodySmall!.copyWith(color: meta, fontSize: 12)),
                                Text(time, style: t.bodySmall!.copyWith(color: meta, fontSize: 12)),
                                if (data.state != null && !data.deleted) ...[
                                  const SizedBox(width: 4),
                                  DeliveryGlyph(state: data.state!, size: 14, color: meta),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (data.reactions.isNotEmpty && !data.deleted)
                    _Reactions(reactions: data.reactions, set: reactionSet),
                  if (showStatus && out && (info != null || data.status != null))
                    Padding(
                      padding: const EdgeInsets.only(top: 4, right: 4, left: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (data.state != null) ...[
                            DeliveryGlyph(state: data.state!, size: 13),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              data.status ?? info!.label,
                              style: t.bodySmall!.copyWith(color: info?.tone(c) ?? c.text2),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Selection mode: a check circle beside each message and a tint on the
/// chosen ones; a tap anywhere on the row toggles it.
class _Selectable extends StatelessWidget {
  const _Selectable({required this.selecting, required this.selected, required this.onTap, required this.child});

  final bool selecting, selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!selecting) return child;
    final c = VlColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: selected ? c.accent.withValues(alpha: 0.12) : null,
          borderRadius: BorderRadius.circular(Radii.card),
        ),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: Space.xs, end: Space.s),
              child: Icon(
                selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: selected ? c.accent : c.text2,
              ),
            ),
            // The message itself is not tappable while selecting.
            Expanded(child: IgnorePointer(child: child)),
          ],
        ),
      ),
    );
  }
}

/// Drag a message sideways (either way) to reply: it follows the finger up
/// to [_max] and replies once pulled past [_trigger], with a light tap.
class _SwipeToReply extends StatefulWidget {
  const _SwipeToReply({required this.onReply, required this.child});

  final VoidCallback? onReply;
  final Widget child;

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  static const _max = 72.0, _trigger = 56.0;
  double _dx = 0;
  bool _armed = false;

  void _update(DragUpdateDetails d) {
    final dx = (_dx + d.delta.dx).clamp(-_max, _max);
    final armed = dx.abs() >= _trigger;
    if (armed && !_armed) HapticFeedback.selectionClick();
    setState(() {
      _dx = dx;
      _armed = armed;
    });
  }

  void _end([DragEndDetails? _]) {
    if (_armed) widget.onReply?.call();
    setState(() {
      _dx = 0;
      _armed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onReply == null) return widget.child;
    final reduced = Motion.reduced(context);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: _end,
      child: Stack(
        alignment: _dx >= 0 ? Alignment.centerLeft : Alignment.centerRight,
        children: [
          Opacity(
            opacity: (_dx.abs() / _trigger).clamp(0, 1),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.s),
              child: Icon(Icons.reply_rounded, color: VlColors.of(context).accent),
            ),
          ),
          // Springs back when let go; follows the finger while dragging.
          AnimatedContainer(
            duration: _dx == 0 && !reduced ? const Duration(milliseconds: 180) : Duration.zero,
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// With a mouse, hovering a message shows a "⋯" button beside it that opens
/// the same actions as long-press or right-click. Touch screens never show it.
class _HoverActions extends StatefulWidget {
  const _HoverActions({required this.outgoing, required this.onActions, required this.child});

  final bool outgoing;
  final VoidCallback onActions;
  final Widget child;

  @override
  State<_HoverActions> createState() => _HoverActionsState();
}

class _HoverActionsState extends State<_HoverActions> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final button = ExcludeSemantics(
      child: IconButton(
        tooltip: 'Message actions',
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        color: VlColors.of(context).text2,
        icon: const Icon(Icons.more_horiz_rounded),
        onPressed: widget.onActions,
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_hover && widget.outgoing) button,
          Flexible(child: widget.child),
          if (_hover && !widget.outgoing) button,
        ],
      ),
    );
  }
}

class _Quote extends StatelessWidget {
  const _Quote({required this.quoted, required this.onBubble, this.onTap});
  final BubbleData? quoted;
  final bool onBubble;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    final t = Theme.of(context).textTheme;
    final fg = onBubble ? c.onBubbleOut : c.text;
    final q = quoted;
    final who = q == null ? '' : (q.outgoing ? 'You' : (q.author ?? 'Them'));
    final text = q == null ? 'Original message not on this phone' : (q.deleted ? 'Deleted message' : q.body);
    final quote = Container(
      margin: const EdgeInsets.only(bottom: Space.xs, top: 2),
      padding: const EdgeInsets.fromLTRB(Space.s, Space.xs, Space.s, Space.xs),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(Radii.chip),
        border: BorderDirectional(start: BorderSide(color: fg.withValues(alpha: 0.6), width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (who.isNotEmpty) Text(who, style: t.labelMedium!.copyWith(color: fg)),
          Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.bodyMedium!.copyWith(
              color: fg.withValues(alpha: 0.85),
              fontStyle: q == null ? FontStyle.italic : null,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return quote;
    return Semantics(
      button: true,
      hint: 'Go to the original message',
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: quote),
    );
  }
}

class _Reactions extends StatelessWidget {
  const _Reactions({required this.reactions, required this.set});
  final List<Reaction> reactions;
  final List<String> set;

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    final shown = reactions.where((r) => r.reaction >= 1 && r.reaction <= set.length).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Transform.translate(
      offset: const Offset(0, -4),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: Space.s),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.divider),
        ),
        child: Text(shown.map((r) => set[r.reaction - 1]).join(' '), style: const TextStyle(fontSize: 14)),
      ),
    );
  }
}

/// A tapped link: show the full address first, since link text in a message
/// can be made to look like any site. Opens only if the person chooses to.
Future<void> showLinkSheet(BuildContext context, String url) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (sheet) {
    final t = Theme.of(sheet).textTheme;
    final c = VlColors.of(sheet);
    final host = Uri.tryParse(url)?.host ?? '';
    void done(String? note) {
      Navigator.pop(sheet);
      if (note != null) showMessage(context, note);
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Open this link?', style: t.headlineSmall),
            const SizedBox(height: Space.m),
            if (host.isNotEmpty) Text(host, style: t.titleMedium),
            SelectableText(url, style: t.bodyMedium!.copyWith(color: c.text2)),
            const SizedBox(height: Space.m),
            Text(
              'It opens in your browser, outside VYRO LINK. The website will see your internet address. '
              'Check that it is the site you expect.',
              style: t.bodySmall,
            ),
            const SizedBox(height: Space.l),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: url));
                    done('Link copied');
                  },
                  child: const Text('Copy link'),
                ),
                const SizedBox(width: Space.s),
                FilledButton(
                  onPressed: () {
                    context.services.call((api) => api.openLink(url)).ignore();
                    done(null);
                  },
                  child: const Text('Open'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  },
);
