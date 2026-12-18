pub use super::quiz::QUESTIONS;
use super::*;
use serde_json::{Value, json};
use std::ffi::{CStr, CString, c_char};
use std::sync::Mutex;
impl Table {
    pub fn view(&self, p: usize) -> Value {
        let s = &self.s;
        let actions = if self.game == Bluff {
            let mut a = vec![];
            if s.count > 0 && p != s.last {
                a.push(Challenge)
            }
            if s.hands[s.last].is_empty() && s.turn == p {
                a.push(Pass)
            }
            a
        } else {
            self.legal_actions(p)
        };
        let question = if self.game == TriviaG5 && s.winner.is_none() {
            let q = &QUESTIONS[*s.stock.last().unwrap()];
            json!({"prompt":q["question"],"answers":q["answers"]})
        } else {
            Value::Null
        };
        let explanation = if self.game == TriviaG5 && s.round > 0 {
            QUESTIONS[s.last]["explanation"].clone()
        } else {
            Value::Null
        };
        let pile = match self.game {
            Bluff | Jackaroo => vec![],
            Uno | Rummy => s.pile.last().copied().into_iter().collect(),
            _ => s.pile.clone(),
        };
        let trick = if matches!(self.game, Baloot | Tarneeb) && s.phase == 2 && s.stock.len() >= 4 {
            &s.stock[s.stock.len() - 4..]
        } else {
            &[][..]
        };
        json!({"previousTrick":trick,"landing":s.lead,"phase":s.phase,"round":s.round,"target":s.target,"bidder":s.bidder,"multiplier":s.multiplier,"tricks":s.tricks,"projects":s.projects,"locked":s.flags,"game":self.game,"player":p,"turn":s.turn,"hand":s.hands[p],"counts":s.hands.iter().map(Vec::len).collect::<Vec<_>>(),"pile":pile,"scores":s.scores,"board":s.board,"winner":s.winner,"actions":actions,"color":s.color,"bid":s.bid,"pending":s.pending,"seq":s.moves,"count":s.count,"melds":s.melds,"question":question,"explanation":explanation})
    }
}
static TABLE: Mutex<Option<Table>> = Mutex::new(None);
fn call(v: Value) -> Option<Value> {
    let mut lock = TABLE.lock().ok()?;
    if let Some(game) = v.get("game") {
        *lock = Some(
            Table::new(
                serde_json::from_value(game.clone()).ok()?,
                v["players"].as_u64()? as usize,
                v["seed"].as_u64()?,
            )
            .ok()?,
        )
    }
    let t = lock.as_mut()?;
    let p = v["player"].as_u64()? as usize;
    if p >= t.s.n() {
        return None;
    }
    if let Some(a) = v.get("action") {
        let action = serde_json::from_value(a.clone()).ok()?;
        let mut next = t.clone();
        next.s.elapsed_ms = v["elapsed"].as_u64().unwrap_or(0).min(15000) as u32;
        *t = next.apply_action(p, action).ok()?;
    }
    if let Some(level) = v.get("bot") {
        let l = serde_json::from_value(level.clone()).ok()?;
        let a = if v["strategy"] == 13 {
            t.solo_bot(l)
        } else {
            t.compute_bot_action(l)
        }?;
        t.s.elapsed_ms = t.delay_ms(l) as u32;
        *t = t.apply_action(t.s.turn, a).ok()?;
    }
    Some(t.view(p))
}
/// # Safety
/// Input must be a valid NUL-terminated JSON string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn majlis_call(input: *const c_char) -> *mut c_char {
    let raw = unsafe { CStr::from_ptr(input) }.to_bytes();
    let response = std::panic::catch_unwind(|| serde_json::from_slice(raw).ok().and_then(call))
        .ok()
        .flatten()
        .unwrap_or(json!({"error":"ILLEGAL_ACTION"}));
    CString::new(response.to_string()).unwrap().into_raw()
}
/// # Safety
/// Pointer must be returned by majlis_call and freed exactly once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn majlis_free(ptr: *mut c_char) {
    drop(unsafe { CString::from_raw(ptr) })
}
