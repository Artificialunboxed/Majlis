use super::*;
fn combinations(
    h: &[usize],
    k: usize,
    start: usize,
    row: &mut Vec<usize>,
    out: &mut Vec<Vec<usize>>,
) {
    if k == 0 {
        out.push(row.clone());
        return;
    }
    for i in start..h.len() {
        row.push(h[i]);
        combinations(h, k - 1, i + 1, row, out);
        row.pop();
    }
}
fn groups(h: &[usize], k: usize) -> Vec<Vec<usize>> {
    let mut out = vec![];
    combinations(h, k, 0, &mut vec![], &mut out);
    out
}
fn meld(v: &[usize]) -> bool {
    let mut x = v.to_vec();
    x.sort();
    x.iter().all(|c| c % 13 == x[0] % 13)
        || x.windows(2)
            .all(|w| w[0] + 1 == w[1] && w[0] / 13 == w[1] / 13)
}
fn points(c: usize, trump: usize) -> i32 {
    if c / 13 == trump {
        match c % 13 {
            9 => return 20,
            7 => return 14,
            _ => (),
        }
    }
    match c % 13 {
        12 => 11,
        8 => 10,
        11 => 4,
        10 => 3,
        9 => 2,
        _ => 0,
    }
}
fn power(c: usize, trump: usize, lead: usize, g: Game) -> i32 {
    let suit = c / 13;
    let p = if g == Baloot {
        points(c, trump) * 13
    } else {
        0
    };
    (if suit == trump {
        500
    } else if suit == lead {
        250
    } else {
        0
    }) + p
        + c as i32 % 13
}
fn projects(hand: &[usize], trump: usize) -> i32 {
    let mut total = 0;
    for r in 5..13 {
        if hand.iter().filter(|c| *c % 13 == r).count() == 4 {
            total += match r {
                12 if trump == 4 => 400,
                8..=12 => 100,
                _ => 0,
            }
        }
    }
    for suit in 0..4 {
        let mut run = 0;
        for r in 5..=13 {
            if r < 13 && hand.contains(&(suit * 13 + r)) {
                run += 1
            } else {
                total += match run {
                    3 => 20,
                    4 => 50,
                    5.. => 100,
                    _ => 0,
                };
                run = 0
            }
        }
        if suit == trump && hand.contains(&(suit * 13 + 10)) && hand.contains(&(suit * 13 + 11)) {
            total += 20
        }
    }
    total
}
impl State {
    pub(super) fn start_bid(&mut self, g: Game) {
        self.stock = (0..52).filter(|c| g == Tarneeb || c % 13 >= 5).collect();
        self.bid = 0;
        self.count = 0;
        self.phase = 0;
        self.multiplier = 1;
        self.tricks = [0; 2];
        self.projects = [0; 2];
        self.turn = self.round % 4;
        self.color = 4;
        self.deal(if g == Tarneeb { 13 } else { 5 });
        // The exposed card is public. The other eleven stay in the stock.
        if g == Baloot {
            self.pile.push(self.stock.pop().unwrap());
        }
    }
    fn trick_actions(&self, g: Game) -> Vec<Action> {
        let mut v = vec![];
        if self.phase == 0 {
            if g == Tarneeb {
                for b in 7.max(self.bid + 1)..=13 {
                    for t in 0..4 {
                        v.push(Bid(b, t))
                    }
                }
            } else {
                let up = self
                    .pile
                    .first()
                    .copied()
                    .unwrap_or(self.hands[self.round % 4][0])
                    / 13;
                v.push(Bid(1, 4));
                if self.count < 4 {
                    v.push(Bid(2, up));
                    if self.count >= 2 {
                        v.push(Bid(3, 4))
                    }
                } else {
                    for t in 0..4 {
                        if t != up {
                            v.push(Bid(2, t))
                        }
                    }
                }
            }
            if g == Baloot || self.bid != 0 || self.count < 3 {
                v.push(Pass)
            }
            return v;
        }
        if self.phase == 1 {
            return vec![Pass, Raise(self.multiplier + 1)];
        }
        let h = &self.hands[self.turn];
        let mut choices = h.clone();
        if !self.pile.is_empty() {
            let suit = self.pile[0] / 13;
            if h.iter().any(|c| c / 13 == suit) {
                choices.retain(|c| c / 13 == suit)
            } else if g == Baloot
                && self.color < 4
                && self.best(g) % 2 != self.pile.len() % 2
                && h.iter().any(|c| c / 13 == self.color)
            {
                choices.retain(|c| c / 13 == self.color)
            }
            if g == Baloot && choices.iter().all(|c| c / 13 == self.color) {
                let best = power(self.pile[self.best(g)], self.color, suit, g);
                if choices
                    .iter()
                    .any(|c| power(*c, self.color, suit, g) > best)
                {
                    choices.retain(|c| power(*c, self.color, suit, g) > best)
                }
            }
        }
        choices.into_iter().map(Play).collect()
    }
    fn best(&self, g: Game) -> usize {
        (0..self.pile.len())
            .max_by_key(|i| power(self.pile[*i], self.color, self.pile[0] / 13, g))
            .unwrap()
    }
    fn begin_trick(&mut self, g: Game) {
        self.turn = if g == Baloot {
            self.round % 4
        } else {
            self.bidder
        };
        self.phase = 2;
        if g == Baloot {
            for (i, h) in self.hands.iter().enumerate() {
                self.projects[i % 2] += projects(h, self.color)
            }
        }
    }
    fn trick_play(&mut self, g: Game, a: Action) {
        match a {
            Bid(b, t) => {
                self.bid = b;
                self.color = t;
                self.bidder = self.turn;
                self.count = 0;
                if g == Baloot {
                    if b == 3 {
                        self.bidder = (self.turn + 2) % 4
                    }
                    if let Some(up) = self.pile.pop() {
                        self.hands[self.bidder].push(up);
                        for player in 0..4 {
                            while self.hands[player].len() < 8 {
                                self.hands[player].push(self.stock.pop().unwrap());
                            }
                        }
                    }
                    self.phase = 1;
                    self.next()
                } else if b == 13 {
                    self.begin_trick(g)
                } else {
                    self.next()
                }
            }
            Raise(n) => {
                self.multiplier = n;
                if n == 5 {
                    self.begin_trick(g)
                } else {
                    self.next()
                }
            }
            Pass => {
                self.count += 1;
                if g == Baloot && self.phase == 0 && self.count == 8 {
                    for hand in &mut self.hands {
                        hand.clear()
                    }
                    self.pile.clear();
                    self.round += 1;
                    self.start_bid(g);
                } else if self.phase == 1 || g == Tarneeb && self.bid > 0 && self.count == 3 {
                    self.begin_trick(g)
                } else {
                    self.next()
                }
            }
            Play(c) => {
                self.remove(c);
                self.pile.push(c);
                self.next();
                if self.pile.len() != 4 {
                    return;
                }
                self.turn = (self.turn + self.best(g)) % 4;
                let team = self.turn % 2;
                let end = self.hands.iter().all(Vec::is_empty);
                self.tricks[team] += if g == Tarneeb {
                    1
                } else {
                    self.pile
                        .iter()
                        .map(|c| points(*c, self.color))
                        .sum::<i32>()
                        + if end { 10 } else { 0 }
                };
                self.stock.append(&mut self.pile);
                if !end {
                    return;
                }
                let b = self.bidder % 2;
                if g == Tarneeb {
                    if self.tricks[b] < self.bid as i32 {
                        self.tricks[b] = -(self.bid as i32)
                    } else {
                        self.tricks[1 - b] = 0
                    }
                } else {
                    let sun = self.color == 4;
                    if self.tricks[b] + self.projects[b]
                        <= self.tricks[1 - b] + self.projects[1 - b]
                    {
                        self.projects[1 - b] += self.projects[b];
                        self.projects[b] = 0;
                        self.tricks[1 - b] += self.tricks[b];
                        self.tricks[b] = 0
                    }
                    for i in 0..2 {
                        self.tricks[i] = ((self.tricks[i] + 5) / 10 * (if sun { 2 } else { 1 })
                            + self.projects[i] / 10)
                            * self.multiplier as i32
                    }
                    if self.multiplier == 5 {
                        self.winner = Some(usize::from(self.tricks[1] > self.tricks[0]));
                        return;
                    }
                }
                for i in 0..2 {
                    self.scores[i] += self.tricks[i]
                }
                self.round += 1;
                if self.scores[0].max(self.scores[1]) >= self.target
                    && self.scores[0] != self.scores[1]
                {
                    self.winner = Some(usize::from(self.scores[1] > self.scores[0]))
                } else {
                    self.start_bid(g)
                }
            }
            _ => unreachable!(),
        }
    }
    pub(super) fn card_actions(&self, g: Game) -> Vec<Action> {
        let h = &self.hands[self.turn];
        let mut v = vec![];
        match g {
            Baloot | Tarneeb => return self.trick_actions(g),
            Uno => {
                if self.phase == 1 {
                    return vec![Call, Pass];
                }
                if self.phase == 2 {
                    v.push(Challenge)
                }
                for &c in h {
                    let r = uno_rank(c);
                    if self.pending > 0 && (!self.stacking || !matches!(r, 12 | 14)) {
                        continue;
                    }
                    if r >= 13 {
                        for t in 0..4 {
                            v.push(Wild(c, t))
                        }
                    } else if c / 25 == self.color || r == uno_rank(*self.pile.last().unwrap()) {
                        v.push(Play(c))
                    }
                }
                v.push(Draw)
            }
            Bluff => {
                if self.count > 0 {
                    v.push(Challenge);
                    if self.hands[self.last].is_empty() {
                        v.push(Pass);
                        return v;
                    }
                }
                for k in 1..=4.min(h.len()) {
                    for cards in groups(h, k) {
                        for r in 0..13 {
                            v.push(Claim(cards.clone(), r))
                        }
                    }
                }
            }
            Donkey => {
                if self.moves == 0 {
                    return vec![Play(51)];
                }
                let suit = self.pile.first().map(|c| c / 13);
                for &c in h {
                    if !h.iter().any(|x| Some(x / 13) == suit) || Some(c / 13) == suit {
                        v.push(Play(c))
                    }
                }
            }
            Rummy => {
                if self.phase == 0 {
                    if !self.stock.is_empty() {
                        v.push(Draw)
                    }
                    if !self.pile.is_empty() {
                        v.push(Take)
                    }
                } else {
                    for &c in h {
                        v.push(Play(c));
                        for (i, m) in self.melds.iter().enumerate() {
                            let mut test = m.clone();
                            test.push(c);
                            if meld(&test) {
                                v.push(Lay(c, i))
                            }
                        }
                    }
                    for k in 3..=4 {
                        for m in groups(h, k) {
                            if meld(&m) {
                                v.push(Meld(m))
                            }
                        }
                    }
                    let mut sorted = h.clone();
                    sorted.sort();
                    for k in 5..=h.len() {
                        for m in sorted.windows(k) {
                            if meld(m) {
                                v.push(Meld(m.to_vec()))
                            }
                        }
                    }
                }
            }
            _ => unreachable!(),
        }
        v
    }
    fn draw_uno(&mut self, p: usize, n: usize) {
        for _ in 0..n {
            if self.stock.is_empty() {
                let top = self.pile.pop().unwrap();
                self.stock.append(&mut self.pile);
                self.pile.push(top);
                self.shuffle()
            }
            if let Some(c) = self.stock.pop() {
                self.hands[p].push(c)
            }
        }
    }
    fn uno_next(&mut self) {
        self.next();
        if self.pending > 0 && !self.stacking {
            self.draw_uno(self.turn, self.pending);
            self.pending = 0;
            self.next()
        }
    }
    fn uno(&mut self, a: Action) {
        let p = self.turn;
        if self.phase == 1 {
            self.turn = self.lead;
            self.phase = if a == Call { 0 } else { 2 };
            self.uno_next();
            return;
        }
        self.phase = 0;
        match a {
            Challenge => self.draw_uno(self.last, 2),
            Draw => {
                self.draw_uno(p, self.pending.max(1));
                self.pending = 0;
                self.next()
            }
            Play(c) | Wild(c, _) => {
                self.last = p;
                self.remove(c);
                self.pile.push(c);
                self.color = if let Wild(_, t) = a { t } else { c / 25 };
                match uno_rank(c) {
                    10 => self.next(),
                    11 => {
                        self.reverse = !self.reverse;
                        if self.n() == 2 {
                            self.next()
                        }
                    }
                    12 => self.pending += 2,
                    14 => self.pending += 4,
                    _ => (),
                }
                if self.hands[p].is_empty() {
                    self.winner = Some(p)
                } else if self.hands[p].len() == 1 {
                    self.lead = self.turn;
                    self.turn = p;
                    self.phase = 1
                } else {
                    self.uno_next()
                }
            }
            _ => unreachable!(),
        }
    }
    pub(super) fn card_play(&mut self, g: Game, p: usize, a: Action) {
        match g {
            Baloot | Tarneeb => self.trick_play(g, a),
            Uno => self.uno(a),
            Bluff => match a {
                Pass => self.winner = Some(self.last),
                Claim(cards, r) => {
                    self.last = p;
                    self.count = cards.len();
                    self.color = r;
                    for c in cards {
                        self.remove(c);
                        self.pile.push(c)
                    }
                    self.next()
                }
                Challenge => {
                    let lying = self
                        .pile
                        .iter()
                        .rev()
                        .take(self.count)
                        .any(|c| c % 13 != self.color);
                    let loser = if lying { self.last } else { p };
                    self.hands[loser].append(&mut self.pile);
                    self.count = 0;
                    if self.hands[self.last].is_empty() {
                        self.winner = Some(self.last)
                    }
                    self.turn = loser;
                    self.next()
                }
                _ => unreachable!(),
            },
            Donkey => {
                if let Play(c) = a {
                    if self.pile.is_empty() {
                        self.melds.clear();
                        self.count = self.hands.iter().filter(|h| !h.is_empty()).count()
                    }
                    self.remove(c);
                    self.pile.push(c);
                    self.melds.push(vec![p]);
                    let hit = c / 13 != self.pile[0] / 13;
                    if hit || self.pile.len() == self.count {
                        self.color = 4;
                        self.turn = self.melds[self.best(g)][0];
                        if hit {
                            self.hands[self.turn].append(&mut self.pile)
                        } else {
                            self.pile.clear()
                        }
                    } else {
                        self.next()
                    }
                    if self.hands[p].is_empty() && !self.flags.contains(&true) {
                        self.flags[p] = true;
                    }
                    if self.hands.iter().filter(|h| !h.is_empty()).count() <= 1 {
                        self.winner = Some(self.flags.iter().position(|&out| out).unwrap_or(p));
                        return;
                    }
                    while self.hands[self.turn].is_empty() {
                        self.next()
                    }
                }
            }
            Rummy => {
                match a {
                    Draw | Take => {
                        self.hands[p].push(
                            if a == Draw {
                                self.stock.pop()
                            } else {
                                self.pile.pop()
                            }
                            .unwrap(),
                        );
                        self.phase = 1
                    }
                    Lay(c, i) => {
                        self.remove(c);
                        self.melds[i].push(c)
                    }
                    Meld(m) => {
                        for &c in &m {
                            self.remove(c)
                        }
                        self.melds.push(m)
                    }
                    Play(c) => {
                        self.remove(c);
                        self.pile.push(c);
                        self.phase = 0;
                        self.next()
                    }
                    _ => unreachable!(),
                }
                if self.hands[p].is_empty() || self.stock.is_empty() && self.phase == 0 {
                    for (i, h) in self.hands.iter().enumerate() {
                        self.scores[i] = h
                            .iter()
                            .map(|c| {
                                if c % 13 == 12 {
                                    1
                                } else {
                                    (c % 13 + 2).min(10) as i32
                                }
                            })
                            .sum()
                    }
                    self.winner = (0..self.n()).min_by_key(|i| self.scores[*i])
                }
            }
            _ => unreachable!(),
        }
    }
    pub(super) fn card_value(&self, g: Game, a: &Action, l: Level) -> i32 {
        let h = &self.hands[self.turn];
        match a {
            Call => 100,
            Pass if g == Bluff => -100,
            Challenge if g == Uno => 100,
            Challenge => {
                if h.iter().filter(|c| *c % 13 == self.color).count() + self.count > 4
                    || self.count >= 3
                {
                    100
                } else {
                    0
                }
            }
            Claim(v, r) => {
                v.len() as i32 * 2
                    + if v.iter().all(|c| c % 13 == *r) {
                        if l == Level::Hard { 12 } else { 4 }
                    } else {
                        0
                    }
            }
            Play(c) if g == Uno => {
                let next = (self.turn + if self.reverse { self.n() - 1 } else { 1 }) % self.n();
                let pressure = if self.hands[next].len() <= 2 && uno_rank(*c) >= 10 {
                    35
                } else {
                    0
                };
                pressure
                    + 5
                    + uno_rank(*c) as i32
                    + h.iter().filter(|x| *x / 25 == *c / 25).count() as i32
            }
            Play(c) if g == Rummy => {
                // Retain pairs, adjacent cards and one-gap runs.
                let links = h
                    .iter()
                    .filter(|&&x| {
                        x != *c && (x % 13 == *c % 13 || x / 13 == *c / 13 && x.abs_diff(*c) <= 2)
                    })
                    .count();
                let value = if *c % 13 == 12 {
                    1
                } else {
                    (*c % 13 + 2).min(10)
                };
                value as i32 - 12 * links as i32
            }
            Take if g == Rummy && self.stock.len() > 1 => {
                let c = *self.pile.last().unwrap();
                if groups(h, 2).iter().any(|v| meld(&[v[0], v[1], c])) {
                    40
                } else {
                    -1
                }
            }
            Play(c) if g == Donkey && !self.pile.is_empty() => {
                let top = self.pile[self.best(g)];
                if *c / 13 != top / 13 || *c < top {
                    50 + (*c % 13) as i32
                } else {
                    -((*c % 13) as i32)
                }
            }
            Wild(_, t) => 5 + h.iter().filter(|c| *c / 25 == *t).count() as i32,
            Play(c) if g == Tarneeb || g == Baloot => {
                let suit = self.pile.first().map_or(c / 13, |x| x / 13);
                let val = power(*c, self.color, suit, g);
                if !self.pile.is_empty() && l == Level::Hard {
                    let best = self.best(g);
                    if (self.pile.len() - best) % 2 == 0 {
                        // Last seat can safely feed points to the winning partner.
                        if self.pile.len() == 3
                            && g == Baloot
                            && val < power(self.pile[best], self.color, suit, g)
                        {
                            return 200 + points(*c, self.color);
                        }
                        return -val;
                    }
                    if val > power(self.pile[best], self.color, suit, g) {
                        return 1000 - val;
                    }
                    return -val;
                }
                if l == Level::Hard && self.pile.is_empty() {
                    let master = (0..13)
                        .map(|r| suit * 13 + r)
                        .all(|x| power(x, self.color, suit, g) <= val || self.stock.contains(&x));
                    return val + if master { 700 } else { 0 }
                        - if suit == self.color && !master {
                            450
                        } else {
                            0
                        };
                }
                val
            }
            Play(c) => (*c % 13) as i32,
            Draw => 1,
            Take => 0,
            Meld(m) => 100 * m.len() as i32,
            Lay(..) => 90,
            Bid(b, t) if g == Baloot => {
                let mut known = h.clone();
                if *b != 3 {
                    known.extend(&self.pile);
                }
                let strength: i32 = known
                    .iter()
                    .map(|&c| points(c, *t) + if c / 13 == *t { 4 } else { 0 })
                    .sum();
                strength + projects(&known, *t) / 3 - if *t == 4 { 23 } else { 34 }
            }
            Raise(2) if g == Baloot && l == Level::Hard => {
                h.iter().map(|&c| points(c, self.color)).sum::<i32>()
                    - if self.color == 4 { 46 } else { 58 }
            }
            Bid(b, t) => {
                let strength = h.iter().filter(|c| *c / 13 == *t || *c % 13 >= 11).count() as i32;
                strength * 3 - (*b as i32) * 2
            }
            Raise(_) => -1,
            _ => 0,
        }
    }
}
#[test]
fn baloot_rules() {
    assert_eq!(
        (0..52)
            .filter(|c| c % 13 >= 5)
            .map(|c| points(c, 4))
            .sum::<i32>(),
        120
    );
    assert_eq!(
        (0..52)
            .filter(|c| c % 13 >= 5)
            .map(|c| points(c, 1))
            .sum::<i32>(),
        152
    );
    assert_eq!(projects(&[12, 25, 38, 51], 4), 400);
    assert_eq!(projects(&[5, 6, 7], 4), 20);
    assert_eq!(projects(&[5, 6, 7, 8], 4), 50);
    assert_eq!(projects(&[5, 6, 7, 8, 9], 4), 100);
    assert_eq!(projects(&[10, 11], 0), 20)
}

impl State {
    pub(super) fn trick_strategy(&self, g: Game, a: &Action) -> i32 {
        let Play(c) = *a else {
            return self.card_value(g, a, Level::Hard);
        };
        let trump = self.color;
        let suit = c / 13;
        let hand = &self.hands[self.turn];
        let cost = if g == Baloot {
            points(c, trump) * 12
        } else {
            0
        } + (c % 13) as i32;
        let lead = self.pile.first().map_or(suit, |x| x / 13);
        let strength = power(c, trump, lead, g);
        let master = (if g == Baloot { 5 } else { 0 }..13).all(|rank| {
            let higher = suit * 13 + rank;
            power(higher, trump, lead, g) <= strength
                || self.stock.contains(&higher)
                || self.pile.contains(&higher)
        });
        if self.pile.is_empty() {
            let count = hand.iter().filter(|x| **x / 13 == suit).count();
            let draw = trump == suit && self.bidder % 2 == self.turn % 2 && count >= 3;
            return if master {
                1000 + cost + if draw { 300 } else { 0 }
            } else {
                -cost
                    + if draw {
                        100
                    } else if suit == trump {
                        -200
                    } else if count == 1 {
                        45
                    } else {
                        0
                    }
            };
        }
        let top = self.best(g);
        let best = power(self.pile[top], trump, lead, g);
        let partner = (self.pile.len() - top) % 2 == 0;
        if partner {
            if self.pile.len() == 3 && strength < best && g == Baloot {
                return 500 + cost;
            }
            return -cost - if strength > best { 400 } else { 0 };
        }
        if strength > best {
            // Secure a valuable pot before fourth seat can overtake.
            let valuable =
                g == Baloot && self.pile.iter().map(|&x| points(x, trump)).sum::<i32>() >= 10;
            return 2000 - strength
                + if master && valuable && self.pile.len() < 3 {
                    400
                } else {
                    0
                };
        }
        -cost
    }
}
