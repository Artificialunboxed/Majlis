use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use ed25519_dalek::{Signature, SigningKey};
use futures_util::{SinkExt, StreamExt};
use reqwest::{Client, StatusCode};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{Message, client::IntoClientRequest},
};
use uuid::Uuid;
async fn login(base: &str) -> Value {
    let c = Client::new();
    let p = format!("+9665{:08}", Uuid::new_v4().as_u128() % 100000000);
    c.post(format!("{base}/auth/otp/request"))
        .json(&json!({"phoneE164":p,"lang":"ar"}))
        .send()
        .await
        .unwrap()
        .error_for_status()
        .unwrap();
    let verify = || {
        c.post(format!("{base}/auth/otp/verify"))
            .json(&json!({"phoneE164":p,"code":"123456"}))
            .send()
    };
    let v = verify()
        .await
        .unwrap()
        .error_for_status()
        .unwrap()
        .json()
        .await
        .unwrap();
    assert_eq!(verify().await.unwrap().status(), StatusCode::FORBIDDEN);
    v
}
#[tokio::test]
async fn privacy_and_entitlement() {
    assert_eq!(std::env::var("ENV").unwrap(), "dev");
    let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = l.local_addr().unwrap();
    let app = majlis::app().await;
    tokio::spawn(async move { axum::serve(l, app).await.unwrap() });
    for route in ["live", "ready"] {
        assert_eq!(
            reqwest::get(format!("http://{addr}/health/{route}"))
                .await
                .unwrap()
                .status(),
            StatusCode::NO_CONTENT
        );
    }
    let base = format!("http://{addr}/v1");
    let u = login(&base).await;
    let v = login(&base).await;
    let token = u["accessToken"].as_str().unwrap();
    let guest = v["accessToken"].as_str().unwrap();
    let c = Client::new();
    let post = |path: &str, t: &str| c.post(format!("{base}/{path}")).bearer_auth(t);
    let enqueue = |t: &str| {
        post("matchmaking/enqueue", t)
            .json(&json!({"gameId":"uno"}))
            .send()
    };
    assert_eq!(
        enqueue(token).await.unwrap().json::<Value>().await.unwrap()["queued"],
        true
    );
    let room = enqueue(guest)
        .await
        .unwrap()
        .error_for_status()
        .unwrap()
        .json::<Value>()
        .await
        .unwrap();
    let id = room["roomId"].as_str().unwrap();
    let denied = post(&format!("rooms/{id}/media-token"), token)
        .send()
        .await
        .unwrap();
    assert_eq!(denied.status(), 403);
    assert_eq!(denied.text().await.unwrap(), "MEDIA_DISABLED_FOR_MODE");
    for msg in [
        Message::text("hello"),
        Message::text(r#"{"type":"CHAT"}"#),
        Message::text(r#"{"type":"PLAYER_ACTION","seq":1,"payload":{"text":"hello"}}"#),
        Message::binary(b"hello".to_vec()),
    ] {
        let mut req = format!("ws://{addr}/v1/ws/rooms/{id}")
            .into_client_request()
            .unwrap();
        req.headers_mut()
            .insert("authorization", format!("Bearer {token}").parse().unwrap());
        let (mut ws, _) = connect_async(req).await.unwrap();
        assert!(
            ws.next()
                .await
                .unwrap()
                .unwrap()
                .to_text()
                .unwrap()
                .contains("STATE_SYNC")
        );
        ws.send(msg).await.unwrap();
        let Message::Close(Some(f)) = ws.next().await.unwrap().unwrap() else {
            panic!()
        };
        assert_eq!(u16::from(f.code), 4003);
        assert_eq!(f.reason, "4003_CHAT_DISABLED");
    }
    let private = post("rooms", token)
        .json(&json!({"mode":"private","gameId":"uno","maxPlayers":2}))
        .send()
        .await
        .unwrap()
        .error_for_status()
        .unwrap()
        .json::<Value>()
        .await
        .unwrap();
    let path = format!("rooms/{}/media-token", private["roomId"].as_str().unwrap());
    assert_eq!(post(&path, guest).send().await.unwrap().status(), 403);
    post(
        &format!("rooms/{}/join", private["roomCode"].as_str().unwrap()),
        guest,
    )
    .send()
    .await
    .unwrap()
    .error_for_status()
    .unwrap();
    let mut sockets = vec![];
    for (seat, bearer) in [token, guest].iter().enumerate() {
        let mut req = format!(
            "ws://{addr}/v1/ws/rooms/{}",
            private["roomId"].as_str().unwrap()
        )
        .into_client_request()
        .unwrap();
        req.headers_mut()
            .insert("authorization", format!("Bearer {bearer}").parse().unwrap());
        let (mut ws, _) = connect_async(req).await.unwrap();
        let state: Value =
            serde_json::from_str(ws.next().await.unwrap().unwrap().to_text().unwrap()).unwrap();
        assert_eq!(state["payload"]["player"], seat);
        assert_eq!(state["payload"]["hand"].as_array().unwrap().len(), 7);
        assert!(state["payload"].get("hands").is_none());
        assert!(state["payload"].get("stock").is_none());
        sockets.push(ws);
    }
    let draw = Message::text(json!({"type":"PLAYER_ACTION","seq":0,"payload":"Draw"}).to_string());
    sockets[0].send(draw.clone()).await.unwrap();
    for ws in &mut sockets {
        let event = tokio::time::timeout(std::time::Duration::from_secs(3), ws.next())
            .await
            .unwrap()
            .unwrap()
            .unwrap();
        let state: Value = serde_json::from_str(event.to_text().unwrap()).unwrap();
        assert_eq!(state["seq"], 1);
        assert_eq!(state["payload"]["counts"], json!([8, 7]));
    }
    sockets[1].send(draw).await.unwrap();
    let stale = sockets[1].next().await.unwrap().unwrap();
    assert!(stale.to_text().unwrap().contains("ILLEGAL_ACTION"));
    let jwt = post(&path, guest)
        .send()
        .await
        .unwrap()
        .error_for_status()
        .unwrap()
        .json::<Value>()
        .await
        .unwrap();
    let claims = jsonwebtoken::decode::<Value>(
        jwt["token"].as_str().unwrap(),
        &jsonwebtoken::DecodingKey::from_secret(
            std::env::var("LIVEKIT_API_SECRET").unwrap().as_bytes(),
        ),
        &Default::default(),
    )
    .unwrap()
    .claims;
    assert_eq!(claims["video"]["canPublishData"], false);
    assert_eq!(claims["video"]["room"], private["roomId"]);
    assert_eq!(
        post("billing/host-pass", token)
            .send()
            .await
            .unwrap()
            .status(),
        403
    );
    let db = sqlx::PgPool::connect(&std::env::var("DATABASE_URL").unwrap())
        .await
        .unwrap();
    let uid: Uuid = u["user"]["id"].as_str().unwrap().parse().unwrap();
    sqlx::query("INSERT INTO subscriptions(user_id,platform,product_id,status,expires_at,original_tx_id) VALUES($1,'ios','majlis_host_monthly','active',now()+interval '30 days',$2)").bind(uid).bind(uid.to_string()).execute(&db).await.unwrap();
    let cert = post("billing/host-pass", token)
        .send()
        .await
        .unwrap()
        .error_for_status()
        .unwrap()
        .json::<Value>()
        .await
        .unwrap();
    let decode = |k: &str| URL_SAFE_NO_PAD.decode(cert[k].as_str().unwrap()).unwrap();
    let key = SigningKey::from_bytes(&Sha256::digest(std::env::var("HOST_SEED").unwrap()).into());
    key.verifying_key()
        .verify_strict(
            &decode("payload"),
            &Signature::from_slice(&decode("signature")).unwrap(),
        )
        .unwrap();
    let payload: Value = serde_json::from_slice(&decode("payload")).unwrap();
    assert_eq!(
        payload["expiresAt"].as_u64().unwrap() - payload["issuedAt"].as_u64().unwrap(),
        604800
    );
    sqlx::query("DELETE FROM subscriptions WHERE user_id=$1")
        .bind(uid)
        .execute(&db)
        .await
        .unwrap();
}
