use majlis_engine::{Game::*, GameEngine, Level, Table};
#[test]
fn hard_solo_finishes() {
    for game in [Baloot, Tarneeb, Jackaroo, Ludo] {
        for seed in 0..20 {
            let mut t = Table::new(game, 4, seed).unwrap();
            while t.s.winner.is_none() {
                assert!(t.s.moves < 5000, "{game:?} {seed}");
                let a = t.solo_bot(Level::Hard).unwrap();
                t = t.apply_action(t.s.turn, a).unwrap();
            }
        }
    }
}
#[test]
fn baloot_secures_a_ten_with_the_ace() {
    use majlis_engine::Action::Play;
    let mut t = Table::new(Baloot, 4, 17).unwrap();
    t.s.phase = 2;
    t.s.color = 4;
    t.s.stock.clear();
    t.s.turn = 1;
    t.s.pile = vec![8];
    t.s.hands[1] = vec![12, 11, 6];
    assert_eq!(t.solo_bot(Level::Hard), Some(Play(12)));
    t.s.pile = vec![5];
    assert_eq!(t.solo_bot(Level::Hard), Some(Play(6)));
}
