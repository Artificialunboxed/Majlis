import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'engine.dart';

// Keep private server state out of local saves. Version the deterministic move
// log whenever engine rules or seeded bot choices change.
String saveKey(String game) => 'solo.v1.$game';

class SoloSession {
  SoloSession(this.game, this.store);
  final String game;
  final SharedPreferences store;
  final List<MapJson> moves = [];
  String get key => saveKey(game);

  MapJson step(MapJson request) {
    final view = engine({...request, 'player': 0});
    if (view['error'] == null) {
      moves.add(request);
      if (view['winner'] != null) {
        store.remove(key);
        SoloRecord(store).finish(game, view["winner"] == 0);
      } else {
        store.setString(key, jsonEncode(moves));
      }
    }
    return view;
  }

  Future<MapJson> restore(bool Function() active) async {
    final log = (jsonDecode(store.getString(key)!) as List).cast<MapJson>();
    if (log.first['game'] != game) throw const FormatException();
    late MapJson view;
    for (final move in log) {
      if (!active()) throw StateError('Closed');
      view = engine({...move, 'player': 0});
      if (view['error'] != null) throw const FormatException();
      moves.add(move);
      if (moves.length % 24 == 0) await Future<void>.delayed(Duration.zero);
    }
    return view;
  }
}

// Only local, completed solo matches count. The player always occupies seat zero.
class SoloRecord {
  SoloRecord(this.store);
  final SharedPreferences store;
  int get played => store.getInt('played') ?? 0;
  int get wins => store.getInt('wins') ?? 0;
  int get xp => played * 10 + wins * 15;
  int get trophies => store.getInt('cups') ?? 0;
  int get streak => store.getInt('streak') ?? 0;
  static const rounds = ['baloot', 'jackaroo', 'ludo'];
  int get stage => store.getInt('stage') ?? -1;
  int get cupWins => store.getInt('cupWins') ?? 0;
  String? get next =>
      stage >= 0 && stage < rounds.length ? rounds[stage] : null;
  void start() {
    if (next != null) return;
    store.setInt('stage', 0);
    store.setInt('cupWins', 0);
  }

  void finish(String game, bool won) {
    store.setInt('played', played + 1);
    store.setInt('streak', won ? streak + 1 : 0);
    store.setInt('played.$game', (store.getInt('played.$game') ?? 0) + 1);
    if (won) {
      store.setInt('wins', wins + 1);
      store.setInt('wins.$game', (store.getInt('wins.$game') ?? 0) + 1);
    }
    if (game == next) {
      if (won) store.setInt('cupWins', cupWins + 1);
      store.setInt('stage', stage + 1);
      if (stage == rounds.length && cupWins >= 2) {
        store.setInt('cups', trophies + 1);
      }
    }
  }
}
