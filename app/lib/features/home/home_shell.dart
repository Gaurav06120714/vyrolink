import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vl_host/vl_host.dart';

import '../../app/failure.dart';
import '../../app/live.dart';
import '../../app/new_messages.dart';
import '../../app/services.dart';
import '../../web/host.dart';
import '../../design/tokens.dart';
import '../chats/chats_screen.dart';
import '../contacts/contacts_screen.dart';
import '../../app/routes.dart';
import '../settings/settings_screen.dart';

/// Three top-level destinations: bottom bar on phones, rail from 840 dp. The
/// network screen opens from the Chats header chip and from Settings.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  static void showTab(BuildContext context, int index) =>
      context.findAncestorStateOfType<_HomeShellState>()?._select(index);

  static void showShortcuts(BuildContext context) =>
      context.findAncestorStateOfType<_HomeShellState>()?._showShortcuts();

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  Timer? _poll;
  final _watch = NewMessageWatch();
  late final _check = Serial(_checkArrivals).run;
  late final AppServices _s = context.services;

  static const _destinations = [
    (Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, 'Chats'),
    (Icons.people_outline_rounded, Icons.people_rounded, 'Contacts'),
    (Icons.settings_outlined, Icons.settings_rounded, 'Settings'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startPolling();
    _s.changes.addListener(_check);
    _check(); // Records what is already there; nothing pops up for it.
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _s.changes.removeListener(_check);
    _poll?.cancel();
    super.dispose();
  }

  /// After each data change: announce messages that just arrived, except in
  /// the chat on screen and in muted chats.
  Future<void> _checkArrivals() async {
    final List<Arrival> arrivals;
    try {
      arrivals = _watch.diff(await _s.call(loadChats));
    } on VlFailure {
      return;
    }
    final shown = [
      for (final a in arrivals)
        if (a.chatKey != _s.openChat.value && !_s.mutedChats.value.contains(a.chatKey)) a,
    ];
    if (shown.isEmpty || !mounted) return;
    final one = shown.length == 1 ? shown.first : null;
    if (pageHidden()) {
      // Web chat in a background tab: a browser notification, private by default.
      final preview = one != null && _s.notifyPreview.value;
      systemNotify(
        preview ? one.name : 'VYRO LINK',
        preview ? one.preview : (one != null ? 'You have a new message.' : 'You have new messages.'),
        onClick: () => _openArrival(one),
      );
      return;
    }
    // In the background the phone hosts post the notification instead.
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            one == null ? '${shown.length} new messages' : '${one.name}: ${one.preview}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          action: SnackBarAction(label: 'Open', onPressed: () => _openArrival(one)),
        ),
      );
  }

  /// One new message: open its chat. Several: show the chat list.
  void _openArrival(Arrival? one) {
    if (!mounted) return;
    if (one == null) return _select(0);
    final e = one.entry;
    e.direct != null ? Routes.conversation(context, e.direct!.contact) : Routes.group(context, e.group!);
  }

  /// The relay pushes status on every link and radio change (networkChanged);
  /// this slow refresh only catches quiet counters such as charging.
  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => context.services.refreshNetwork());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      context.services
        ..refreshNetwork()
        ..bump();
      _startPolling();
    } else if (state == AppLifecycleState.paused) {
      _poll?.cancel();
    }
  }

  void _select(int i) => setState(() => _index = i);

  /// Keyboard shortcuts for the web chat and desktop, as (keys, label, action).
  /// Ctrl on Windows and Linux, ⌘ on a Mac; both work everywhere. These keys
  /// are ones browsers let a page use (unlike ⌘N or ⌘T).
  List<(LogicalKeyboardKey, String, VoidCallback)> get _shortcuts => [
    (LogicalKeyboardKey.keyK, 'Search messages', () => Routes.search(context)),
    (LogicalKeyboardKey.keyJ, 'New message', () => showNewChatSheet(context)),
    (LogicalKeyboardKey.period, 'Settings', () => _select(2)),
    (LogicalKeyboardKey.slash, 'Show keyboard shortcuts', _showShortcuts),
  ];

  void _showShortcuts() {
    final mac = defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.iOS;
    showAdaptiveDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Keyboard shortcuts'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (key, label, _) in _shortcuts)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(label),
                trailing: Text('${mac ? '⌘' : 'Ctrl'} ${key.keyLabel}'),
              ),
            const ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('Send · new line'),
              trailing: Text('Enter · Shift Enter'),
            ),
            const ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('Cancel a reply or edit'),
              trailing: Text('Esc'),
            ),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final (key, _, action) in _shortcuts) ...{
        SingleActivator(key, control: true): action,
        SingleActivator(key, meta: true): action,
      },
    },
    // Lets the shortcuts work before anything has been clicked.
    child: Focus(autofocus: true, child: _layout(context)),
  );

  Widget _layout(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final body = IndexedStack(index: _index, children: const [ChatsScreen(), ContactsScreen(), SettingsScreen()]);
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: _select,
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final (icon, selected, label) in _destinations)
                  NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: VlColors.of(context).divider)),
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _select,
          destinations: [
            for (final (icon, selected, label) in _destinations)
              NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
          ],
        ),
      ),
    );
  }
}

/// Relay state in the Chats header (Doc 16 §6). Tapping opens Network.
class NetworkChip extends StatelessWidget {
  const NetworkChip({super.key});

  @override
  Widget build(BuildContext context) {
    final c = VlColors.of(context);
    return ValueListenableBuilder<NetworkStatus?>(
      valueListenable: context.services.network,
      builder: (context, n, _) {
        final (label, tone, live) = describeRelay(n, c);
        return Semantics(
          button: true,
          label: 'Network: $label',
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.chip),
            onTap: () => Routes.network(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.s),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _Pulse(color: tone, live: live),
                    const SizedBox(width: Space.s),
                    ExcludeSemantics(
                      child: Text(label, style: Theme.of(context).textTheme.labelMedium!.copyWith(color: tone)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// (label, colour, animate?) for the current relay state.
(String, Color, bool) describeRelay(NetworkStatus? n, VlColors c) {
  if (kIsWeb) return ('Web chat', c.accent, false);
  if (n == null) return ('Starting', c.text2, false);
  if (!n.relayEnabled) return ('Relay off', c.text2, false);
  return switch (n.radio) {
    RadioState.poweredOff => ('Bluetooth off', c.err, false),
    RadioState.unauthorized => ('Permission needed', c.err, false),
    RadioState.unsupported => ('No Bluetooth', c.err, false),
    RadioState.unknown => ('Starting', c.text2, false),
    RadioState.poweredOn => (n.openLinks > 0 ? 'Exchanging' : 'Relaying', c.ok, true),
  };
}

class _Pulse extends StatefulWidget {
  const _Pulse({required this.color, required this.live});
  final Color color;
  final bool live;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.pulse);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Pulse old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.live && !Motion.reduced(context)) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c
        ..stop()
        ..value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.35, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
    child: Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    ),
  );
}
