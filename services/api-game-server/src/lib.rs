mod billing;
use axum::{
    Json, Router,
    extract::{
        Path, State, WebSocketUpgrade,
        ws::{CloseFrame, Message},
    },
    http::{HeaderMap, StatusCode as S},
    response::IntoResponse,
    routing::{get, post},
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD as B64};
use ed25519_dalek::{Signer, SigningKey};
use redis::AsyncCommands;
use serde::{Deserialize, Serialize};
use serde_json::{Value as V, json};
use sha2::{Digest, Sha256};
use std::{
    env::var,
    time::{SystemTime, UNIX_EPOCH},
};
use uuid::Uuid;
mod auth;
mod rooms;
use auth::*;
use rooms::*;
type Error = (S, &'static str);
type Reply = Result<Json<V>, Error>;
const DB: Error = (S::SERVICE_UNAVAILABLE, "SERVICE_UNAVAILABLE");
const DENY: Error = (S::FORBIDDEN, "FORBIDDEN");
const BAD: Error = (S::BAD_REQUEST, "INVALID_REQUEST");
fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_secs()
}
fn secret(k: &str) -> String {
    var(k)
        .ok()
        .filter(|s| s.len() >= 32)
        .unwrap_or_else(|| panic!("missing or weak {k}"))
}
#[derive(Clone)]
struct App {
    db: sqlx::PgPool,
    r: redis::aio::MultiplexedConnection,
    http: reqwest::Client,
    dev: bool,
}
pub async fn app() -> Router {
    for k in [
        "SESSION_KEY",
        "PHONE_SALT",
        "LIVEKIT_API_KEY",
        "LIVEKIT_API_SECRET",
        "HOST_SEED",
    ] {
        secret(k);
    }
    let db = sqlx::PgPool::connect(&var("DATABASE_URL").unwrap())
        .await
        .unwrap();
    sqlx::migrate!().run(&db).await.unwrap();
    let r = redis::Client::open(var("REDIS_URL").unwrap())
        .unwrap()
        .get_multiplexed_async_connection()
        .await
        .unwrap();
    let http = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(10))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .unwrap();
    Router::new()
        .route("/health/live", get(|| async { S::NO_CONTENT }))
        .route("/health/ready", get(ready))
        .route("/v1/profile", axum::routing::patch(profile))
        .route("/v1/packs/manifest", get(manifest))
        .route("/v1/auth/otp/request", post(request))
        .route("/v1/auth/otp/verify", post(verify))
        .route("/v1/auth/refresh", post(refresh))
        .route("/v1/contacts/sync", post(sync))
        .route("/v1/rooms", post(create))
        .route("/v1/rooms/{id}", get(read).patch(update).delete(close))
        .route("/v1/rooms/{code}/join", post(join))
        .route("/v1/matchmaking/enqueue", post(queue))
        .route("/v1/rooms/{id}/media-token", post(media))
        .route("/v1/billing/verify", post(billing::verify_store))
        .route("/v1/billing/host-pass", post(pass))
        .route("/v1/ws/rooms/{id}", get(ws))
        .layer(axum::extract::DefaultBodyLimit::max(256 * 1024))
        .with_state(App {
            db,
            r,
            http,
            dev: var("ENV").as_deref() == Ok("dev"),
        })
}
async fn pass(State(a): State<App>, h: HeaderMap) -> Reply {
    let uid = user(&a, &h).await?;
    let remaining:Option<i64>=sqlx::query_scalar("SELECT floor(extract(epoch from max(expires_at)-now()))::bigint FROM subscriptions WHERE status='active' AND user_id=$1 AND product_id IN ('majlis_host_monthly','majlis_host_yearly')").bind(uid).fetch_one(&a.db).await.map_err(|_|DB)?;
    let ttl = remaining.filter(|n| *n > 0).ok_or(DENY)?.min(604800) as u64;
    let t = now();
    let payload =
        serde_json::to_vec(&json!({"userId":uid,"tier":"host","issuedAt":t,"expiresAt":t+ttl}))
            .map_err(|_| DB)?;
    let key = SigningKey::from_bytes(&Sha256::digest(secret("HOST_SEED")).into());
    Ok(Json(
        json!({"payload":B64.encode(&payload),"signature":B64.encode(key.sign(&payload).to_bytes())}),
    ))
}
async fn manifest() -> Reply {
    let data = tokio::fs::read(var("MANIFEST").unwrap_or_else(|_| "dist/manifest.json".into()))
        .await
        .map_err(|_| DB)?;
    Ok(Json(serde_json::from_slice(&data).map_err(|_| DB)?))
}
#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Profile {
    display_name: String,
    avatar_id: String,
}
async fn profile(State(a): State<App>, h: HeaderMap, Json(p): Json<Profile>) -> Reply {
    let uid = user(&a, &h).await?;
    if p.display_name.chars().count() > 28
        || p.display_name.chars().any(char::is_control)
        || !(0..12).any(|i| p.avatar_id == format!("portrait_{i}"))
    {
        return Err(BAD);
    }
    sqlx::query("UPDATE users SET display_name=$2,avatar_id=$3 WHERE id=$1")
        .bind(uid)
        .bind(p.display_name)
        .bind(p.avatar_id)
        .execute(&a.db)
        .await
        .map_err(|_| DB)?;
    Ok(Json(json!({"id":uid})))
}

async fn ready(State(mut app): State<App>) -> S {
    let checks = async {
        sqlx::query("SELECT 1").execute(&app.db).await.ok()?;
        let pong: String = redis::cmd("PING").query_async(&mut app.r).await.ok()?;
        (pong == "PONG").then_some(())
    };
    match tokio::time::timeout(std::time::Duration::from_secs(2), checks).await {
        Ok(Some(())) => S::NO_CONTENT,
        _ => S::SERVICE_UNAVAILABLE,
    }
}
