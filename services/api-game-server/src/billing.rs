use super::*;
#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(super) struct Receipt {
    platform: String,
    product_id: String,
    proof: String,
}
struct Verified {
    tx: String,
    expiry: String,
}
fn config(name: &str) -> Result<String, Error> {
    var(name).ok().filter(|v| !v.is_empty()).ok_or(DB)
}
async fn fetch(a: &App, url: String, key: &str) -> Result<V, Error> {
    let response = a
        .http
        .get(url)
        .bearer_auth(config(key)?)
        .send()
        .await
        .map_err(|_| DB)?;
    if response.status().as_u16() == 404 {
        return Err(DENY);
    }
    response
        .error_for_status()
        .map_err(|_| DB)?
        .json()
        .await
        .map_err(|_| DB)
}
fn google(data: &V, r: &Receipt, uid: Uuid) -> Result<Verified, Error> {
    if data["externalAccountIdentifiers"]["obfuscatedExternalAccountId"] != uid.to_string()
        || data["subscriptionState"] != "SUBSCRIPTION_STATE_ACTIVE"
    {
        return Err(DENY);
    }
    let item = data["lineItems"]
        .as_array()
        .ok_or(DENY)?
        .iter()
        .find(|i| i["productId"] == r.product_id)
        .ok_or(DENY)?;
    Ok(Verified {
        tx: format!("google:{:x}", Sha256::digest(&r.proof)),
        expiry: item["expiryTime"].as_str().ok_or(DENY)?.to_owned(),
    })
}
// Accept transaction data only from Apple's authenticated HTTPS status API.
// A client-supplied signed transaction is never used as evidence of payment.
fn apple(data: &V, r: &Receipt, uid: Uuid, bundle: &str) -> Result<Verified, Error> {
    if data["bundleId"] != bundle || data["environment"] != "Production" {
        return Err(DENY);
    }
    for group in data["data"].as_array().ok_or(DENY)? {
        for entry in group["lastTransactions"].as_array().ok_or(DENY)? {
            if entry["status"] != 1 {
                continue;
            }
            let encoded = entry["signedTransactionInfo"]
                .as_str()
                .and_then(|v| v.split('.').nth(1))
                .ok_or(DENY)?;
            let transaction: V = serde_json::from_slice(&B64.decode(encoded).map_err(|_| DENY)?)
                .map_err(|_| DENY)?;
            if transaction["bundleId"] != bundle
                || transaction["productId"] != r.product_id
                || transaction["appAccountToken"]
                    .as_str()
                    .and_then(|v| v.parse::<Uuid>().ok())
                    != Some(uid)
                || !transaction["revocationDate"].is_null()
            {
                continue;
            }
            let original = transaction["originalTransactionId"].as_str().ok_or(DENY)?;
            let ms = transaction["expiresDate"].as_i64().ok_or(DENY)?;
            return Ok(Verified {
                tx: format!("apple:{original}"),
                expiry: ms.to_string(),
            });
        }
    }
    Err(DENY)
}
pub(super) async fn verify_store(
    State(a): State<App>,
    h: HeaderMap,
    Json(r): Json<Receipt>,
) -> Reply {
    let uid = user(&a, &h).await?;
    auth::limit(&a, format!("purchase:{uid}"), 30).await?;
    if !matches!(
        r.product_id.as_str(),
        "majlis_host_monthly" | "majlis_host_yearly"
    ) || r.proof.is_empty()
        || r.proof.len() > 4096
    {
        return Err(BAD);
    }
    let verified = match r.platform.as_str() {
        "android"
            if r.proof
                .bytes()
                .all(|x| x.is_ascii_alphanumeric() || b"_-.~".contains(&x))
                && !r.proof.starts_with('.') =>
        {
            let pkg = config("GOOGLE_PACKAGE")?;
            let data=fetch(&a,format!("https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{pkg}/purchases/subscriptionsv2/tokens/{}",r.proof),"GOOGLE_PUBLISHER_TOKEN").await?;
            google(&data, &r, uid)?
        }
        "ios" if r.proof.bytes().all(|x| x.is_ascii_digit()) => {
            let data = fetch(
                &a,
                format!(
                    "https://api.storekit.itunes.apple.com/inApps/v1/subscriptions/{}",
                    r.proof
                ),
                "APPLE_STORE_TOKEN",
            )
            .await?;
            apple(&data, &r, uid, &config("APPLE_BUNDLE")?)?
        }
        _ => return Err(BAD),
    };
    let result=sqlx::query("INSERT INTO subscriptions(user_id,platform,product_id,status,expires_at,original_tx_id)
 SELECT $1,$2,$3,'active',expiry,$5 FROM (SELECT CASE WHEN $2='ios' THEN to_timestamp($4::text::double precision/1000) ELSE $4::text::timestamptz END expiry) t WHERE expiry>now()
 ON CONFLICT(original_tx_id) DO UPDATE SET expires_at=excluded.expires_at,product_id=excluded.product_id,status='active' WHERE subscriptions.user_id=excluded.user_id")
 .bind(uid).bind(&r.platform).bind(&r.product_id).bind(verified.expiry).bind(verified.tx).execute(&a.db).await.map_err(|_|DB)?;
    if result.rows_affected() != 1 {
        return Err(DENY);
    }
    Ok(Json(json!({"verified":true})))
}
#[test]
fn google_enforces_owner_and_entitlement() {
    let id = Uuid::new_v4();
    let r = Receipt {
        platform: "android".into(),
        product_id: "majlis_host_monthly".into(),
        proof: "example".into(),
    };
    let mut data = json!({"externalAccountIdentifiers":{"obfuscatedExternalAccountId":id},"subscriptionState":"SUBSCRIPTION_STATE_ACTIVE","lineItems":[{"productId":r.product_id,"expiryTime":"2030-01-01T00:00:00Z"}]});
    assert!(google(&data, &r, id).is_ok());
    assert!(google(&data, &r, Uuid::new_v4()).is_err());
    data["subscriptionState"] = json!("SUBSCRIPTION_STATE_EXPIRED");
    assert!(google(&data, &r, id).is_err());
}
