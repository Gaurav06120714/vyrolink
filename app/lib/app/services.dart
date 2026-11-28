import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:vl_host/vl_host.dart';

import 'failure.dart';
import 'google_account.dart';
import 'internet.dart';

/// Everything screens need: the typed native host, change notifications and
/// the network status stream. One instance per app; tests pass a fake host.
class AppServices implements VlEventsApi {
  AppServices(this.api);

  final VlHostApi api;

  /// Optional internet mailbox (ADR-039); started by the root gate when on.
  late final internet = InternetSync(api, onNewMail: bump);

  /// Bumped whenever stored data may have changed (local edits or a Bluetooth
  /// exchange). Live views reload when it changes.
  final changes = ValueNotifier<int>(0);
  final network = ValueNotifier<NetworkStatus?>(null);
  final appLock = ValueNotifier<bool>(false);

  /// Appearance chosen in Settings (follows the phone unless changed).
  final themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);

  /// Chats pinned to the top of the list, by [idKey] of the contact or group.
  final pinnedChats = ValueNotifier<Set<String>>(const {});

  /// Chats moved out of the main list (still receive messages).
  final archivedChats = ValueNotifier<Set<String>>(const {});

  /// Size of message text in chats, on top of the phone's own text size.
  final chatTextScale = ValueNotifier<double>(1);

  /// Saved phrases offered when a message starts with "/".
  final quickReplies = ValueNotifier<List<String>>(const []);

  /// Chats that never alert: no pop-up in the app and no notification.
  /// The phone hosts read the same setting ([mutedChatsKey]).
  final mutedChats = ValueNotifier<Set<String>>(const {});

  /// Off by default: notifications say only "You have a new message".
  /// On: they show who wrote and what (the hosts read [notifyPreviewKey]).
  final notifyPreview = ValueNotifier<bool>(false);

  /// [idKey] of the chat on screen, so its own messages do not pop up.
  final openChat = ValueNotifier<String?>(null);

  /// Contact [idKey] → unix seconds last seen in Bluetooth range (ADR-029).
  /// Refreshed with the network status; the hosts keep it in memory only.
  final nearby = ValueNotifier<Map<String, int>>(const {});
  final _scans = StreamController<String>.broadcast();

  StartupInfo startup = StartupInfo(hasIdentity: false, maxTextBytes: 1700, reactions: const []);
  String profileName = '';

  /// Re-runs startup (after panic wipe or reset). Set by the root gate.
  VoidCallback restartApp = () {};

  Stream<String> get qrScans => _scans.stream;

  void attach() => VlEventsApi.setUp(this);

  void bump() => changes.value++;

  @override
  void dataChanged() => bump();

  @override
  void networkChanged(NetworkStatus status) {
    network.value = status;
    // The relay sends this when links open or close, which is when nearby changes.
    unawaited(_refreshNearby());
  }

  @override
  void qrScanned(String text) => _scans.add(text);

  /// Calls the host and turns platform errors into [VlFailure].
  Future<T> call<T>(Future<T> Function(VlHostApi api) op) async {
    try {
      return await op(api);
    } on PlatformException catch (e) {
      throw VlFailure.fromPlatform(e);
    }
  }

  /// A call that changes stored data; live views refresh afterwards.
  Future<T> mutate<T>(Future<T> Function(VlHostApi api) op) async {
    try {
      return await call(op);
    } finally {
      bump();
    }
  }

  /// Erases everything. Google's SDK keeps its own session outside our
  /// databases, so sign out of it first (ADR-030).
  Future<void> panicWipe() async {
    internet.stop();
    await GoogleAccount.signOut();
    await call((api) => api.panicWipe());
  }

  Future<void> refreshNetwork() async {
    try {
      network.value = await api.networkStatus();
    } on PlatformException {
      // The relay is not set up yet; the network screen shows "unknown".
    }
    await _refreshNearby();
  }

  Future<void> _refreshNearby() async {
    try {
      final seen = await api.nearbyContacts(nearbyWindowSecs);
      final next = {for (final n in seen) idKey(n.contactId): n.seenSecs};
      if (!mapEquals(next, nearby.value)) nearby.value = next;
    } on PlatformException {
      // Not set up yet.
    }
  }

  /// Starts or stops the internet mailbox from the saved setting.
  Future<void> applyInternet() async {
    // The web chat has no Bluetooth, so there the mailbox is always on.
    final on = startup.hasIdentity && (kIsWeb || await call((api) => api.setting(InternetSync.enabledKey)) == '1');
    // The Android background job (InternetSync.kt) reads the mailbox from here.
    if (on && !kIsWeb) await call((api) => api.setSetting(InternetSync.urlKey, InternetSync.mailbox));
    on ? internet.start() : internet.stop();
  }

  /// Reads the stored appearance and pinned chats (after an identity exists).
  Future<void> loadPreferences() async {
    final theme = await call((api) => api.setting(themeKey));
    themeMode.value = ThemeMode.values.where((m) => m.name == theme).firstOrNull ?? ThemeMode.system;
    pinnedChats.value = await _keys(pinnedChatsKey);
    archivedChats.value = await _keys(archivedChatsKey);
    mutedChats.value = await _keys(mutedChatsKey);
    notifyPreview.value = await call((api) => api.setting(notifyPreviewKey)) == '1';
    chatTextScale.value = double.tryParse(await call((api) => api.setting(chatTextKey)) ?? '') ?? 1;
    final replies = await call((api) => api.setting(quickRepliesKey));
    try {
      quickReplies.value = replies == null ? const [] : List<String>.from(jsonDecode(replies) as List);
    } on Object {
      quickReplies.value = const []; // Unreadable: start again rather than fail startup.
    }
  }

  Future<void> setChatTextScale(double scale) async {
    chatTextScale.value = scale;
    await call((api) => api.setSetting(chatTextKey, scale == 1 ? null : '$scale'));
  }

  Future<void> setQuickReplies(List<String> replies) async {
    quickReplies.value = List.unmodifiable(replies);
    await call((api) => api.setSetting(quickRepliesKey, replies.isEmpty ? null : jsonEncode(replies)));
  }

  Future<Set<String>> _keys(String setting) async => {
    ...(await call((api) => api.setting(setting)) ?? '').split(',').where((k) => k.isNotEmpty),
  };

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode.value = m;
    await call((api) => api.setSetting(themeKey, m == ThemeMode.system ? null : m.name));
  }

  Future<void> togglePinned(String key) => _toggle(pinnedChats, pinnedChatsKey, key);

  Future<void> toggleMuted(String key) => _toggle(mutedChats, mutedChatsKey, key);

  Future<void> setNotifyPreview(bool on) async {
    notifyPreview.value = on;
    await call((api) => api.setSetting(notifyPreviewKey, on ? '1' : null));
  }

  /// Archiving a chat also unpins it.
  Future<void> toggleArchived(String key) async {
    if (pinnedChats.value.contains(key)) await togglePinned(key);
    await _toggle(archivedChats, archivedChatsKey, key);
  }

  Future<void> _toggle(ValueNotifier<Set<String>> set, String setting, String key) async {
    final next = {...set.value};
    if (!next.remove(key)) next.add(key);
    set.value = next;
    await call((api) => api.setSetting(setting, next.isEmpty ? null : next.join(',')));
  }

  /// A contact counts as nearby for this long after the last link that showed them.
  static const nearbyWindowSecs = 10 * 60;

  static const profileNameKey = 'profile.name';
  static const appLockKey = 'privacy.app_lock';
  static const screenCaptureKey = 'privacy.block_screenshots';
  static const themeKey = 'ui.theme';
  static const pinnedChatsKey = 'chats.pinned';
  static const archivedChatsKey = 'chats.archived';
  static const chatTextKey = 'ui.chat_text';
  static const quickRepliesKey = 'chat.quick_replies';

  /// Read by NodeHost.kt / NodeHost.swift too: keep the names in step.
  static const mutedChatsKey = 'chats.muted';
  static const notifyPreviewKey = 'notify.preview';
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.services;

  @override
  bool updateShouldNotify(AppScope oldWidget) => services != oldWidget.services;
}

extension AppContext on BuildContext {
  AppServices get services => AppScope.of(this);
}

/// Stable map key for an id.
String idKey(Uint8List id) => id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
