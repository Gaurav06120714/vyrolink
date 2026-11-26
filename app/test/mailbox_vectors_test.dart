import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyro_link/app/internet.dart';

/// Issue #22: the mailbox wire format is written in Dart and in Kotlin
/// (InternetSync.kt); both check the same vectors.
void main() {
  final v = jsonDecode(File('test/vectors/mailbox_v1.json').readAsStringSync()) as Map<String, dynamic>;
  List<Uint8List> hex(String key) => [
    for (final h in (v[key] as List).cast<String>())
      Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]),
  ];

  test('put and get bodies match the vectors', () {
    expect(jsonDecode(jsonEncode(InternetSync.putBody(hex('envelopes_hex')))), v['put_body']);
    expect(jsonDecode(jsonEncode(InternetSync.getBody(hex('tags_hex')))), v['get_body']);
  });

  test('a get reply decodes to the vector envelopes', () {
    expect(InternetSync.envelopesIn(v['get_response'] as Map<String, dynamic>), hex('received_hex'));
  });
}
