use super::*;
use hmac::{Hmac, Mac};
fn digest(value: &str) -> String {
    let mut mac = Hmac::<Sha256>::new_from_slice(secret("SESSION_KEY").as_bytes()).unwrap();
    mac.update(value.as_bytes());
    B64.encode(mac.finalize().into_bytes())
}
pub(super) async fn user(a: &App, h: &HeaderMap) -> Result<Uuid, Error> {
    let token = h
        .get("authorization")
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
        .ok_or(DENY)?;
    let id: Option<String> =
        a.r.clone()
            .get(format!("access:{}", digest(token)))
            .await
            .map_err(|_| DB)?;
    id.ok_or(DENY)?.parse().map_err(|_| DENY)
}
async fn issue(a: &App, id: Uuid) -> Reply {
    let profile:V=sqlx::query_scalar("SELECT json_build_object('id',id,'displayName',display_name,'avatarId',avatar_id,'lang',preferred_lang) FROM users WHERE id=$1").bind(id).fetch_one(&a.db).await.map_err(|_|DB)?;
    let access = Uuid::new_v4().to_string();
    let refresh = Uuid::new_v4().to_string();
    redis::pipe()
        .atomic()
        .set_ex(format!("access:{}", digest(&access)), id.to_string(), 900)
        .ignore()
        .set_ex(
            format!("refresh:{}", digest(&refresh)),
            id.to_string(),
            2592000,
        )
        .ignore()
        .query_async::<()>(&mut a.r.clone())
        .await
        .map_err(|_| DB)?;
    Ok(Json(
        json!({"accessToken":access,"refreshToken":refresh,"user":profile,"phoneSalt":secret("PHONE_SALT")}),
    ))
}
pub(super) async fn refresh(State(mut a): State<App>, Json(v): Json<V>) -> Reply {
    let token = v["refreshToken"].as_str().ok_or(BAD)?;
    let uid: Option<String> =
        a.r.get_del(format!("refresh:{}", digest(token)))
            .await
            .map_err(|_| DB)?;
    issue(&a, uid.ok_or(DENY)?.parse().map_err(|_| DENY)?).await
}
#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(super) struct Phone {
    phone_e164: String,
    lang: Option<String>,
    code: Option<String>,
}
fn check(p: &str) -> Result<String, Error> {
    if !(9..=16).contains(&p.len())
        || !p.starts_with('+')
        || p.starts_with("+0")
        || !p[1..].bytes().all(|c| c.is_ascii_digit())
    {
        return Err(BAD);
    }
    Ok(format!("{:x}", Sha256::digest(secret("PHONE_SALT") + p)))
}
pub(super) async fn limit(a: &App, key: String, max: u32) -> Result<(), Error> {
    let n:u32=redis::Script::new("local n=redis.call('INCR',KEYS[1]); if n==1 then redis.call('EXPIRE',KEYS[1],600) end; return n").key(key).invoke_async(&mut a.r.clone()).await.map_err(|_|DB)?;
    if n > max {
        Err((S::TOO_MANY_REQUESTS, "RATE_LIMITED"))
    } else {
        Ok(())
    }
}
fn cfg(k: &str) -> Result<String, Error> {
    var(k).ok().filter(|s| !s.is_empty()).ok_or(DB)
}
async fn twilio(a: &App, p: &str, code: Option<&str>) -> Result<bool, Error> {
    let (path, fields) = match code {
        Some(c) => ("VerificationCheck", [("To", p), ("Code", c)]),
        None => ("Verifications", [("To", p), ("Channel", "sms")]),
    };
    let res = a
        .http
        .post(format!(
            "https://verify.twilio.com/v2/Services/{}/{}",
            cfg("TWILIO_SERVICE")?,
            path
        ))
        .basic_auth(cfg("TWILIO_SID")?, Some(cfg("TWILIO_TOKEN")?))
        .form(&fields)
        .send()
        .await
        .map_err(|_| DB)?;
    if res.status().as_u16() == 404 && code.is_some() {
        return Ok(false);
    }
    let body: V = res
        .error_for_status()
        .map_err(|_| DB)?
        .json()
        .await
        .map_err(|_| DB)?;
    Ok(body["status"]
        == if code.is_some() {
            "approved"
        } else {
            "pending"
        })
}
async fn unifonic(a: &App, p: &str, code: &str, lang: &str) -> Result<(), Error> {
    let msg = if lang == "ar" {
        format!("رمز دخول مجلس {code}")
    } else {
        format!("Majlis verification code {code}")
    };
    let v: V = a
        .http
        .post("https://el.cloud.unifonic.com/rest/SMS/messages")
        .form(&[
            ("AppSid", cfg("UNIFONIC_SID")?),
            ("SenderID", cfg("UNIFONIC_SENDER")?),
            ("Recipient", p[1..].to_owned()),
            ("Body", msg),
        ])
        .send()
        .await
        .map_err(|_| DB)?
        .error_for_status()
        .map_err(|_| DB)?
        .json()
        .await
        .map_err(|_| DB)?;
    if v["success"] == true || v["success"] == "true" {
        Ok(())
    } else {
        Err(DB)
    }
}
pub(super) async fn request(State(mut a): State<App>, Json(p): Json<Phone>) -> Reply {
    let hash = check(&p.phone_e164)?;
    let lang = p.lang.as_deref().unwrap_or("ar");
    if !matches!(lang, "ar" | "en") {
        return Err(BAD);
    }
    limit(&a, format!("send:{hash}"), 3).await?;
    let key = if a.dev {
        digest("123456")
    } else {
        let code = format!("{:06}", Uuid::new_v4().as_u128() % 1000000);
        if unifonic(&a, &p.phone_e164, &code, lang).await.is_ok() {
            digest(&code)
        } else if twilio(&a, &p.phone_e164, None).await? {
            "twilio".into()
        } else {
            return Err(DB);
        }
    };
    a.r.set_ex::<_, _, ()>(
        format!("otp:{}:{hash}", a.dev),
        format!("{lang}:{key}"),
        300,
    )
    .await
    .map_err(|_| DB)?;
    Ok(Json(json!({"expiresIn":300})))
}
pub(super) async fn verify(State(mut a): State<App>, Json(p): Json<Phone>) -> Reply {
    let hash = check(&p.phone_e164)?;
    let code = p.code.ok_or(BAD)?;
    if code.len() != 6 || !code.bytes().all(|b| b.is_ascii_digit()) {
        return Err(BAD);
    }
    limit(&a, format!("verify:{hash}"), 8).await?;
    let k = format!("otp:{}:{hash}", a.dev);
    let stored: Option<String> = a.r.get(&k).await.map_err(|_| DB)?;
    let value = stored.ok_or(DENY)?;
    let (lang, expected) = value.split_once(':').ok_or(DB)?;
    let valid = if expected == "twilio" {
        twilio(&a, &p.phone_e164, Some(&code)).await?
    } else {
        digest(&code) == expected
    };
    if !valid {
        return Err(DENY);
    }
    let consumed:bool=redis::Script::new("if redis.call('GET',KEYS[1])==ARGV[1] then return redis.call('DEL',KEYS[1]) else return 0 end").key(k).arg(&value).invoke_async(&mut a.r).await.map_err(|_|DB)?;
    if !consumed {
        return Err(DENY);
    }
    let id=sqlx::query_scalar("INSERT INTO users(phone_e164,phone_hash,preferred_lang) VALUES ($1,$2,$3) ON CONFLICT(phone_e164) DO UPDATE SET preferred_lang=excluded.preferred_lang,phone_hash=excluded.phone_hash RETURNING id").bind(p.phone_e164).bind(hash).bind(lang).fetch_one(&a.db).await.map_err(|_|DB)?;
    issue(&a, id).await
}
#[derive(Deserialize)]
pub(super) struct Contacts {
    #[serde(rename = "phoneHashes")]
    hashes: Vec<String>,
}
pub(super) async fn sync(State(a): State<App>, h: HeaderMap, Json(c): Json<Contacts>) -> Reply {
    let uid = user(&a, &h).await?;
    if c.hashes.len() > 500
        || c.hashes
            .iter()
            .any(|x| x.len() != 64 || !x.bytes().all(|b| b.is_ascii_hexdigit()))
    {
        return Err(BAD);
    }
    limit(&a, format!("contacts:{uid}"), 5).await?;
    let rows:Vec<V>=sqlx::query_scalar("SELECT json_build_object('id',id,'avatarId',avatar_id,'displayName',display_name,'phoneHash',phone_hash) FROM users WHERE phone_hash=ANY($1) AND id<>$2").bind(c.hashes).bind(uid).fetch_all(&a.db).await.map_err(|_|DB)?;
    Ok(Json(json!(rows)))
}
