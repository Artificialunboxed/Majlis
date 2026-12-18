use super::*;
use std::sync::LazyLock;
pub static QUESTIONS: LazyLock<Vec<serde_json::Value>> =
    LazyLock::new(|| serde_json::from_str(include_str!("questions.json")).unwrap());
impl State {
    fn correct(&self) -> usize {
        QUESTIONS[*self.stock.last().unwrap()]["correct"]
            .as_u64()
            .unwrap() as usize
    }
    pub(super) fn quiz_bot(&self, l: Level) -> Action {
        let x = self.correct();
        let p = match l {
            Level::Easy => 55,
            Level::Medium => 75,
            Level::Hard => 92,
        };
        Answer(if self.seed % 100 < p {
            x
        } else {
            (x + 1 + (self.seed % 3) as usize) % 4
        })
    }
    pub(super) fn answer(&mut self, a: Action) {
        if a == Answer(self.correct()) && self.elapsed_ms < 15000 {
            self.scores[self.turn] += 100 + ((15000 - self.elapsed_ms) / 100) as i32
        }
        self.elapsed_ms = 0;
        self.next();
        if self.turn == 0 {
            self.last = self.stock.pop().unwrap();
            self.round += 1;
            if self.stock.is_empty() {
                self.winner = (0..self.n()).max_by_key(|&i| self.scores[i])
            }
        }
    }
}
