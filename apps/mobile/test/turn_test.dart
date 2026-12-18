import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/core/turn.dart';

void main() {
  test('one submission per turn, stale snapshots cannot unlock actions', () {
    final g = TurnGuard();
    expect(g.accept(5), true);
    expect(g.begin(5), true);
    expect(g.begin(5), false);
    expect(g.accept(4), false);
    expect(g.accept(5), false);
    expect(g.pending, 5);
    expect(g.accept(6), true);
    expect(g.begin(5), false);
    expect(g.begin(6), true);
    expect(g.accept(6, reconnect: true), true);
    expect(g.pending, isNull);
    expect(g.begin(6), true);
    g.reject();
    expect(g.begin(6), true);
  });
}
