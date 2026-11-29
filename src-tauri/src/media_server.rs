use std::collections::HashMap;
use std::io::SeekFrom;
use std::sync::Arc;

use axum::body::Body;
use axum::extract::{Query, State as AxumState};
use axum::http::{header, HeaderMap, HeaderValue, Method, StatusCode};
use axum::response::Response;
use axum::routing::get;
use axum::Router;
use tauri::State;
use tokio::io::{AsyncReadExt, AsyncSeekExt};
use tokio_util::io::ReaderStream;

use crate::catalog::{http_client, resolve_stream_url_cached};
use crate::downloads::DownloadsState;

#[derive(Clone)]
struct MediaServerCtx {
    downloads: Arc<std::sync::Mutex<Vec<crate::downloads::DownloadItem>>>,
}

pub struct MediaServerPortState(pub u16);

#[derive(Debug, PartialEq, Eq)]
pub struct ByteRange {
    pub start: u64,
    pub end: u64,
}

pub fn parse_byte_range(header_val: Option<&str>, total_len: u64) -> Option<ByteRange> {
    if total_len == 0 {
        return None;
    }
    let raw = header_val?.trim();
    let spec = raw.strip_prefix("bytes=")?;
    let first = spec.split(',').next()?.trim();
    let (start_str, end_str) = first.split_once('-')?;

    if start_str.is_empty() {
        let suffix = end_str.parse::<u64>().ok()?.min(total_len);
        if suffix == 0 {
            return None;
        }
        return Some(ByteRange {
            start: total_len - suffix,
            end: total_len - 1,
        });
    }

    let start = start_str.parse::<u64>().ok()?;
    if start >= total_len {
        return None;
    }
    let end = if end_str.is_empty() {
        total_len - 1
    } else {
        end_str.parse::<u64>().ok()?.min(total_len - 1)
    };
    if end < start {
        return None;
    }
    Some(ByteRange { start, end })
}

fn cors_headers(res: &mut HeaderMap) {
    res.insert(
        header::ACCESS_CONTROL_ALLOW_ORIGIN,
        HeaderValue::from_static("*"),
    );
    res.insert(
        header::ACCESS_CONTROL_ALLOW_METHODS,
        HeaderValue::from_static("GET, HEAD, OPTIONS"),
    );
    res.insert(
        header::ACCESS_CONTROL_ALLOW_HEADERS,
        HeaderValue::from_static("Range, Content-Type, Accept"),
    );
    res.insert(
        header::ACCESS_CONTROL_EXPOSE_HEADERS,
        HeaderValue::from_static("Content-Range, Content-Length, Accept-Ranges"),
    );
}

async fn handle_local_media(
    method: Method,
    req_headers: HeaderMap,
    Query(params): Query<HashMap<String, String>>,
    AxumState(ctx): AxumState<MediaServerCtx>,
) -> Response {
    if method == Method::OPTIONS {
        let mut res = Response::new(Body::empty());
        *res.status_mut() = StatusCode::NO_CONTENT;
        cors_headers(res.headers_mut());
        return res;
    }

    let Some(id) = params.get("id") else {
        return Response::builder()
            .status(StatusCode::BAD_REQUEST)
            .header(header::ACCESS_CONTROL_ALLOW_ORIGIN, "*")
            .body(Body::from("Missing id parameter"))
            .unwrap();
    };

    let local_path = {
        let Ok(guard) = ctx.downloads.lock() else {
            return Response::builder()
                .status(StatusCode::INTERNAL_SERVER_ERROR)
                .body(Body::from("Store lock error"))
                .unwrap();
        };
        guard
            .iter()
            .find(|item| &item.id == id && item.status == crate::downloads::DownloadStatus::Completed)
            .map(|item| item.local_file_path.clone())
    };

    let Some(path_str) = local_path else {
        return Response::builder()
            .status(StatusCode::FORBIDDEN)
            .header(header::ACCESS_CONTROL_ALLOW_ORIGIN, "*")
            .body(Body::from("File is not registered in downloads"))
            .unwrap();
    };

    let Ok(mut file) = tokio::fs::File::open(&path_str).await else {
        return Response::builder()
            .status(StatusCode::NOT_FOUND)
            .header(header::ACCESS_CONTROL_ALLOW_ORIGIN, "*")
            .body(Body::from("Offline file not found"))
            .unwrap();
    };
    let Ok(meta) = file.metadata().await else {
        return Response::builder()
            .status(StatusCode::INTERNAL_SERVER_ERROR)
            .body(Body::empty())
            .unwrap();
    };
    let total_len = meta.len();

    let range_hdr = req_headers
        .get(header::RANGE)
        .and_then(|v| v.to_str().ok());

    let (status, start, len) = if let Some(hdr) = range_hdr {
        if let Some(br) = parse_byte_range(Some(hdr), total_len) {
            (StatusCode::PARTIAL_CONTENT, br.start, br.end - br.start + 1)
        } else {
            return Response::builder()
                .status(StatusCode::RANGE_NOT_SATISFIABLE)
                .header(header::CONTENT_RANGE, format!("bytes */{}", total_len))
                .header(header::ACCESS_CONTROL_ALLOW_ORIGIN, "*")
                .body(Body::empty())
                .unwrap();
        }
    } else {
        (StatusCode::OK, 0, total_len)
    };

    let mut builder = Response::builder()
        .status(status)
        .header(header::CONTENT_TYPE, "video/mp4")
        .header(header::ACCEPT_RANGES, "bytes")
        .header(header::CONTENT_LENGTH, len.to_string())
        .header(header::CACHE_CONTROL, "no-store");

    if status == StatusCode::PARTIAL_CONTENT {
        builder = builder.header(
            header::CONTENT_RANGE,
            format!("bytes {}-{}/{}", start, start + len - 1, total_len),
        );
    }

    let mut resp = if method == Method::HEAD {
        builder.body(Body::empty()).unwrap()
    } else {
        if start > 0 && file.seek(SeekFrom::Start(start)).await.is_err() {
            return Response::builder()
                .status(StatusCode::INTERNAL_SERVER_ERROR)
                .body(Body::empty())
                .unwrap();
        }
        let limited = file.take(len);
        let stream = ReaderStream::new(limited);
        builder.body(Body::from_stream(stream)).unwrap()
    };

    cors_headers(resp.headers_mut());
    resp
}

async fn handle_remote_stream(
    method: Method,
    req_headers: HeaderMap,
    Query(params): Query<HashMap<String, String>>,
) -> Response {
    if method == Method::OPTIONS {
        let mut res = Response::new(Body::empty());
        *res.status_mut() = StatusCode::NO_CONTENT;
        cors_headers(res.headers_mut());
        return res;
    }

    let page_url = params.get("pageUrl").map(String::as_str).unwrap_or("");
    let explicit_url = params.get("url").map(String::as_str).unwrap_or("");
    let force_refresh = params.get("refresh").map(|v| v == "true").unwrap_or(false);

    let mut target_url = if !page_url.trim().is_empty() {
        resolve_stream_url_cached(page_url, force_refresh)
            .await
            .unwrap_or_else(|_| explicit_url.to_string())
    } else {
        explicit_url.to_string()
    };

    if target_url.trim().is_empty() {
        return Response::builder()
            .status(StatusCode::BAD_REQUEST)
            .header(header::ACCESS_CONTROL_ALLOW_ORIGIN, "*")
            .body(Body::from("Missing stream url or pageUrl"))
            .unwrap();
    }

    let Ok(client) = http_client() else {
        return Response::builder()
            .status(StatusCode::INTERNAL_SERVER_ERROR)
            .body(Body::empty())
            .unwrap();
    };

    let range_hdr = req_headers
        .get(header::RANGE)
        .and_then(|v| v.to_str().ok())
        .map(|s| s.to_string());

    let req_method = if method == Method::HEAD {
        reqwest::Method::HEAD
    } else {
        reqwest::Method::GET
    };

    let mut req = client
        .request(req_method.clone(), &target_url)
        .header(header::REFERER, "https://srgoideas.com/");
    if let Some(r) = &range_hdr {
        req = req.header(header::RANGE, r);
    }

    let mut upstream = match req.send().await {
        Ok(r) => r,
        Err(e) => {
            return Response::builder()
                .status(StatusCode::BAD_GATEWAY)
                .header(header::ACCESS_CONTROL_ALLOW_ORIGIN, "*")
                .body(Body::from(format!("Upstream error: {}", e)))
                .unwrap();
        }
    };

    if matches!(upstream.status().as_u16(), 403 | 404 | 410) && !page_url.trim().is_empty() {
        if let Ok(fresh) = resolve_stream_url_cached(page_url, true).await {
            if fresh != target_url {
                target_url = fresh;
                let mut retry = client
                    .request(req_method, &target_url)
                    .header(header::REFERER, "https://srgoideas.com/");
                if let Some(r) = &range_hdr {
                    retry = retry.header(header::RANGE, r);
                }
                if let Ok(r2) = retry.send().await {
                    upstream = r2;
                }
            }
        }
    }

    let status = StatusCode::from_u16(upstream.status().as_u16()).unwrap_or(StatusCode::OK);
    let content_type = upstream
        .headers()
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("video/mp4")
        .to_string();

    let mut builder = Response::builder()
        .status(status)
        .header(header::CONTENT_TYPE, content_type)
        .header(header::ACCEPT_RANGES, "bytes")
        .header(header::CACHE_CONTROL, "no-store");

    if let Some(cr) = upstream.headers().get(header::CONTENT_RANGE) {
        if let Ok(val) = cr.to_str() {
            builder = builder.header(header::CONTENT_RANGE, val);
        }
    }
    if let Some(cl) = upstream.headers().get(header::CONTENT_LENGTH) {
        if let Ok(val) = cl.to_str() {
            builder = builder.header(header::CONTENT_LENGTH, val);
        }
    }

    let mut resp = if method == Method::HEAD {
        builder.body(Body::empty()).unwrap()
    } else {
        builder
            .body(Body::from_stream(upstream.bytes_stream()))
            .unwrap()
    };
    cors_headers(resp.headers_mut());
    resp
}

pub fn start_media_server(downloads: &DownloadsState) -> u16 {
    let ctx = MediaServerCtx {
        downloads: Arc::clone(&downloads.items),
    };

    let listener = std::net::TcpListener::bind("127.0.0.1:0")
        .expect("Failed to bind loopback media server port");
    listener
        .set_nonblocking(true)
        .expect("Failed setting nonblocking listener");
    let port = listener.local_addr().unwrap().port();

    let app = Router::new()
        .route("/local", get(handle_local_media).head(handle_local_media).options(handle_local_media))
        .route("/stream", get(handle_remote_stream).head(handle_remote_stream).options(handle_remote_stream))
        .with_state(ctx);

    tauri::async_runtime::spawn(async move {
        if let Ok(tokio_listener) = tokio::net::TcpListener::from_std(listener) {
            let _ = axum::serve(tokio_listener, app).await;
        }
    });

    port
}

#[tauri::command]
pub fn get_media_server_port(port: State<'_, MediaServerPortState>) -> u16 {
    port.0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_http_byte_ranges_correctly() {
        assert_eq!(
            parse_byte_range(Some("bytes=0-1023"), 4096),
            Some(ByteRange { start: 0, end: 1023 })
        );
        assert_eq!(
            parse_byte_range(Some("bytes=500-"), 1000),
            Some(ByteRange { start: 500, end: 999 })
        );
        assert_eq!(
            parse_byte_range(Some("bytes=-200"), 1000),
            Some(ByteRange { start: 800, end: 999 })
        );
        assert_eq!(parse_byte_range(Some("bytes=2000-2500"), 1000), None);
    }
}
