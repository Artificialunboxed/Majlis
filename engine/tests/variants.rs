use majlis_engine::{Game::*, GameEngine, Level, Table};
#[test]
fn player_count_variants() {
    for (game, range) in [
        (Uno, 2..=8),
        (Bluff, 3..=8),
        (Rummy, 2..=4),
        (Donkey, 3..=8),
        (Ludo, 2..=4),
        (SnakesLadders, 2..=6),
        (Sequence, 2..=4),
        (TriviaG5, 1..=8),
    ] {
        assert!(Table::new(game, *range.start() - 1, 1).is_err());
        assert!(Table::new(game, *range.end() + 1, 1).is_err());
        for players in range {
            for seed in 50..55 {
                let mut t = Table::new(game, players, seed).unwrap();
                while t.s.winner.is_none() {
                    let actor = t.s.turn;
                    let level =
                        [Level::Easy, Level::Medium, Level::Hard][(t.s.moves + players) % 3];
                    let a = t
                        .compute_bot_action(level)
                        .unwrap_or_else(|| panic!("stuck {game:?} {players} {seed}"));
                    t = t.apply_action(actor, a).unwrap();
                    assert!(t.s.moves < 5000, "{game:?} {players} {seed}");
                }
                assert!(t.s.winner.unwrap() < players);
                assert!(t.compute_bot_action(Level::Hard).is_none());
            }
        }
    }
}
