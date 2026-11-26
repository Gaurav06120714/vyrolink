import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyro_link/app/version.dart';

void main() {
  test('the version shown in the app matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final declared = RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(appVersion, declared);
  });
}
