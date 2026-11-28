import '../features/chats/chats_screen.dart';
import '../features/conversation/attachment_view.dart' show attachmentImage;
import 'services.dart';

/// A message that just arrived in one chat.
class Arrival {
  const Arrival({required this.chatKey, required this.name, required this.preview, required this.entry});

  /// [idKey] of the contact or group.
  final String chatKey;
  final String name;

  /// What a notification may show when previews are on: the text, or what
  /// was sent ("Photo"). Never a location.
  final String preview;
  final ChatEntry entry;
}

/// Spots new incoming messages by comparing each chat's newest message with
/// the one seen last time. The first look only records what is there, so
/// opening the app never announces old messages.
class NewMessageWatch {
  Map<String, String>? _seen;

  List<Arrival> diff(List<ChatEntry> entries) {
    final seen = <String, String>{};
    final out = <Arrival>[];
    for (final e in entries) {
      final key = idKey(e.direct?.contact.contactId ?? e.group!.groupId);
      final d = e.direct?.last;
      final g = e.groupLast;
      final id = d?.messageId ?? g?.groupMsgId;
      if (id == null) continue;
      seen[key] = idKey(id);
      final incoming = d != null ? !d.outgoing && !d.deleted : !g!.outgoing;
      final before = _seen;
      if (before == null || !incoming || before[key] == seen[key]) continue;
      out.add(
        Arrival(
          chatKey: key,
          entry: e,
          name: e.direct?.contact.displayName ?? e.group!.name,
          preview: d != null ? _describe(d.body, d.attachment?.kind, d.location != null, d.poll?.question) : _group(e),
        ),
      );
    }
    _seen = seen;
    return out;
  }

  static String _group(ChatEntry e) {
    final m = e.groupLast!;
    final who = e.group!.members.where((x) => idKey(x.fingerprint) == idKey(m.authorFingerprint)).firstOrNull?.name;
    return '${who ?? 'Someone'}: ${_describe(m.body, null, false, m.poll?.question)}';
  }

  static String _describe(String body, int? attachmentKind, bool location, String? poll) {
    if (location) return 'Shared a location';
    if (poll != null) return 'Poll: $poll';
    if (attachmentKind != null && body.isEmpty) return attachmentKind == attachmentImage ? 'Photo' : 'File';
    return body;
  }
}
