mod db;

use aws_sdk_ssm::Client as SsmClient;
use db::{BatchReport, BuildReport, QualityCompleteReport, QualityScanReport};
use lambda_http::{run, service_fn, Body, Error, Request, Response};
use serde::{de::DeserializeOwned, Serialize};
use std::env;
use std::future::Future;
use std::pin::Pin;
use std::sync::OnceLock;
use tokio::sync::Mutex;
use tokio_postgres::{Client, NoTls};
use tracing::{error, info, warn};

#[derive(Serialize)]
struct JsonResponse {
    #[serde(skip_serializing_if = "Option::is_none")]
    ok: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    accepted: Option<usize>,
}

enum ParseError {
    TooLarge,
    InvalidJson(serde_json::Error),
}

enum DbCallError {
    Connect(Error),
    Query(tokio_postgres::Error),
}

static DB: OnceLock<Mutex<Option<Client>>> = OnceLock::new();
const MAX_BODY_BYTES: usize = 900_000;

async fn get_client() -> Result<Client, Error> {
    let host = env::var("DB_HOST")?;
    let port = env::var("DB_PORT").unwrap_or_else(|_| "5432".into());
    let db_name = env::var("DB_NAME")?;
    let ssm_prefix = env::var("DB_SSM_PREFIX")?;

    let aws_config = aws_config::load_defaults(aws_config::BehaviorVersion::latest()).await;
    let ssm = SsmClient::new(&aws_config);

    let user = ssm
        .get_parameter()
        .name(format!("{ssm_prefix}/username"))
        .send()
        .await?
        .parameter()
        .ok_or("SSM param not found")?
        .value()
        .ok_or("empty value")?
        .to_string();

    let password = ssm
        .get_parameter()
        .name(format!("{ssm_prefix}/password"))
        .with_decryption(true)
        .send()
        .await?
        .parameter()
        .ok_or("empty value")?
        .value()
        .ok_or("empty value")?
        .to_string();

    let connstr = format!(
        "host={host} port={port} user={user} password={password} dbname={db_name} connect_timeout=10"
    );
    let (client, connection) = tokio_postgres::connect(&connstr, NoTls).await?;
    tokio::spawn(async move {
        if let Err(e) = connection.await {
            error!("DB connection error: {e}");
        }
    });
    db::init_schema(&client).await?;
    Ok(client)
}

async fn with_db<A: ?Sized, T, F>(arg: &A, op: F) -> Result<T, DbCallError>
where
    F: for<'a> Fn(
        &'a Client,
        &'a A,
    )
        -> Pin<Box<dyn Future<Output = Result<T, tokio_postgres::Error>> + Send + 'a>>,
{
    let mutex = DB.get_or_init(|| Mutex::new(None));
    let mut guard = mutex.lock().await;

    for attempt in 0..2 {
        if guard.as_ref().is_some_and(Client::is_closed) {
            warn!("Cached database client closed; reconnecting");
            *guard = None;
        }
        if guard.is_none() {
            *guard = Some(get_client().await.map_err(DbCallError::Connect)?);
        }

        let client = guard.as_ref().expect("database client initialized");
        match op(client, arg).await {
            Ok(value) => return Ok(value),
            Err(err) => {
                let connection_broken =
                    client.is_closed() || err.is_closed() || err.as_db_error().is_none();
                if connection_broken {
                    *guard = None;
                    if attempt == 0 {
                        warn!(error = %err, "Database connection failed; reconnecting once");
                        continue;
                    }
                }
                return Err(DbCallError::Query(err));
            }
        }
    }

    unreachable!("database retry loop returns within two attempts")
}

fn json_response(status: u16, body: impl Serialize) -> Result<Response<Body>, Error> {
    Ok(Response::builder()
        .status(status)
        .header("Content-Type", "application/json")
        .body(Body::Text(serde_json::to_string(&body)?))?)
}

fn parse_body<T: DeserializeOwned>(req: &Request) -> Result<T, ParseError> {
    if req.body().as_ref().len() > MAX_BODY_BYTES {
        return Err(ParseError::TooLarge);
    }
    serde_json::from_slice(req.body().as_ref()).map_err(ParseError::InvalidJson)
}

fn parse_error_response(
    method: &str,
    path: &str,
    err: ParseError,
) -> Result<Response<Body>, Error> {
    match err {
        ParseError::TooLarge => {
            warn!(method, path, "Request body exceeds {MAX_BODY_BYTES} bytes");
            error_response(413, "Request body exceeds 900000 bytes")
        }
        ParseError::InvalidJson(err) => {
            warn!(method, path, error = %err, "Invalid JSON payload");
            error_response(400, &format!("Invalid JSON payload: {err}"))
        }
    }
}

fn db_error_response(
    method: &str,
    path: &str,
    include_detail: bool,
    err: DbCallError,
) -> Result<Response<Body>, Error> {
    match err {
        DbCallError::Connect(err) => {
            error!(method, path, error = %err, "Database connection failed");
            error_response(503, "Database unavailable")
        }
        DbCallError::Query(err) => {
            error!(method, path, error = %err, "Database query failed");
            if include_detail {
                if let Some(db_err) = err.as_db_error() {
                    let message = format!(
                        "Database error ({}): {}",
                        db_err.code().code(),
                        db_err.message()
                    );
                    return error_response(500, &message);
                }
            }
            error_response(500, "Database error")
        }
    }
}

fn is_authorized(req: &Request) -> bool {
    let Ok(token) = env::var("INGEST_TOKEN") else {
        return true;
    };
    let auth = req
        .headers()
        .get("authorization")
        .and_then(|value| value.to_str().ok())
        .unwrap_or("");
    auth.strip_prefix("Bearer ").unwrap_or("") == token
}

fn error_response(status: u16, message: &str) -> Result<Response<Body>, Error> {
    json_response(
        status,
        JsonResponse {
            ok: None,
            error: Some(message.into()),
            accepted: None,
        },
    )
}

fn ok_response(accepted: Option<usize>) -> Result<Response<Body>, Error> {
    json_response(
        200,
        JsonResponse {
            ok: Some(true),
            error: None,
            accepted,
        },
    )
}

async fn handler(req: Request) -> Result<Response<Body>, Error> {
    let method = req.method().as_str();
    let path = req.uri().path();

    info!(method, path, "Request");

    if method == "POST" && !is_authorized(&req) {
        return error_response(401, "Unauthorized");
    }

    match (method, path) {
        ("POST", "/api/ci/report") => {
            let report: BuildReport = match parse_body(&req) {
                Ok(report) => report,
                Err(err) => return parse_error_response(method, path, err),
            };

            if let Err(msg) = db::validate_report(&report) {
                return error_response(400, msg);
            }

            if let Err(err) =
                with_db(&report, |client, r| Box::pin(db::upsert_build(client, r))).await
            {
                return db_error_response(method, path, true, err);
            }
            ok_response(None)
        }

        ("POST", "/api/ci/batch") => {
            let batch: BatchReport = match parse_body(&req) {
                Ok(batch) => batch,
                Err(err) => return parse_error_response(method, path, err),
            };
            if let Err(msg) = db::validate_batch(&batch) {
                return error_response(400, msg);
            }

            let accepted = batch.len();
            if let Err(err) =
                with_db(&batch, |client, b| Box::pin(db::ingest_batch(client, b))).await
            {
                return db_error_response(method, path, true, err);
            }
            ok_response(Some(accepted))
        }

        ("POST", "/api/ci/quality/start") => {
            let scan: QualityScanReport = match parse_body(&req) {
                Ok(scan) => scan,
                Err(err) => return parse_error_response(method, path, err),
            };
            if scan.scan_id.is_empty() || scan.run_id.is_empty() || scan.repo.is_empty() {
                return error_response(400, "Missing required scan fields");
            }

            if let Err(err) = with_db(&scan, |client, s| {
                Box::pin(db::start_quality_scan(client, s))
            })
            .await
            {
                return db_error_response(method, path, true, err);
            }
            ok_response(None)
        }

        ("POST", "/api/ci/quality/complete") => {
            let report: QualityCompleteReport = match parse_body(&req) {
                Ok(report) => report,
                Err(err) => return parse_error_response(method, path, err),
            };
            if report.scan_id.is_empty() || report.status.is_empty() {
                return error_response(400, "Missing required completion fields");
            }

            match with_db(&report, |client, r| {
                Box::pin(db::complete_quality_scan(client, r))
            })
            .await
            {
                Ok(0) => error_response(404, "Quality scan not found"),
                Ok(_) => ok_response(None),
                Err(err) => db_error_response(method, path, true, err),
            }
        }

        ("GET", "/api/ci/health") => {
            if let Err(err) =
                with_db(&(), |client, ()| Box::pin(client.simple_query("SELECT 1"))).await
            {
                return db_error_response(method, path, false, err);
            }
            ok_response(None)
        }

        _ => error_response(404, "Not found"),
    }
}

#[tokio::main]
async fn main() -> Result<(), Error> {
    tracing_subscriber::fmt()
        .json()
        .with_env_filter(
            tracing_subscriber::EnvFilter::from_default_env().add_directive("info".parse()?),
        )
        .without_time()
        .init();

    run(service_fn(handler)).await
}

#[cfg(test)]
mod tests {
    use super::*;
    use lambda_http::http::Request as HttpRequest;

    #[test]
    fn parse_body_maps_invalid_json_to_400() {
        let req = HttpRequest::builder()
            .method("POST")
            .uri("/api/ci/batch")
            .body(Body::from("{not-json"))
            .unwrap();
        let err = parse_body::<BatchReport>(&req)
            .err()
            .expect("invalid JSON should fail");
        let resp = parse_error_response("POST", "/api/ci/batch", err).unwrap();
        assert_eq!(resp.status().as_u16(), 400);
    }

    #[test]
    fn parse_body_maps_oversized_payload_to_413() {
        let req = HttpRequest::builder()
            .method("POST")
            .uri("/api/ci/batch")
            .body(Body::from(vec![b'a'; MAX_BODY_BYTES + 1]))
            .unwrap();
        let err = parse_body::<BatchReport>(&req)
            .err()
            .expect("oversized body should fail");
        let resp = parse_error_response("POST", "/api/ci/batch", err).unwrap();
        assert_eq!(resp.status().as_u16(), 413);
    }
}
