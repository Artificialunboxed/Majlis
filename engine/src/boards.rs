use super::*;
fn track(g: Game) -> usize {
    if g == Ludo { 52 } else { 64 }
}
fn position(g: Game, i: usize, x: usize) -> usize {
    (x + track(g) / 4 * (i / 4) - 1) % track(g)
}
fn safe(g: Game, i: usize, x: usize) -> bool {
    if g == Jackaroo {
        x == 1
    } else {
        matches!(position(g, i, x) % 13, 0 | 8)
    }
}
fn corner(i: usize) -> bool {
    matches!(i, 0 | 9 | 90 | 99)
}
fn face(i: usize) -> usize {
    let j = (i - 1 - usize::from(i > 9) - usize::from(i > 90)) % 48;
    j / 12 * 13 + j % 12 + usize::from(j % 12 >= 9)
}
fn lines(i: usize) -> Vec<Vec<usize>> {
    let mut v = vec![];
    for (dx, dy) in [(0, 1), (1, 1), (1, 0), (1, -1)] {
        for k in 0..5 {
            let mut line = vec![];
            for j in 0..5 {
                let x = (i % 10) as i32 + dx * (j - k);
                let y = (i / 10) as i32 + dy * (j - k);
                if (0..10).contains(&x) && (0..10).contains(&y) {
                    line.push((x + y * 10) as usize)
                }
            }
            if line.len() == 5 {
                v.push(line)
            }
        }
    }
    v
}
impl State {
    fn team(&self) -> usize {
        if self.n() == 4 {
            self.turn % 2
        } else {
            self.turn
        }
    }
    fn seq_actions(&self) -> Vec<Action> {
        let mut v = vec![];
        for &c in &self.hands[self.turn] {
            let before = v.len();
            for i in 1..99 {
                if corner(i) {
                    continue;
                }
                let b = self.board[i];
                if if matches!(c, 22 | 48) {
                    b > 0 && b != self.team() + 1 && !self.flags[i]
                } else {
                    b == 0 && (c % 13 == 9 || face(i) == c)
                } {
                    v.push(Move(c, i, 0))
                }
            }
            if before == v.len() && !self.stock.is_empty() && c % 13 != 9 {
                v.push(Burn(c))
            }
        }
        if v.is_empty() {
            v.push(Pass)
        }
        v
    }
    fn seq(&mut self, a: Action) {
        let team = self.team();
        if let Move(c, _, _) | Burn(c) = a {
            self.remove(c);
            if let Some(x) = self.stock.pop() {
                self.hands[self.turn].push(x)
            }
            if let Move(_, i, _) = a {
                self.count = 0;
                if self.board[i] != 0 {
                    self.board[i] = 0
                } else {
                    self.board[i] = team + 1;
                    for line in lines(i) {
                        if line.iter().all(|&j| corner(j) || self.board[j] == team + 1)
                            && line.iter().filter(|&&j| self.flags[j]).count() < 2
                        {
                            for j in line {
                                if !corner(j) {
                                    self.flags[j] = true
                                }
                            }
                            self.scores[team] += 1;
                            if self.scores[team] >= if self.n() == 3 { 1 } else { 2 } {
                                self.winner = Some(team);
                                return;
                            }
                        }
                    }
                }
            }
        } else {
            self.count += 1;
            if self.count == self.n() {
                self.winner = (0..self.n().min(3)).max_by_key(|&i| self.scores[i])
            }
        }
        if !matches!(a, Burn(_)) {
            self.next()
        }
    }
    fn dest(&self, g: Game, i: usize, d: usize) -> Option<(usize, Option<usize>)> {
        let len = track(g);
        let old = self.board[i];
        let x = match d {
            0 if old == 0 => 1,
            0 => return None,
            _ if old == 0 => return None,
            99 if old <= len => (old + len - 5) % len + 1,
            99 => return None,
            _ => old + d,
        };
        if x > len + if g == Ludo { 5 } else { 4 } {
            return None;
        }
        // Home lanes are private. A protected start cannot be jumped.
        if g == Jackaroo && d != 0 && old <= len {
            let steps = if d == 99 { 4 } else { d.min(len - old) };
            for k in 1..=steps {
                let y = if d == 99 {
                    (old + len - 1 - k) % len + 1
                } else {
                    old + k
                };
                if self
                    .board
                    .iter()
                    .enumerate()
                    .any(|(j, &z)| j != i && z == 1 && position(g, j, z) == position(g, i, y))
                {
                    return None;
                }
            }
        }
        if x > len {
            if self.board.iter().enumerate().any(|(j, &y)| {
                j != i
                    && j / 4 == i / 4
                    && y > len
                    && y <= x
                    && y > old
                    && !(g == Ludo && y == len + 5)
            }) {
                return None;
            }
            return Some((x, None));
        }
        for (j, &y) in self.board.iter().enumerate() {
            if j == i || y == 0 || y > len || position(g, i, x) != position(g, j, y) {
                continue;
            }
            if g == Ludo && safe(g, j, y) {
                continue;
            }
            if j / 4 == i / 4 || safe(g, j, y) {
                return None;
            }
            return Some((x, Some(j)));
        }
        Some((x, None))
    }
    fn step(&mut self, g: Game, i: usize, d: usize) -> bool {
        let (x, hit) = self.dest(g, i, d).unwrap();
        self.board[i] = x;
        if let Some(j) = hit {
            self.board[j] = 0
        }
        hit.is_some()
    }
    fn finished(&self, g: Game, p: usize) -> bool {
        self.board[p * 4..p * 4 + 4]
            .iter()
            .all(|&x| if g == Ludo { x == 57 } else { x > 64 })
    }
    fn jack_actions(&self) -> Vec<Action> {
        let mut v = vec![];
        let p = if self.finished(Jackaroo, self.turn) {
            (self.turn + 2) % 4
        } else {
            self.turn
        };
        let movable = |i: usize| (2..=64).contains(&self.board[i]);
        for &c in &self.hands[self.turn] {
            let r = c % 13 + 2;
            if r == 11 {
                for i in 0..16 {
                    for j in i + 1..16 {
                        if movable(i) && movable(j) && i / 4 != j / 4 {
                            v.push(Swap(c, i, j))
                        }
                    }
                }
                continue;
            }
            if r == 10 && !self.hands[(self.turn + 1) % 4].is_empty() {
                v.push(Move(c, 16, 0))
            }
            for i in 0..16 {
                if r == 5 && i / 4 != p && !movable(i) {
                    continue;
                }
                if i / 4 != p && r != 5 {
                    continue;
                }
                let d = match r {
                    13 | 14 if self.board[i] == 0 => 0,
                    14 => 1,
                    4 => 99,
                    _ => r,
                };
                if self.dest(Jackaroo, i, d).is_some()
                    && !(r == 5 && i / 4 != p && self.board[i] + 5 > 64)
                {
                    v.push(Move(c, i, d))
                }
                if r == 7 {
                    for k in 1..7 {
                        if self.dest(Jackaroo, i, k).is_none() {
                            continue;
                        }
                        let mut temp = self.clone();
                        temp.step(Jackaroo, i, k);
                        for j in p * 4..p * 4 + 4 {
                            if i != j && temp.dest(Jackaroo, j, 7 - k).is_some() {
                                v.push(Split(c, i, k, j))
                            }
                        }
                    }
                }
            }
        }
        if v.is_empty() {
            v.extend(self.hands[self.turn].iter().copied().map(Burn))
        }
        v
    }
    fn ludo(&self) -> Vec<Action> {
        if self.pending == 0 {
            return vec![Roll];
        }
        let mut v = vec![];
        for i in self.turn * 4..self.turn * 4 + 4 {
            let d = if self.board[i] == 0 && self.pending == 6 {
                0
            } else {
                self.pending
            };
            if self.dest(Ludo, i, d).is_some() {
                v.push(Move(0, i, d))
            }
        }
        if v.is_empty() {
            v.push(Pass)
        }
        v
    }
    pub(super) fn board_actions(&self, g: Game) -> Vec<Action> {
        match g {
            Sequence => self.seq_actions(),
            Jackaroo => self.jack_actions(),
            Ludo => self.ludo(),
            _ => vec![Roll],
        }
    }
    pub(super) fn board_play(&mut self, g: Game, a: Action) {
        match g {
            SnakesLadders => {
                self.pending = self.random(6) + 1;
                let mut x = self.board[self.turn] + self.pending;
                if x > 100 {
                    x = if self.bounce {
                        200 - x
                    } else {
                        self.board[self.turn]
                    }
                }
                self.lead = x;
                self.board[self.turn] = match x {
                    3 => 22,
                    8 => 30,
                    20 => 41,
                    28 => 76,
                    42 => 63,
                    51 => 67,
                    71 => 92,
                    80 => 99,
                    17 => 4,
                    54 => 34,
                    62 => 19,
                    64 => 60,
                    87 => 24,
                    93 => 73,
                    95 => 75,
                    98 => 79,
                    _ => x,
                };
                if x == 100 {
                    self.winner = Some(self.turn)
                } else {
                    self.next()
                }
            }
            Ludo => {
                if a == Roll {
                    self.pending = self.random(6) + 1;
                    if self.pending == 6 {
                        self.streak += 1
                    } else {
                        self.streak = 0
                    }
                    if self.streak == 3 {
                        self.pending = 0;
                        self.streak = 0;
                        self.next()
                    }
                    return;
                }
                let hit = if let Move(_, i, d) = a {
                    self.step(g, i, d)
                } else {
                    false
                };
                if self.finished(g, self.turn) {
                    self.winner = Some(self.turn)
                }
                if !hit && self.pending != 6 {
                    self.next()
                }
                self.pending = 0;
            }
            Jackaroo => {
                let mut skip = false;
                let card = match a {
                    Move(c, 16, _) => {
                        self.pile
                            .push(self.hands[(self.turn + 1) % 4].pop().unwrap());
                        skip = true;
                        c
                    }
                    Move(c, i, d) => {
                        self.step(g, i, d);
                        c
                    }
                    Swap(c, i, j) => {
                        let x = position(g, i, self.board[i]);
                        let y = position(g, j, self.board[j]);
                        self.board[i] = (y + 64 - i / 4 * 16) % 64 + 1;
                        self.board[j] = (x + 64 - j / 4 * 16) % 64 + 1;
                        c
                    }
                    Split(c, i, k, j) => {
                        self.step(g, i, k);
                        self.step(g, j, 7 - k);
                        c
                    }
                    Burn(c) => c,
                    _ => unreachable!(),
                };
                self.remove(card);
                self.pile.push(card);
                for team in 0..2 {
                    if self.finished(g, team) && self.finished(g, team + 2) {
                        self.winner = Some(team);
                        return;
                    }
                }
                if self.hands.iter().all(Vec::is_empty) {
                    if self.stock.len() < 16 {
                        self.stock.append(&mut self.pile)
                    }
                    self.deal(4)
                }
                if skip {
                    self.next()
                }
                self.next();
                while self.hands[self.turn].is_empty() {
                    self.next()
                }
            }
            Sequence => self.seq(a),
            _ => unreachable!(),
        }
    }
    pub(super) fn board_value(&self, g: Game, a: &Action, l: Level) -> i32 {
        if g == Jackaroo && l == Level::Hard {
            let mut future = self.clone();
            future.board_play(g, a.clone());
            let team = self.turn % 2;
            if let Some(win) = future.winner {
                return if team == win { 10000 } else { -10000 };
            }
            let value = |x: usize| match x {
                0 => 0,
                1 => 35,
                2..=64 => 24 + x as i32,
                _ => 180 + x as i32,
            };
            return self
                .board
                .iter()
                .zip(&future.board)
                .enumerate()
                .map(|(i, (&old, &new))| {
                    let sign = if i / 4 % 2 == team { 1 } else { -1 };
                    (value(new) - value(old)) * sign
                })
                .sum::<i32>()
                + if matches!(a, Move(_, 16, _)) { 6 } else { 0 };
        }
        match *a {
            Move(_, i, _) if g == Sequence => lines(i)
                .iter()
                .map(|line| {
                    let own = line
                        .iter()
                        .filter(|&&j| corner(j) || self.board[j] == self.team() + 1)
                        .count();
                    let opp = line
                        .iter()
                        .filter(|&&j| {
                            corner(j) || self.board[j] != 0 && self.board[j] != self.team() + 1
                        })
                        .count();
                    if self.board[i] != 0 {
                        return if opp >= 5 { 6000 } else { (opp * opp) as i32 };
                    }
                    if own == 4 {
                        10000
                    } else if l == Level::Hard && opp >= 4 {
                        5000
                    } else {
                        (own * own + opp) as i32
                    }
                })
                .max()
                .unwrap_or(0),
            Move(_, 16, _) if g == Jackaroo => -1,
            Move(_, i, d) => {
                let (x, hit) = self.dest(g, i, d).unwrap();
                if g == Jackaroo && i / 4 % 2 != self.turn % 2 {
                    return -5;
                }
                (if hit.is_some() { 50 } else { 0 })
                    + if g == Ludo && l == Level::Hard && x <= 52 && safe(g, i, x) {
                        28
                    } else {
                        0
                    }
                    + if x > track(g) {
                        120
                    } else if d == 0 {
                        70
                    } else {
                        x as i32
                    }
            }
            Split(..) => 45,
            Swap(_, i, j) => {
                let mut t = self.clone();
                t.board_play(g, a.clone());
                [i, j]
                    .iter()
                    .map(|&k| {
                        (t.board[k] as i32 - self.board[k] as i32)
                            * if k / 4 % 2 == self.turn % 2 { 1 } else { -1 }
                    })
                    .sum()
            }
            _ => 0,
        }
    }
}
#[test]
fn jackaroo_powers() {
    let mut t = Table::new(Jackaroo, 4, 1).unwrap();
    t.s.hands[0] = vec![9, 5];
    assert_eq!(t.legal_actions(0), vec![Burn(9), Burn(5)]);
    t.s.board[0] = 4;
    t.s.board[1] = 20;
    t.s.board[4] = 9;
    let u = t.apply_action(0, Swap(9, 0, 4)).unwrap();
    assert_eq!(u.s.board[0], 25);
    assert_eq!(u.s.board[4], 52);
    let u = t.apply_action(0, Split(5, 0, 3, 1)).unwrap();
    assert_eq!(&u.s.board[..2], &[7, 24]);
}

impl State {
    pub(super) fn tactical_board(&self, g: Game, a: &Action) -> i32 {
        let mut score = self.board_value(g, a, Level::Hard);
        if score.abs() >= 10000 {
            return score;
        }
        let mut next = self.clone();
        next.board_play(g, a.clone());
        let exposure = |s: &State| {
            let mut risk = 0;
            for (i, &x) in s.board.iter().enumerate() {
                if x == 0 || x > track(g) || safe(g, i, x) {
                    continue;
                }
                let allied = |p: usize| {
                    if g == Jackaroo {
                        p % 2 == self.turn % 2
                    } else {
                        p == self.turn
                    }
                };
                if !allied(i / 4) {
                    continue;
                }
                for (j, &y) in s.board.iter().enumerate() {
                    if y == 0 || y > track(g) || allied(j / 4) {
                        continue;
                    }
                    let gap = (track(g) + position(g, i, x) - position(g, j, y)) % track(g);
                    if (1..=6).contains(&gap) && y + gap <= track(g) {
                        risk += 4 + x as i32 / 6;
                    }
                }
            }
            risk
        };
        score += exposure(self) - exposure(&next);
        if g == Ludo {
            for (&a, &b) in self.board.iter().zip(&next.board) {
                if a > 0 && b == 0 {
                    score += a as i32;
                }
            }
        }
        score
    }
}
