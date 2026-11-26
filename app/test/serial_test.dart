import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyro_link/app/live.dart';

void main() {
  test('calls during a run collapse into one rerun', () async {
    var runs = 0;
    final gate = Completer<void>();
    final s = Serial(() async {
      runs++;
      if (runs == 1) await gate.future;
    });
    final first = s.run();
    for (var i = 0; i < 10; i++) {
      s.run();
    }
    gate.complete();
    await first;
    expect(runs, 2);
    await s.run();
    expect(runs, 3);
  });
}
