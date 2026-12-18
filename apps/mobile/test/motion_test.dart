import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/main.dart';

void main() {
  for (final game in ['ludo', 'jackaroo']) {
    test('$game uses track positions and keeps other pieces still', () {
      final old = {
        'game': game,
        'board': [1, 3]
      };
      final next = {
        'game': game,
        'board': [7, 3]
      };
      final mid = Board(next, old, {}, .5, null);
      expect(mid.animated(350, 0), Board.at(next, 350, 0, 4));
      expect(mid.animated(350, 1), Board.token(next, 350, 1));
    });
  }
}
