use serde::{Deserialize, Serialize};
mod boards;
mod bridge;
mod cards;
mod quiz;
#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Game {
    Uno,
    Bluff,
    Baloot,
    Tarneeb,
    Rummy,
    Donkey,
    Jackaroo,
    Ludo,
    SnakesLadders,
    Sequence,
    TriviaG5,
}
use Game::*;
#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Level {
    Easy,
    Medium,
    Hard,
}
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
pub enum Action {
    Play(usize),
    Draw,
    Take,
    Pass,
    Call,
    Challenge,
    Wild(usize, usize),
    Claim(Vec<usize>, usize),
    Meld(Vec<usize>),
    Lay(usize, usize),
    Bid(usize, usize),
    Raise(usize),
    Roll,
    Move(usize, usize, usize),
    Split(usize, usize, usize, usize),
    Swap(usize, usize, usize),
    Burn(usize),
    Answer(usize),
}
use Action::*;
#[derive(Serialize, Deserialize, Clone, Debug, Default)]
pub struct State {
    pub turn: usize,
    pub hands: Vec<Vec<usize>>,
    pub stock: Vec<usize>,
    pub pile: Vec<usize>,
    pub board: Vec<usize>,
    pub scores: Vec<i32>,
    pub winner: Option<usize>,
    pub phase: usize,
    pub last: usize,
    pub pending: usize,
    pub color: usize,
    pub lead: usize,
    pub count: usize,
    pub streak: usize,
    pub bid: usize,
    pub bidder: usize,
    pub multiplier: usize,
    pub tricks: [i32; 2],
    pub melds: Vec<Vec<usize>>,
    pub reverse: bool,
    pub stacking: bool,
    pub bounce: bool,
    pub target: i32,
    pub seed: u64,
    pub round: usize,
    pub moves: usize,
    pub flags: Vec<bool>,
    pub projects: [i32; 2],
    pub elapsed_ms: u32,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Table {
    pub game: Game,
    pub s: State,
}
impl State {
    fn random(&mut self, n: usize) -> usize {
        self.seed = self
            .seed
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        (self.seed >> 32) as usize % n
    }
    fn shuffle(&mut self) {
        for i in (1..self.stock.len()).rev() {
            let j = self.random(i + 1);
            self.stock.swap(i, j)
        }
    }
    fn n(&self) -> usize {
        self.hands.len()
    }
    fn next(&mut self) {
        self.turn = (self.turn + if self.reverse { self.n() - 1 } else { 1 }) % self.n()
    }
    fn deal(&mut self, n: usize) {
        self.shuffle();
        for _ in 0..n {
            for hand in &mut self.hands {
                if let Some(c) = self.stock.pop() {
                    hand.push(c)
                }
            }
        }
    }
    fn remove(&mut self, c: usize) {
        let h = &mut self.hands[self.turn];
        let i = h.iter().position(|x| *x == c).unwrap();
        h.remove(i);
    }
}
pub trait GameEngine: Sized {
    fn legal_actions(&self, player: usize) -> Vec<Action>;
    fn apply_action(&self, player: usize, action: Action) -> Result<Self, &'static str>;
    fn compute_bot_action(&self, level: Level) -> Option<Action>;
}
impl Table {
    pub fn new(game: Game, n: usize, seed: u64) -> Result<Self, &'static str> {
        let range = match game {
            Uno => 2..=8,
            Bluff | Donkey => 3..=8,
            Baloot | Tarneeb | Jackaroo => 4..=4,
            SnakesLadders => 2..=6,
            TriviaG5 => 1..=8,
            _ => 2..=4,
        };
        if !range.contains(&n) {
            return Err("PLAYERS");
        }
        let mut s = State {
            seed,
            hands: vec![vec![]; n],
            scores: vec![0; n],
            flags: vec![false; n],
            bounce: true,
            multiplier: 1,
            ..Default::default()
        };
        s.stock = (0..52).collect();
        match game {
            Uno => {
                s.stock = (0..108).collect();
                s.deal(7);
                let i = s
                    .stock
                    .iter()
                    .position(|c| *c < 100 && uno_rank(*c) < 10)
                    .unwrap();
                let c = s.stock.remove(i);
                s.color = c / 25;
                s.pile.push(c)
            }
            Bluff | Donkey => {
                s.deal(52usize.div_ceil(n));
                s.turn = s.hands.iter().position(|h| h.contains(&51)).unwrap()
            }
            Rummy => {
                s.deal(if n == 2 { 10 } else { 7 });
                s.pile.push(s.stock.pop().unwrap())
            }
            Baloot | Tarneeb => {
                s.target = if game == Baloot { 152 } else { 31 };
                s.start_bid(game)
            }
            Ludo | Jackaroo => {
                s.board = vec![0; 4 * n];
                if game == Jackaroo {
                    s.deal(4)
                }
            }
            SnakesLadders => s.board = vec![1; n],
            Sequence => {
                s.stock = (0..104).map(|i| i % 52).collect();
                s.board = vec![0; 100];
                s.flags = vec![false; 100];
                s.deal([0, 0, 7, 6, 6][n])
            }
            TriviaG5 => {
                s.stock = (0..300).collect();
                s.shuffle();
                s.stock.truncate(10)
            }
        }
        Ok(Self { game, s })
    }
    pub fn delay_ms(&self, level: Level) -> usize {
        let j = (self.s.seed % 601) as usize;
        match level {
            Level::Easy => 1200 + j,
            Level::Medium => 900 + j,
            Level::Hard => 600 + j,
        }
    }
}
impl GameEngine for Table {
    fn legal_actions(&self, p: usize) -> Vec<Action> {
        let s = &self.s;
        if s.winner.is_some() || p >= s.n() {
            return vec![];
        }
        if p != s.turn {
            return if self.game == Bluff && s.count > 0 && p != s.last {
                vec![Challenge]
            } else {
                vec![]
            };
        }
        match self.game {
            TriviaG5 => (0..4).map(Answer).collect(),
            Sequence | Jackaroo | Ludo | SnakesLadders => s.board_actions(self.game),
            _ => s.card_actions(self.game),
        }
    }
    fn apply_action(&self, p: usize, a: Action) -> Result<Self, &'static str> {
        if self.game == Bluff {
            let s = &self.s;
            let valid = s.winner.is_none()
                && p < s.n()
                && match &a {
                    Challenge => s.count > 0 && p != s.last,
                    Pass => p == s.turn && s.hands[s.last].is_empty(),
                    Claim(v, r) => {
                        p == s.turn
                            && !s.hands[s.last].is_empty()
                            && *r < 13
                            && (1..=4).contains(&v.len())
                            && v.iter()
                                .enumerate()
                                .all(|(i, c)| s.hands[p].contains(c) && !v[..i].contains(c))
                    }
                    _ => false,
                };
            if !valid {
                return Err("ILLEGAL_ACTION");
            }
        } else if !self.legal_actions(p).contains(&a) {
            return Err("ILLEGAL_ACTION");
        }
        let mut out = self.clone();
        let s = &mut out.s;
        s.moves += 1;
        s.random(2);
        match self.game {
            TriviaG5 => s.answer(a),
            Sequence | Jackaroo | Ludo | SnakesLadders => s.board_play(self.game, a),
            _ => s.card_play(self.game, p, a),
        }
        Ok(out)
    }
    fn compute_bot_action(&self, level: Level) -> Option<Action> {
        let s = &self.s;
        if self.game == Bluff && s.winner.is_none() {
            let h = &s.hands[s.turn];
            let mut rng = s.clone();
            if s.count > 0 {
                let impossible = h.iter().filter(|c| *c % 13 == s.color).count() + s.count > 4;
                if impossible
                    || rng.random(10)
                        < match level {
                            Level::Easy => 2,
                            Level::Medium => s.count,
                            Level::Hard => {
                                let known = h.iter().filter(|c| *c % 13 == s.color).count();
                                (s.count - 1) * 2
                                    + known
                                    + usize::from(s.hands[s.last].is_empty()) * 4
                            }
                        }
                {
                    return Some(Challenge);
                }
                if s.hands[s.last].is_empty() {
                    return Some(Pass);
                }
            }
            let r = (0..13)
                .max_by_key(|r| h.iter().filter(|c| *c % 13 == *r).count())
                .unwrap();
            let mut v: Vec<_> = h.iter().copied().filter(|c| c % 13 == r).collect();
            if level == Level::Hard && h.len() <= 4 && v.len() < h.len() && rng.random(3) == 0 {
                v = h.clone();
            } else if level == Level::Easy || rng.random(4) == 0 {
                v = h.iter().take(1 + rng.random(4)).copied().collect()
            }
            return Some(Claim(v, r));
        }
        let mut actions = self.legal_actions(s.turn);
        if actions.is_empty() {
            return None;
        }
        let mut rng = s.clone();
        let i = rng.random(actions.len());
        if self.game == TriviaG5 {
            return Some(s.quiz_bot(level));
        }
        actions.rotate_left(i);
        if self.game == Tarneeb && s.phase == 0 {
            let h = &s.hands[s.turn];
            let suit = (0..4)
                .max_by_key(|t| {
                    h.iter()
                        .filter(|c| *c / 13 == *t)
                        .map(|c| {
                            if level == Level::Hard && c % 13 >= 10 {
                                3
                            } else {
                                2
                            }
                        })
                        .sum::<usize>()
                })
                .unwrap();
            let strength = h
                .iter()
                .filter(|c| *c / 13 == suit || *c % 13 >= 11)
                .count();
            let b = 7.max(s.bid + 1);
            return Some(
                if actions.contains(&Pass)
                    && (b > strength.min(9) || level == Level::Easy && s.bid > 0)
                {
                    Pass
                } else {
                    Bid(b, suit)
                },
            );
        }
        if level == Level::Easy {
            return Some(actions[0].clone());
        }
        actions.into_iter().max_by_key(|a| match self.game {
            Sequence | Ludo | Jackaroo | SnakesLadders => s.board_value(self.game, a, level),
            _ => s.card_value(self.game, a, level),
        })
    }
}
fn uno_rank(c: usize) -> usize {
    if c >= 100 {
        13 + (c - 100) / 4
    } else {
        (c % 25).div_ceil(2)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn simulations() {
        for (g, n) in [
            (Uno, 4),
            (Bluff, 4),
            (Baloot, 4),
            (Tarneeb, 4),
            (Rummy, 4),
            (Donkey, 4),
            (Jackaroo, 4),
            (Ludo, 4),
            (SnakesLadders, 4),
            (Sequence, 4),
            (TriviaG5, 4),
        ] {
            for seed in 0..50 {
                let mut t = Table::new(g, n, seed).unwrap();
                while t.s.winner.is_none() {
                    assert!(t.s.moves < 5000, "{g:?} {seed} {:?}", t.s);
                    let p = t.s.turn;
                    let a = t
                        .compute_bot_action(
                            [Level::Easy, Level::Medium, Level::Hard][(seed as usize + p) % 3],
                        )
                        .unwrap_or_else(|| panic!("{g:?} {seed} {:?}", t.s));
                    t = t.apply_action(p, a).unwrap();
                    assert!(t.s.turn < n);
                    assert!(t.apply_action(p, Play(999)).is_err());
                }
                assert!(t.s.winner.unwrap() < n);
            }
            println!("{g:?}: 50 completed");
        }
    }
}
#[test]
fn questions() {
    assert_eq!(quiz::QUESTIONS.len(), 300);
    for q in quiz::QUESTIONS.iter() {
        assert_eq!(q["question"].as_array().unwrap().len(), 2);
        assert!(q["correct"].as_u64().unwrap() < 4);
    }
}

impl Table {
    // Keep the earlier policy for replays recorded before 1.3.
    pub fn solo_bot(&self, level: Level) -> Option<Action> {
        if level != Level::Hard || !matches!(self.game, Jackaroo | Ludo | Tarneeb | Baloot) {
            return self.compute_bot_action(level);
        }
        if self.game == Tarneeb && self.s.phase == 0 {
            return self.compute_bot_action(level);
        }
        self.legal_actions(self.s.turn)
            .into_iter()
            .max_by_key(|a| match self.game {
                Baloot | Tarneeb => self.s.trick_strategy(self.game, a),
                _ => self.s.tactical_board(self.game, a),
            })
    }
}
