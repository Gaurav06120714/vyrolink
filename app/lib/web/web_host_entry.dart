import 'dart:js_interop';

import 'package:vl_host/vl_host.dart';
import 'package:web/web.dart' as web;

import 'web_host.dart';

/// The web chat: the Rust core in WebAssembly (ADR-040).
VlHostApi createHost() => WebHost();

void attachHostEvents(VlHostApi host, VlEventsApi events) {
  if (host is WebHost) host.events = events;
}

/// The tab is in the background or the window is minimised.
bool pageHidden() => web.document.hidden;

/// A browser notification, if the person allowed them. A newer one replaces
/// the last. Clicking it brings the tab forward and runs [onClick].
void systemNotify(String title, String body, {void Function()? onClick}) {
  if (web.Notification.permission != 'granted') return;
  final n = web.Notification(title, web.NotificationOptions(body: body, tag: 'vyrolink-message'));
  n.onclick = (web.Event _) {
    web.window.focus();
    n.close();
    onClick?.call();
  }.toJS;
}
