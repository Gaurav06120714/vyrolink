import 'package:vl_host/vl_host.dart';

/// iPhone and Android: the native plugin.
VlHostApi createHost() => VlHostApi();

void attachHostEvents(VlHostApi host, VlEventsApi events) {}

/// The phone hosts post their own notifications while the app is in the
/// background, so these are only for the web chat.
bool pageHidden() => false;

void systemNotify(String title, String body, {void Function()? onClick}) {}
