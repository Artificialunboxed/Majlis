use majlis_engine::{Action::*, Game::*, GameEngine, Level, Table};

#[test]
fn baloot_upcard_and_ashkal_transfer() {
    let mut t = Table::new(Baloot, 4, 71).unwrap();
    assert!(t.s.hands.iter().all(|h| h.len() == 5));
    let up = t.s.pile[0];
    assert!(t.legal_actions(0).contains(&Bid(2, up / 13)));
    assert!(!t.legal_actions(0).contains(&Bid(3, 4)));
    for player in 0..2 {
        t = t.apply_action(player, Pass).unwrap();
    }
    t = t.apply_action(2, Bid(3, 4)).unwrap();
    assert!(t.s.hands[0].contains(&up));
    assert_eq!(t.s.bidder, 0);
    let mut deck = t.s.hands.concat();
    deck.sort();
    deck.dedup();
    assert_eq!(deck.len(), 32);
    assert!(t.s.hands.iter().all(|h| h.len() == 8));
    assert_eq!(t.apply_action(3, Pass).unwrap().s.turn, 0);
}
#[test]
fn two_pass_rounds_rotate_and_redeal() {
    let mut t = Table::new(Baloot, 4, 89).unwrap();
    let up = t.s.pile[0];
    for i in 0..8 {
        if i == 4 {
            assert!(!t.legal_actions(0).contains(&Bid(2, up / 13)));
        }
        t = t.apply_action(i % 4, Pass).unwrap();
    }
    assert_eq!(t.s.round, 1);
    assert_eq!(t.s.turn, 1);
    assert_eq!(t.s.hands.concat().len(), 20);
}
#[test]
fn jackaroo_protected_start_and_partner_finish() {
    let mut t = Table::new(Jackaroo, 4, 6).unwrap();
    t.s.board[0] = 16;
    t.s.board[4] = 1;
    t.s.hands[0] = vec![0];
    assert_eq!(t.legal_actions(0), vec![Burn(0)]);
    t.s.board[..4].copy_from_slice(&[65, 66, 67, 68]);
    t.s.board[8..12].copy_from_slice(&[64, 66, 67, 68]);
    t.s.hands[0] = vec![12, 3];
    let a = t.compute_bot_action(Level::Hard).unwrap();
    let out = t.apply_action(0, a).unwrap();
    assert_eq!(out.s.winner, Some(0));
}
#[test]
fn hard_bot_prefers_a_winning_split() {
    let mut t = Table::new(Jackaroo, 4, 6).unwrap();
    t.s.board[8..12].copy_from_slice(&[65, 66, 67, 68]);
    t.s.board[..4].copy_from_slice(&[60, 64, 67, 68]);
    t.s.hands[0] = vec![5, 0];
    let a = t.compute_bot_action(Level::Hard).unwrap();
    assert!(matches!(a, Split(..)));
    assert_eq!(t.apply_action(0, a).unwrap().s.winner, Some(0));
}
