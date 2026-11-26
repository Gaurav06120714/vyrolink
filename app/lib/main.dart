import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/app.dart';
import 'app/services.dart';
import 'web/host.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Dart packages register their own licences; these are the Rust crates in
  // the encryption core and the web chat's QR decoder.
  LicenseRegistry.addLicense(() async* {
    final json = jsonDecode(await rootBundle.loadString('assets/licenses/third_party.json')) as Map<String, dynamic>;
    for (final e in (json['entries'] as List).cast<Map<String, dynamic>>()) {
      yield LicenseEntryWithLineBreaks((e['packages'] as List).cast<String>(), e['text'] as String);
    }
  });
  final host = createHost();
  final services = AppServices(host)..attach();
  attachHostEvents(host, services);
  runApp(VyroApp(services: services));
}
