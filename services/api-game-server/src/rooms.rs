use super::*;
#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(super) struct Config {
    game_id: String,
    mode: String,
    max_players: i32,
    bot_difficulty: Option<String>,
    #[serde(default)]
    allow_open_mic: bool,
}
fn bounds(game: &str) -> Result<(i32, i32), Error> {
    Ok(match game {
        "uno" => (2, 8),
        "bluff" | "donkey" => (3, 8),
        "baloot" | "tarneeb" | "jackaroo" => (4, 4),
        "rummy" | "sequence" | "ludo" => (2, 4),
        "snakes_ladders" => (2, 6),
        "trivia_g5" => (1, 8),
        _ => return Err(BAD),
    })
}
async fn insert(
    tx: &mut sqlx::PgConnection,
    uid: Uuid,
    c: &Config,
) -> Result<(Uuid, String), Error> {
    let code = Uuid::new_v4().simple().to_string()[..8].to_uppercase();
    let id:Uuid=sqlx::query_scalar("INSERT INTO rooms(code,host_user_id,game_id,mode,config_json) VALUES($1,$2,$3,$4,$5) RETURNING id").bind(&code).bind(uid).bind(&c.game_id).bind(&c.mode).bind(json!(c)).fetch_one(&mut *tx).await.map_err(|_|DB)?;
    seat(tx, id, uid, 0).await?;
    Ok((id, code))
}
async fn seat(tx: &mut sqlx::PgConnection, id: Uuid, uid: Uuid, n: i32) -> Result<(), Error> {
    sqlx::query("INSERT INTO seats VALUES($1,$2,$3)")
        .bind(id)
        .bind(uid)
        .bind(n)
        .execute(tx)
        .await
        .map_err(|_| DB)?;
    Ok(())
}
pub(super) async fn create(State(a): State<App>, h: HeaderMap, Json(c): Json<Config>) -> Reply {
    let uid = user(&a, &h).await?;
    let (min, max) = bounds(&c.game_id)?;
    if !matches!(c.mode.as_str(), "private" | "bot")
        || !(min..=max).contains(&c.max_players)
        || c.allow_open_mic && c.mode != "private"
        || !matches!(
            c.bot_difficulty.as_deref(),
            None | Some("easy" | "medium" | "hard")
        )
    {
        return Err(BAD);
    }
    let mut tx = a.db.begin().await.map_err(|_| DB)?;
    let (id, code) = insert(&mut tx, uid, &c).await?;
    tx.commit().await.map_err(|_| DB)?;
    Ok(Json(
        json!({"roomId":id,"roomCode":code,"deepLink":format!("majlis://join?code={code}")}),
    ))
}
pub(super) async fn join(State(a): State<App>, h: HeaderMap, Path(code): Path<String>) -> Reply {
    let uid = user(&a, &h).await?;
    limit_join(&a, uid).await?;
    let mut tx = a.db.begin().await.map_err(|_| DB)?;
    let (id,max):(Uuid,i32)=sqlx::query_as("SELECT id,(config_json->>'maxPlayers')::int FROM rooms WHERE code=$1 AND mode='private' AND status='open' FOR UPDATE").bind(code).fetch_optional(&mut *tx).await.map_err(|_|DB)?.ok_or(DENY)?;
    let seats: Vec<Uuid> =
        sqlx::query_scalar("SELECT user_id FROM seats WHERE room_id=$1 ORDER BY seat")
            .bind(id)
            .fetch_all(&mut *tx)
            .await
            .map_err(|_| DB)?;
    let n = seats.iter().position(|u| *u == uid).unwrap_or(seats.len()) as i32;
    if n >= max {
        return Err((S::CONFLICT, "ROOM_FULL"));
    }
    if n == seats.len() as i32 {
        seat(&mut tx, id, uid, n).await?
    }
    tx.commit().await.map_err(|_| DB)?;
    Ok(Json(json!({"roomId":id,"seat":n})))
}
async fn limit_join(a: &App, uid: Uuid) -> Result<(), Error> {
    auth::limit(a, format!("join:{uid}"), 40).await
}
async fn member(a: &App, h: &HeaderMap, id: Uuid) -> Result<(Uuid, String), Error> {
    let uid = user(a, h).await?;
    let mode=sqlx::query_scalar("SELECT mode FROM rooms JOIN seats ON rooms.id=room_id WHERE room_id=$1 AND user_id=$2 AND status='open'").bind(id).bind(uid).fetch_optional(&a.db).await.map_err(|_|DB)?.ok_or(DENY)?;
    Ok((uid, mode))
}
pub(super) async fn read(State(a): State<App>, h: HeaderMap, Path(id): Path<Uuid>) -> Reply {
    member(&a, &h, id).await?;
    let v:V=sqlx::query_scalar("SELECT config_json || jsonb_build_object('roomId',id,'host',host_user_id,'seats',(SELECT json_agg(user_id ORDER BY seat) FROM seats WHERE room_id=$1)) FROM rooms WHERE id=$1").bind(id).fetch_one(&a.db).await.map_err(|_|DB)?;
    Ok(Json(v))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Edit {
    #[serde(rename = "allowOpenMic")]
    allow: bool,
}
pub(super) async fn update(
    State(a): State<App>,
    h: HeaderMap,
    Path(id): Path<Uuid>,
    Json(e): Json<Edit>,
) -> Reply {
    let uid = user(&a, &h).await?;
    let v=sqlx::query_scalar("UPDATE rooms SET config_json=jsonb_set(config_json,'{allowOpenMic}',to_jsonb($3::bool)) WHERE id=$1 AND host_user_id=$2 AND status='open' AND mode='private' RETURNING config_json").bind(id).bind(uid).bind(e.allow).fetch_optional(&a.db).await.map_err(|_|DB)?.ok_or(DENY)?;
    Ok(Json(v))
}
pub(super) async fn close(State(a): State<App>, h: HeaderMap, Path(id): Path<Uuid>) -> Reply {
    let uid = user(&a, &h).await?;
    if sqlx::query(
        "UPDATE rooms SET status='closed' WHERE id=$1 AND host_user_id=$2 AND status='open'",
    )
    .bind(id)
    .bind(uid)
    .execute(&a.db)
    .await
    .map_err(|_| DB)?
    .rows_affected()
        == 0
    {
        return Err(DENY);
    }
    Ok(Json(json!({"status":"closed"})))
}
pub(super) async fn queue(State(mut a): State<App>, h: HeaderMap, Json(v): Json<V>) -> Reply {
    let uid = user(&a, &h).await?;
    let game = v["gameId"].as_str().ok_or(BAD)?;
    let size = bounds(game)?.0.max(2);
    let key = format!("queue:{game}");
    let mut tx = a.db.begin().await.map_err(|_| DB)?;
    sqlx::query("SELECT pg_advisory_xact_lock(hashtext($1))")
        .bind(&key)
        .execute(&mut *tx)
        .await
        .map_err(|_| DB)?;
    let existing:Option<Uuid>=sqlx::query_scalar("SELECT room_id FROM seats JOIN rooms ON room_id=id WHERE user_id=$1 AND mode='random' AND status='open' AND game_id=$2 AND (snapshot->'s'->>'winner') IS NULL AND moved_at>now()-interval '30 minutes'").bind(uid).bind(game).fetch_optional(&mut *tx).await.map_err(|_|DB)?;
    if let Some(id) = existing {
        return Ok(Json(json!({"roomId":id})));
    }
    let t = now();
    let (waiting,): (Vec<String>,) = redis::pipe()
        .atomic()
        .cmd("ZREMRANGEBYSCORE")
        .arg(&key)
        .arg(0)
        .arg(t - 90)
        .ignore()
        .cmd("ZADD")
        .arg(&key)
        .arg("NX")
        .arg(t)
        .arg(uid.to_string())
        .ignore()
        .expire(&key, 100)
        .ignore()
        .zrange(&key, 0, (size - 1) as isize)
        .query_async(&mut a.r)
        .await
        .map_err(|_| DB)?;
    if waiting.len() < size as usize {
        return Ok(Json(json!({"queued":true})));
    }
    let ids: Vec<Uuid> = waiting
        .iter()
        .map(|s| s.parse().map_err(|_| DB))
        .collect::<Result<_, _>>()?;
    a.r.zrem::<_, _, ()>(&key, &waiting).await.map_err(|_| DB)?;
    let (id, _) = insert(
        &mut tx,
        ids[0],
        &Config {
            game_id: game.into(),
            mode: "random".into(),
            max_players: size,
            bot_difficulty: None,
            allow_open_mic: false,
        },
    )
    .await?;
    for (i, u) in ids.iter().enumerate().skip(1) {
        seat(&mut tx, id, *u, i as i32).await?
    }
    tx.commit().await.map_err(|_| DB)?;
    Ok(Json(json!({"roomId":id})))
}
pub(super) async fn media(State(a): State<App>, h: HeaderMap, Path(id): Path<Uuid>) -> Reply {
    let (uid, mode) = member(&a, &h, id).await?;
    if mode != "private" {
        return Err((S::FORBIDDEN, "MEDIA_DISABLED_FOR_MODE"));
    }
    let t = now();
    let claims = json!({"iss":secret("LIVEKIT_API_KEY"),"sub":uid,"iat":t,"nbf":t,"exp":t+120,"video":{"roomJoin":true,"room":id,"canPublish":true,"canSubscribe":true,"canPublishData":false,"canPublishSources":["camera","microphone"]}});
    let token = jsonwebtoken::encode(
        &Default::default(),
        &claims,
        &jsonwebtoken::EncodingKey::from_secret(secret("LIVEKIT_API_SECRET").as_bytes()),
    )
    .map_err(|_| DB)?;
    Ok(Json(json!({"token":token})))
}
use majlis_engine::{Action, GameEngine, Table};
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Envelope {
    #[serde(rename = "type")]
    kind: String,
    seq: usize,
    payload: Action,
}
async fn snapshot(
    a: &App,
    id: Uuid,
    seat: usize,
    action: Option<Envelope>,
    seen: Option<usize>,
) -> Result<Option<V>, Error> {
    let row:Option<(V,Option<V>,i64,i32,i64)>=sqlx::query_as("SELECT config_json,snapshot,revision,least(15000,extract(epoch from now()-moved_at)*1000)::int,(SELECT count(*) FROM seats WHERE room_id=$1) FROM rooms WHERE id=$1 AND status='open'").bind(id).fetch_optional(&a.db).await.map_err(|_|DB)?;
    let (cfg, state, rev, elapsed, occupied) = row.ok_or(DENY)?;
    let allow_bots = cfg["mode"] == "bot" || cfg["botDifficulty"].is_string();
    let timeout = cfg["gameId"] == "trivia_g5" && elapsed >= 15000;
    let poll_bot = allow_bots && occupied < cfg["maxPlayers"].as_i64().ok_or(DB)? && elapsed >= 600;
    if !poll_bot && !timeout && action.is_none() && seen == Some(rev as usize) {
        return Ok(None);
    }
    let mut table: Table = if let Some(s) = state {
        serde_json::from_value(s).map_err(|_| DB)?
    } else {
        let t = Table::new(
            serde_json::from_value(cfg["gameId"].clone()).map_err(|_| DB)?,
            cfg["maxPlayers"].as_u64().ok_or(DB)? as usize,
            Uuid::new_v4().as_u128() as u64,
        )
        .map_err(|_| DB)?;
        if sqlx::query(
            "UPDATE rooms SET snapshot=$2,moved_at=now() WHERE id=$1 AND snapshot IS NULL",
        )
        .bind(id)
        .bind(json!(t))
        .execute(&a.db)
        .await
        .map_err(|_| DB)?
        .rows_affected()
            == 0
        {
            let v: V = sqlx::query_scalar("SELECT snapshot FROM rooms WHERE id=$1")
                .bind(id)
                .fetch_one(&a.db)
                .await
                .map_err(|_| DB)?;
            serde_json::from_value(v).map_err(|_| DB)?
        } else {
            t
        }
    };
    let level = match cfg["botDifficulty"].as_str() {
        Some("hard") => majlis_engine::Level::Hard,
        Some("easy") => majlis_engine::Level::Easy,
        _ => majlis_engine::Level::Medium,
    };
    let vacant = table.s.turn >= occupied as usize;
    let play = if let Some(e) = action {
        if table.s.moves != e.seq {
            return Err(BAD);
        }
        Some((seat, e.payload, false))
    } else if table.s.winner.is_none()
        && vacant
        && poll_bot
        && elapsed as usize >= table.delay_ms(level)
    {
        table
            .compute_bot_action(level)
            .map(|a| (table.s.turn, a, true))
    } else if table.s.winner.is_none() && timeout {
        Some((table.s.turn, Action::Answer(0), false))
    } else {
        None
    };
    if let Some((actor, action, bot)) = play {
        table.s.elapsed_ms = elapsed.max(0) as u32;
        table = table.apply_action(actor, action).map_err(|_| BAD)?;
        let mut tx = a.db.begin().await.map_err(|_| DB)?;
        let locked: Option<i64> = sqlx::query_scalar(
            "SELECT revision FROM rooms WHERE id=$1 AND status='open' FOR UPDATE",
        )
        .bind(id)
        .fetch_optional(&mut *tx)
        .await
        .map_err(|_| DB)?;
        if locked != Some(rev) {
            return Err(BAD);
        }
        if bot {
            let occupied: bool = sqlx::query_scalar(
                "SELECT EXISTS(SELECT 1 FROM seats WHERE room_id=$1 AND seat=$2)",
            )
            .bind(id)
            .bind(actor as i32)
            .fetch_one(&mut *tx)
            .await
            .map_err(|_| DB)?;
            if occupied {
                return Err(BAD);
            }
        }
        sqlx::query("UPDATE rooms SET snapshot=$2,revision=revision+1,moved_at=now() WHERE id=$1")
            .bind(id)
            .bind(json!(table))
            .execute(&mut *tx)
            .await
            .map_err(|_| DB)?;
        if let Some(winner) = table.s.winner {
            sqlx::query("INSERT INTO match_history(room_id,game_id,mode,results_json) SELECT id,game_id,mode,$2 FROM rooms WHERE id=$1").bind(id).bind(json!({"winner":winner,"scores":table.s.scores})).execute(&mut *tx).await.map_err(|_|DB)?;
        }
        tx.commit().await.map_err(|_| DB)?;
    } else if seen == Some(table.s.moves) {
        return Ok(None);
    }
    Ok(Some(
        json!({"type":"STATE_SYNC","seq":table.s.moves,"payload":table.view(seat)}),
    ))
}
pub(super) async fn ws(
    State(a): State<App>,
    h: HeaderMap,
    Path(id): Path<Uuid>,
    upgrade: WebSocketUpgrade,
) -> Result<impl IntoResponse, Error> {
    let (uid, _) = member(&a, &h, id).await?;
    let seat: i32 = sqlx::query_scalar("SELECT seat FROM seats WHERE room_id=$1 AND user_id=$2")
        .bind(id)
        .bind(uid)
        .fetch_one(&a.db)
        .await
        .map_err(|_| DB)?;
    Ok(upgrade.max_message_size(8192).on_upgrade(move|mut socket|async move{
 let mut tick=tokio::time::interval(std::time::Duration::from_millis(200));
 let mut seen=None;
 loop{
 let action=tokio::select!{
 _=tick.tick()=>None,
 incoming=socket.recv()=> {
 let Some(Ok(frame))=incoming else{break};
 let parsed=match frame{Message::Close(_)=>break,Message::Ping(_)|Message::Pong(_)=>continue,Message::Text(t)=>serde_json::from_str::<Envelope>(&t).ok(),_=>None};
 if let Some(e)=parsed.filter(|e|e.kind=="PLAYER_ACTION"){Some(e)}else{
 let _=socket.send(Message::Close(Some(CloseFrame{code:4003,reason:"4003_CHAT_DISABLED".into()}))).await;break
 }
 }};
 let v=match snapshot(&a,id,seat as usize,action,seen).await{
 Ok(Some(v))=>{seen=v["seq"].as_u64().map(|x|x as usize);v},
 Ok(None)=>continue,Err(BAD)=>{seen=None;json!({"type":"ERROR","seq":0,"payload":{"code":"ILLEGAL_ACTION"}})},Err(_)=>break};
 if socket.send(Message::Text(v.to_string().into())).await.is_err(){break}
 }
 }))
}
