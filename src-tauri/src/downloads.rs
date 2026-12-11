use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Emitter, Manager, State};
use tauri_plugin_opener::OpenerExt;
use tokio::io::AsyncWriteExt;
use tokio_util::sync::CancellationToken;

use crate::catalog::{http_client, resolve_stream_url_cached, show_meta, CatalogEpisode};
use crate::portals::{
    parse_hls_playlist, resolve_duboku_play, resolve_girigiri_play, resolve_huarenok_play,
    resolve_kazumi_play, resolve_kkys20_play, resolve_kubb_play, resolve_nunuyy_play,
    resolve_xiaobao_play, resolve_xifanacg_play,
};
use crate::settings::SettingsState;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum DownloadStatus {
    Idle,
    Downloading,
    Paused,
    Completed,
    Failed,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DownloadItem {
    pub id: String,
    pub episode_id: String,
    pub episode_title: String,
    pub show_id: String,
    pub show_name: String,
    pub part_index: usize,
    pub part_label: String,
    pub part_url: String,
    pub local_file_path: String,
    pub date: String,
    pub total_bytes: u64,
    pub downloaded_bytes: u64,
    pub status: DownloadStatus,
    pub error: Option<String>,
    pub speed_bytes_per_sec: f64,
    pub updated_at: u64,
}

pub struct DownloadsState {
    pub items: Arc<Mutex<Vec<DownloadItem>>>,
    pub tokens: Arc<Mutex<HashMap<String, CancellationToken>>>,
    pub store_path: PathBuf,
}

fn now_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub fn sanitize_filename_segment(input: &str) -> String {
    input
        .chars()
        .filter(|c| !c.is_control() && !matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|'))
        .collect::<String>()
        .trim()
        .trim_end_matches('.')
        .trim()
        .to_string()
}

pub fn build_download_filename(
    show_name: &str,
    date: &str,
    episode_title: &str,
    part_index: usize,
    part_label: &str,
) -> String {
    let clean_show = sanitize_filename_segment(if show_name.trim().is_empty() {
        "綜藝玩很大"
    } else {
        show_name
    });
    let clean_date = sanitize_filename_segment(date);
    let clean_title = sanitize_filename_segment(episode_title);
    let fallback_part = format!("Part {}", part_index + 1);
    let clean_part = sanitize_filename_segment(if part_label.trim().is_empty() {
        &fallback_part
    } else {
        part_label
    });

    if !clean_date.is_empty() {
        format!("{}_{}_{}.mp4", clean_show, clean_date, clean_part)
    } else {
        format!(
            "{}_{}_{}.mp4",
            clean_show,
            if clean_title.is_empty() {
                "episode"
            } else {
                &clean_title
            },
            clean_part
        )
    }
}

pub fn make_download_id(episode_id: &str, part_index: usize) -> String {
    format!("{}::{}", episode_id, part_index)
}

fn persist_downloads(path: &Path, items: &[DownloadItem]) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if let Ok(json) = serde_json::to_string_pretty(items) {
        let _ = fs::write(path, json);
    }
}

pub fn normalize_restored_items(mut items: Vec<DownloadItem>) -> Vec<DownloadItem> {
    for item in &mut items {
        if item.status == DownloadStatus::Downloading {
            item.status = DownloadStatus::Paused;
            item.speed_bytes_per_sec = 0.0;
        }
        if item.status == DownloadStatus::Completed && !Path::new(&item.local_file_path).exists() {
            item.status = DownloadStatus::Failed;
            item.error = Some("本機檔案已被移動或刪除".to_string());
        }
    }
    items
}

pub fn init_downloads_state(app: &AppHandle) -> DownloadsState {
    let data_dir = app
        .path()
        .app_data_dir()
        .unwrap_or_else(|_| PathBuf::from("."));
    let _ = fs::create_dir_all(&data_dir);
    let store_path = data_dir.join("downloads.json");

    let loaded = fs::read_to_string(&store_path)
        .ok()
        .and_then(|raw| serde_json::from_str::<Vec<DownloadItem>>(&raw).ok())
        .map(normalize_restored_items)
        .unwrap_or_default();

    persist_downloads(&store_path, &loaded);

    DownloadsState {
        items: Arc::new(Mutex::new(loaded)),
        tokens: Arc::new(Mutex::new(HashMap::new())),
        store_path,
    }
}

impl DownloadsState {
    pub fn snapshot(&self) -> Vec<DownloadItem> {
        self.items.lock().map(|g| g.clone()).unwrap_or_default()
    }

    pub fn get_registered_local_path(&self, id: &str) -> Option<PathBuf> {
        let guard = self.items.lock().ok()?;
        let found = guard.iter().find(|item| item.id == id)?;
        if found.status != DownloadStatus::Completed {
            return None;
        }
        let path = PathBuf::from(&found.local_file_path);
        if path.is_file() {
            Some(path)
        } else {
            None
        }
    }
}

fn spawn_download_worker(
    app: AppHandle,
    items: Arc<Mutex<Vec<DownloadItem>>>,
    tokens: Arc<Mutex<HashMap<String, CancellationToken>>>,
    store_path: PathBuf,
    download_id: String,
) {
    let token = CancellationToken::new();
    if let Ok(mut tk) = tokens.lock() {
        if let Some(old) = tk.insert(download_id.clone(), token.clone()) {
            old.cancel();
        }
    }

    tauri::async_runtime::spawn(async move {
        let item_opt = {
            items
                .lock()
                .ok()
                .and_then(|g| g.iter().find(|x| x.id == download_id).cloned())
        };
        let Some(mut item) = item_opt else {
            return;
        };

        let result = run_download_loop(
            &app,
            &items,
            &store_path,
            &download_id,
            &mut item,
            token.clone(),
        )
        .await;

        if let Ok(mut tk) = tokens.lock() {
            tk.remove(&download_id);
        }

        if let Err(err_msg) = result {
            if !token.is_cancelled() {
                update_item_state(&items, &store_path, &download_id, |entry| {
                    entry.status = DownloadStatus::Failed;
                    entry.speed_bytes_per_sec = 0.0;
                    entry.error = Some(err_msg.clone());
                    entry.updated_at = now_millis();
                });
                emit_progress(&app, &items);
            }
        }
    });
}

fn update_item_state<F>(
    items: &Arc<Mutex<Vec<DownloadItem>>>,
    store_path: &Path,
    id: &str,
    mutator: F,
) where
    F: FnOnce(&mut DownloadItem),
{
    if let Ok(mut guard) = items.lock() {
        if let Some(entry) = guard.iter_mut().find(|x| x.id == id) {
            mutator(entry);
        }
        persist_downloads(store_path, &guard);
    }
}

fn emit_progress(app: &AppHandle, items: &Arc<Mutex<Vec<DownloadItem>>>) {
    if let Ok(guard) = items.lock() {
        let _ = app.emit("download-progress", &*guard);
    }
}

async fn download_hls_to_ts(
    app: &AppHandle,
    items: &Arc<Mutex<Vec<DownloadItem>>>,
    store_path: &Path,
    download_id: &str,
    stream_url: &str,
    referer: &str,
    dest_path: &Path,
    part_path: &Path,
    token: &CancellationToken,
) -> Result<(), String> {
    let client = http_client()?;
    let origin = reqwest::Url::parse(referer)
        .ok()
        .and_then(|u| u.host_str().map(|h| format!("{}://{}", u.scheme(), h)))
        .unwrap_or_default();

    let mut manifest_url = stream_url.to_string();
    let playlist;
    for _ in 0..3 {
        let mut req = client.get(&manifest_url);
        if !referer.trim().is_empty() && !manifest_url.contains("moedot.net") {
            req = req.header(reqwest::header::REFERER, referer);
        }
        if !origin.is_empty() {
            req = req.header(reqwest::header::ORIGIN, &origin);
        }
        let res = req.send().await.map_err(|e| format!("下載播放清單失敗: {}", e))?;
        if !res.status().is_success() {
            return Err(format!("播放清單回應 HTTP {}", res.status()));
        }
        let final_u = res.url().to_string();
        let body = res.text().await.map_err(|e| e.to_string())?;
        let parsed = parse_hls_playlist(&body, &final_u);
        if parsed.has_unsupported_encryption {
            return Err("不支援加密 HLS 串流下載".to_string());
        }
        if parsed.is_master {
            if let Some(best) = parsed.variants.first() {
                manifest_url = best.url.clone();
                continue;
            }
        }
        playlist = parsed;
        if playlist.segments.is_empty() {
            return Err("HLS 播放清單無任何片段".to_string());
        }

        let mut file = tokio::fs::File::create(part_path)
            .await
            .map_err(|e| format!("建立暫存檔失敗: {}", e))?;

        let total_segs = playlist.segments.len() as u64;
        let mut downloaded: u64 = 0;
        let mut ranges: Vec<(f64, u64, u64)> = Vec::with_capacity(playlist.segments.len());
        let mut last_emit = Instant::now();
        let mut window_bytes: u64 = 0;

        for (seg_idx, seg) in playlist.segments.iter().enumerate() {
            if token.is_cancelled() {
                let _ = file.flush().await;
                return Ok(());
            }
            let mut seg_attempt = 0usize;
            let sres = loop {
                let mut sreq = client.get(&seg.url);
                if !referer.trim().is_empty() && !seg.url.contains("moedot.net") {
                    sreq = sreq.header(reqwest::header::REFERER, referer);
                }
                if !origin.is_empty() {
                    sreq = sreq.header(reqwest::header::ORIGIN, &origin);
                }
                match sreq.send().await {
                    Ok(r) if r.status().is_success() => break r,
                    Ok(r) => {
                        seg_attempt += 1;
                        if seg_attempt >= 3 || token.is_cancelled() {
                            return Err(format!("切片 {} 回應 HTTP {}", seg_idx + 1, r.status()));
                        }
                    }
                    Err(e) => {
                        seg_attempt += 1;
                        if seg_attempt >= 3 || token.is_cancelled() {
                            return Err(format!("下載切片 {} 失敗: {}", seg_idx + 1, e));
                        }
                    }
                }
                tokio::time::sleep(std::time::Duration::from_millis(400)).await;
            };
            let offset = downloaded;
            let mut seg_bytes: u64 = 0;
            let mut stream = sres.bytes_stream();
            loop {
                tokio::select! {
                    _ = token.cancelled() => {
                        let _ = file.flush().await;
                        return Ok(());
                    }
                    next = stream.next() => {
                        match next {
                            None => break,
                            Some(Err(err)) => return Err(format!("讀取切片串流失敗: {}", err)),
                            Some(Ok(chunk)) => {
                                file.write_all(&chunk).await.map_err(|e| format!("寫入磁碟失敗: {}", e))?;
                                let len = chunk.len() as u64;
                                downloaded = downloaded.saturating_add(len);
                                seg_bytes = seg_bytes.saturating_add(len);
                                window_bytes = window_bytes.saturating_add(len);
                                let elapsed = last_emit.elapsed().as_secs_f64();
                                if elapsed >= 0.25 {
                                    let speed = window_bytes as f64 / elapsed;
                                    last_emit = Instant::now();
                                    window_bytes = 0;
                                    let done_segs = (seg_idx as u64).max(1);
                                    let est_total = downloaded
                                        .saturating_mul(total_segs)
                                        .checked_div(done_segs)
                                        .unwrap_or(downloaded)
                                        .max(downloaded);
                                    update_item_state(items, store_path, download_id, |entry| {
                                        entry.downloaded_bytes = downloaded;
                                        entry.total_bytes = est_total;
                                        entry.speed_bytes_per_sec = speed;
                                        entry.updated_at = now_millis();
                                    });
                                    emit_progress(app, items);
                                }
                            }
                        }
                    }
                }
            }
            ranges.push((seg.duration, seg_bytes, offset));
        }

        file.flush().await.map_err(|e| format!("寫入檔案收尾失敗: {}", e))?;
        drop(file);

        if dest_path.exists() {
            let _ = fs::remove_file(dest_path);
        }
        fs::rename(part_path, dest_path).map_err(|e| format!("移動完成檔案失敗: {}", e))?;

        let mut vod_m3u8 = format!(
            "#EXTM3U\n#EXT-X-VERSION:4\n#EXT-X-TARGETDURATION:{}\n#EXT-X-PLAYLIST-TYPE:VOD\n",
            playlist.target_duration
        );
        let seg_target = format!("/local?id={}", urlencoding::encode(download_id));
        for (dur, len, off) in &ranges {
            vod_m3u8.push_str(&format!("#EXTINF:{:.3},\n#EXT-X-BYTERANGE:{}@{}\n{}\n", dur, len, off, seg_target));
        }
        vod_m3u8.push_str("#EXT-X-ENDLIST\n");
        let m3u8_path = PathBuf::from(format!("{}.m3u8", dest_path.to_string_lossy()));
        let _ = fs::write(&m3u8_path, vod_m3u8);

        let final_size = fs::metadata(dest_path).map(|m| m.len()).unwrap_or(downloaded);
        update_item_state(items, store_path, download_id, |entry| {
            entry.total_bytes = final_size;
            entry.downloaded_bytes = final_size;
            entry.status = DownloadStatus::Completed;
            entry.speed_bytes_per_sec = 0.0;
            entry.error = None;
            entry.updated_at = now_millis();
        });
        emit_progress(app, items);
        return Ok(());
    }

    Err("HLS 主清單重導向超過上限".to_string())
}

async fn run_download_loop(
    app: &AppHandle,
    items: &Arc<Mutex<Vec<DownloadItem>>>,
    store_path: &Path,
    download_id: &str,
    item: &mut DownloadItem,
    token: CancellationToken,
) -> Result<(), String> {
    update_item_state(items, store_path, download_id, |entry| {
        entry.status = DownloadStatus::Downloading;
        entry.error = None;
        entry.speed_bytes_per_sec = 0.0;
        entry.updated_at = now_millis();
    });
    emit_progress(app, items);

    let mut dest_path = PathBuf::from(&item.local_file_path);
    if let Some(parent) = dest_path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("建立資料夾失敗: {}", e))?;
    }
    let part_path = PathBuf::from(format!("{}.part", item.local_file_path));

    let is_duboku = item.show_id == "duboku" || item.episode_id.starts_with("dbku_");
    let is_kubb = item.show_id == "kubb" || item.episode_id.starts_with("kubb_");
    let is_xiaobao = item.show_id == "xiaobao" || item.episode_id.starts_with("xbtv_");
    let is_nunuyy = item.show_id == "nunuyy" || item.episode_id.starts_with("nnvod_");
    let is_huarenok = item.show_id == "huarenok" || item.episode_id.starts_with("hrok_");
    let is_kkys20 = item.show_id == "kkys20" || item.episode_id.starts_with("kkys_");
    let is_girigiri = item.show_id == "girigiri" || item.episode_id.starts_with("giri_");
    let is_kazumi = item.show_id == "kazumi" || item.episode_id.starts_with("kzmi_");
    let is_xifanacg = item.show_id == "xifanacg" || item.episode_id.starts_with("xfan_");

    let (stream_url, referer, is_hls) = if is_duboku {
        let resolved = resolve_duboku_play(item.part_url.clone()).await?;
        (resolved.stream_url, resolved.referer, resolved.is_hls)
    } else if is_kubb {
        let resolved = resolve_kubb_play(item.part_url.clone()).await?;
        (resolved.stream_url, resolved.referer, resolved.is_hls)
    } else if is_xiaobao {
        let resolved = resolve_xiaobao_play(item.part_url.clone()).await?;
        (resolved.stream_url, resolved.referer, resolved.is_hls)
    } else if is_nunuyy {
        let resolved = resolve_nunuyy_play(item.part_url.clone()).await?;
        (resolved.stream_url, resolved.referer, resolved.is_hls)
    } else if is_huarenok {
        let resolved = resolve_huarenok_play(item.part_url.clone()).await?;
        (resolved.stream_url, resolved.referer, resolved.is_hls)
    } else if is_kkys20 {
        let resolved = resolve_kkys20_play(item.part_url.clone()).await?;
        if resolved.stream_url.trim().is_empty() {
            return Err("此線路僅限 APP 觀看，請切換線路".to_string());
        }
        (resolved.stream_url, resolved.referer, resolved.is_hls)
    } else if is_girigiri {
        let resolved = resolve_girigiri_play(item.part_url.clone()).await?;
        (resolved.stream_url, resolved.referer, resolved.is_hls)
    } else if is_kazumi {
        let resolved = resolve_kazumi_play(item.part_url.clone()).await?;
        (resolved.stream_url, resolved.referer, resolved.is_hls)
    } else if is_xifanacg {
        let resolved = resolve_xifanacg_play(item.part_url.clone()).await?;
        (resolved.stream_url, resolved.referer, resolved.is_hls)
    } else {
        let resolved = resolve_stream_url_cached(&item.part_url, false).await?;
        (resolved, "https://srgoideas.com/".to_string(), false)
    };

    if is_hls || stream_url.to_lowercase().contains(".m3u8") {
        if dest_path.extension().and_then(|e| e.to_str()) != Some("ts") {
            let mut ts_path = dest_path.clone();
            ts_path.set_extension("ts");
            dest_path = ts_path;
            let new_local_str = dest_path.to_string_lossy().to_string();
            item.local_file_path = new_local_str.clone();
            update_item_state(items, store_path, download_id, |entry| {
                entry.local_file_path = new_local_str;
            });
        }
        return download_hls_to_ts(
            app,
            items,
            store_path,
            download_id,
            &stream_url,
            &referer,
            &dest_path,
            &part_path,
            &token,
        )
        .await;
    }

    let existing_len = fs::metadata(&part_path).map(|m| m.len()).unwrap_or(0);
    let client = http_client()?;

    let mut req = client.get(&stream_url);
    if !referer.trim().is_empty() && !stream_url.contains("moedot.net") {
        req = req.header(reqwest::header::REFERER, &referer);
    }
    if existing_len > 0 {
        req = req.header(reqwest::header::RANGE, format!("bytes={}-", existing_len));
    }

    let mut res = req.send().await.map_err(|e| format!("連線失敗: {}", e))?;
    if matches!(res.status().as_u16(), 403 | 404 | 410) {
        let refreshed = if is_duboku {
            resolve_duboku_play(item.part_url.clone()).await?.stream_url
        } else if is_kubb {
            resolve_kubb_play(item.part_url.clone()).await?.stream_url
        } else if is_xiaobao {
            resolve_xiaobao_play(item.part_url.clone()).await?.stream_url
        } else if is_nunuyy {
            resolve_nunuyy_play(item.part_url.clone()).await?.stream_url
        } else if is_huarenok {
            resolve_huarenok_play(item.part_url.clone())
                .await?
                .stream_url
        } else if is_kkys20 {
            resolve_kkys20_play(item.part_url.clone()).await?.stream_url
        } else if is_girigiri {
            resolve_girigiri_play(item.part_url.clone()).await?.stream_url
        } else if is_kazumi {
            resolve_kazumi_play(item.part_url.clone()).await?.stream_url
        } else if is_xifanacg {
            resolve_xifanacg_play(item.part_url.clone()).await?.stream_url
        } else {
            resolve_stream_url_cached(&item.part_url, true).await?
        };
        let mut retry_req = client.get(&refreshed);
        if !referer.trim().is_empty() && !refreshed.contains("moedot.net") {
            retry_req = retry_req.header(reqwest::header::REFERER, &referer);
        }
        if existing_len > 0 {
            retry_req = retry_req.header(reqwest::header::RANGE, format!("bytes={}-", existing_len));
        }
        res = retry_req
            .send()
            .await
            .map_err(|e| format!("重試連線失敗: {}", e))?;
    }

    if !res.status().is_success() {
        return Err(format!("下載伺服器回應 HTTP {}", res.status()));
    }

    let is_partial = res.status().as_u16() == 206 && existing_len > 0;
    let resume_offset = if is_partial { existing_len } else { 0 };
    let content_len = res.content_length().unwrap_or(0);
    let total_bytes = if is_partial {
        resume_offset.saturating_add(content_len)
    } else {
        content_len
    };

    let mut file = if is_partial {
        tokio::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&part_path)
            .await
            .map_err(|e| format!("開啟暫存檔失敗: {}", e))?
    } else {
        tokio::fs::File::create(&part_path)
            .await
            .map_err(|e| format!("建立暫存檔失敗: {}", e))?
    };

    let mut downloaded = resume_offset;
    update_item_state(items, store_path, download_id, |entry| {
        entry.total_bytes = total_bytes;
        entry.downloaded_bytes = downloaded;
        entry.updated_at = now_millis();
    });
    emit_progress(app, items);

    let mut stream = res.bytes_stream();
    let mut last_emit = Instant::now();
    let mut window_bytes: u64 = 0;

    loop {
        tokio::select! {
            _ = token.cancelled() => {
                let _ = file.flush().await;
                return Ok(());
            }
            next = stream.next() => {
                match next {
                    None => break,
                    Some(Err(err)) => return Err(format!("讀取串流中斷: {}", err)),
                    Some(Ok(chunk)) => {
                        file.write_all(&chunk)
                            .await
                            .map_err(|e| format!("寫入磁碟失敗: {}", e))?;
                        let len = chunk.len() as u64;
                        downloaded = downloaded.saturating_add(len);
                        window_bytes = window_bytes.saturating_add(len);

                        let elapsed = last_emit.elapsed().as_secs_f64();
                        if elapsed >= 0.25 {
                            let speed = window_bytes as f64 / elapsed;
                            last_emit = Instant::now();
                            window_bytes = 0;
                            update_item_state(items, store_path, download_id, |entry| {
                                entry.downloaded_bytes = downloaded;
                                entry.total_bytes = total_bytes.max(downloaded);
                                entry.speed_bytes_per_sec = speed;
                                entry.updated_at = now_millis();
                            });
                            emit_progress(app, items);
                        }
                    }
                }
            }
        }
    }

    file.flush()
        .await
        .map_err(|e| format!("寫入檔案收尾失敗: {}", e))?;
    drop(file);

    if dest_path.exists() {
        let _ = fs::remove_file(&dest_path);
    }
    fs::rename(&part_path, &dest_path).map_err(|e| format!("移動完成檔案失敗: {}", e))?;

    let final_size = fs::metadata(&dest_path).map(|m| m.len()).unwrap_or(downloaded);
    update_item_state(items, store_path, download_id, |entry| {
        entry.total_bytes = final_size;
        entry.downloaded_bytes = final_size;
        entry.status = DownloadStatus::Completed;
        entry.speed_bytes_per_sec = 0.0;
        entry.error = None;
        entry.updated_at = now_millis();
    });
    emit_progress(app, items);

    Ok(())
}

#[tauri::command]
pub fn list_downloads(state: State<'_, DownloadsState>) -> Vec<DownloadItem> {
    state.snapshot()
}

#[tauri::command]
pub fn enqueue_episode_downloads(
    app: AppHandle,
    episode: CatalogEpisode,
    part_indices: Vec<usize>,
    downloads: State<'_, DownloadsState>,
    settings: State<'_, SettingsState>,
) -> Result<Vec<DownloadItem>, String> {
    let download_dir = settings
        .inner
        .lock()
        .map(|s| s.download_dir.clone())
        .map_err(|_| "Failed to read settings".to_string())?;
    let (_, fallback_show_name) = show_meta(&episode.show_id);
    let show_name = if episode.show_name.trim().is_empty() {
        fallback_show_name.to_string()
    } else {
        episode.show_name.clone()
    };

    let indices: Vec<usize> = if part_indices.is_empty() {
        (0..episode.parts.len()).collect()
    } else {
        part_indices
    };

    let mut to_spawn = Vec::new();
    {
        let mut guard = downloads
            .items
            .lock()
            .map_err(|_| "Failed to lock downloads".to_string())?;

        for idx in indices {
            let Some(part) = episode.parts.get(idx) else {
                continue;
            };
            let part_url = if part.url.trim().is_empty() {
                episode.url.clone()
            } else {
                part.url.clone()
            };
            if part_url.trim().is_empty() {
                continue;
            }
            let id = make_download_id(&episode.id, idx);
            let raw_filename = build_download_filename(
                &show_name,
                &episode.date,
                &episode.title,
                idx,
                &part.label,
            );
            let filename = if episode.show_id == "duboku"
                || episode.show_id == "kubb"
                || episode.show_id == "xiaobao"
                || episode.show_id == "nunuyy"
                || episode.show_id == "huarenok"
                || episode.show_id == "kkys20"
                || episode.show_id == "girigiri"
                || episode.id.starts_with("dbku_")
                || episode.id.starts_with("kubb_")
                || episode.id.starts_with("xbtv_")
                || episode.id.starts_with("nnvod_")
                || episode.id.starts_with("hrok_")
                || episode.id.starts_with("kkys_")
                || episode.id.starts_with("giri_")
            {
                raw_filename
                    .strip_suffix(".mp4")
                    .map(|s| format!("{}.ts", s))
                    .unwrap_or(raw_filename)
            } else {
                raw_filename
            };
            let local_path = PathBuf::from(&download_dir)
                .join(&filename)
                .to_string_lossy()
                .to_string();

            if let Some(existing) = guard.iter_mut().find(|x| x.id == id) {
                if existing.status == DownloadStatus::Completed
                    && Path::new(&existing.local_file_path).exists()
                {
                    continue;
                }
                existing.status = DownloadStatus::Idle;
                existing.error = None;
                existing.part_url = part_url;
                existing.local_file_path = local_path;
                existing.updated_at = now_millis();
                to_spawn.push(id);
            } else {
                guard.insert(
                    0,
                    DownloadItem {
                        id: id.clone(),
                        episode_id: episode.id.clone(),
                        episode_title: episode.title.clone(),
                        show_id: episode.show_id.clone(),
                        show_name: show_name.clone(),
                        part_index: idx,
                        part_label: part.label.clone(),
                        part_url,
                        local_file_path: local_path,
                        date: episode.date.clone(),
                        total_bytes: 0,
                        downloaded_bytes: 0,
                        status: DownloadStatus::Idle,
                        error: None,
                        speed_bytes_per_sec: 0.0,
                        updated_at: now_millis(),
                    },
                );
                to_spawn.push(id);
            }
        }
        persist_downloads(&downloads.store_path, &guard);
    }

    emit_progress(&app, &downloads.items);

    for id in to_spawn {
        spawn_download_worker(
            app.clone(),
            Arc::clone(&downloads.items),
            Arc::clone(&downloads.tokens),
            downloads.store_path.clone(),
            id,
        );
    }

    Ok(downloads.snapshot())
}

#[tauri::command]
pub fn pause_download(
    app: AppHandle,
    id: String,
    downloads: State<'_, DownloadsState>,
) -> Result<Vec<DownloadItem>, String> {
    if let Ok(mut tk) = downloads.tokens.lock() {
        if let Some(token) = tk.remove(&id) {
            token.cancel();
        }
    }
    update_item_state(&downloads.items, &downloads.store_path, &id, |entry| {
        entry.status = DownloadStatus::Paused;
        entry.speed_bytes_per_sec = 0.0;
        entry.updated_at = now_millis();
    });
    emit_progress(&app, &downloads.items);
    Ok(downloads.snapshot())
}

#[tauri::command]
pub fn resume_download(
    app: AppHandle,
    id: String,
    downloads: State<'_, DownloadsState>,
) -> Result<Vec<DownloadItem>, String> {
    spawn_download_worker(
        app,
        Arc::clone(&downloads.items),
        Arc::clone(&downloads.tokens),
        downloads.store_path.clone(),
        id,
    );
    Ok(downloads.snapshot())
}

#[tauri::command]
pub fn cancel_download(
    app: AppHandle,
    id: String,
    downloads: State<'_, DownloadsState>,
) -> Result<Vec<DownloadItem>, String> {
    if let Ok(mut tk) = downloads.tokens.lock() {
        if let Some(token) = tk.remove(&id) {
            token.cancel();
        }
    }
    if let Ok(mut guard) = downloads.items.lock() {
        if let Some(pos) = guard.iter().position(|x| x.id == id) {
            let removed = guard.remove(pos);
            let _ = fs::remove_file(format!("{}.part", removed.local_file_path));
        }
        persist_downloads(&downloads.store_path, &guard);
    }
    emit_progress(&app, &downloads.items);
    Ok(downloads.snapshot())
}

#[tauri::command]
pub fn delete_downloaded_file(
    app: AppHandle,
    id: String,
    downloads: State<'_, DownloadsState>,
) -> Result<Vec<DownloadItem>, String> {
    if let Ok(mut tk) = downloads.tokens.lock() {
        if let Some(token) = tk.remove(&id) {
            token.cancel();
        }
    }
    if let Ok(mut guard) = downloads.items.lock() {
        if let Some(pos) = guard.iter().position(|x| x.id == id) {
            let removed = guard.remove(pos);
            let _ = fs::remove_file(&removed.local_file_path);
            let _ = fs::remove_file(format!("{}.part", removed.local_file_path));
            let _ = fs::remove_file(format!("{}.m3u8", removed.local_file_path));
        }
        persist_downloads(&downloads.store_path, &guard);
    }
    emit_progress(&app, &downloads.items);
    Ok(downloads.snapshot())
}

#[tauri::command]
pub fn open_downloads_folder(
    app: AppHandle,
    settings: State<'_, SettingsState>,
) -> Result<(), String> {
    let dir = settings
        .inner
        .lock()
        .map(|s| s.download_dir.clone())
        .map_err(|_| "Failed to lock settings".to_string())?;
    let _ = fs::create_dir_all(&dir);
    app.opener()
        .open_path(dir, None::<&str>)
        .map_err(|e| format!("無法開啟下載資料夾: {}", e))
}

#[tauri::command]
pub fn pause_all_downloads(
    app: AppHandle,
    downloads: State<'_, DownloadsState>,
) -> Result<Vec<DownloadItem>, String> {
    if let Ok(mut tk) = downloads.tokens.lock() {
        for (_, token) in tk.drain() {
            token.cancel();
        }
    }
    if let Ok(mut guard) = downloads.items.lock() {
        for item in guard.iter_mut() {
            if matches!(
                item.status,
                DownloadStatus::Downloading | DownloadStatus::Idle
            ) {
                item.status = DownloadStatus::Paused;
                item.speed_bytes_per_sec = 0.0;
                item.updated_at = now_millis();
            }
        }
        persist_downloads(&downloads.store_path, &guard);
    }
    emit_progress(&app, &downloads.items);
    Ok(downloads.snapshot())
}

#[tauri::command]
pub fn delete_all_downloads(
    app: AppHandle,
    downloads: State<'_, DownloadsState>,
) -> Result<Vec<DownloadItem>, String> {
    if let Ok(mut tk) = downloads.tokens.lock() {
        for (_, token) in tk.drain() {
            token.cancel();
        }
    }
    if let Ok(mut guard) = downloads.items.lock() {
        for removed in guard.drain(..) {
            let _ = fs::remove_file(&removed.local_file_path);
            let _ = fs::remove_file(format!("{}.part", removed.local_file_path));
            let _ = fs::remove_file(format!("{}.m3u8", removed.local_file_path));
        }
        persist_downloads(&downloads.store_path, &guard);
    }
    emit_progress(&app, &downloads.items);
    Ok(downloads.snapshot())
}

#[tauri::command]
pub fn reveal_downloaded_file(
    app: AppHandle,
    id: String,
    downloads: State<'_, DownloadsState>,
) -> Result<(), String> {
    let target_path = {
        let guard = downloads
            .items
            .lock()
            .map_err(|_| "Failed to lock downloads".to_string())?;
        guard
            .iter()
            .find(|x| x.id == id && Path::new(&x.local_file_path).exists())
            .map(|x| x.local_file_path.clone())
    }
    .ok_or_else(|| "找不到已下載的影片檔案".to_string())?;

    app.opener()
        .reveal_item_in_dir(target_path)
        .map_err(|e| format!("無法在檔案總管中顯示: {}", e))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_expected_sanitized_filename() {
        let name = build_download_filename("綜藝玩很大", "2026-11-08", "台北:對決", 1, "Part 2");
        assert_eq!(name, "綜藝玩很大_2026-11-08_Part 2.mp4");

        let no_date = build_download_filename("飢餓遊戲", "", "嘉義/特別企劃?...", 0, "");
        assert_eq!(no_date, "飢餓遊戲_嘉義特別企劃_Part 1.mp4");
    }

    #[test]
    fn restores_active_downloads_to_paused_on_boot() {
        let item = DownloadItem {
            id: "ep1::0".to_string(),
            episode_id: "ep1".to_string(),
            episode_title: "Test".to_string(),
            show_id: "mr_player".to_string(),
            show_name: "綜藝玩很大".to_string(),
            part_index: 0,
            part_label: "Part 1".to_string(),
            part_url: "https://srgoideas.com/ep1/".to_string(),
            local_file_path: "C:/nonexistent/ep1.mp4".to_string(),
            date: "2026-11-08".to_string(),
            total_bytes: 1000,
            downloaded_bytes: 200,
            status: DownloadStatus::Downloading,
            error: None,
            speed_bytes_per_sec: 1234.0,
            updated_at: 1,
        };
        let normalized = normalize_restored_items(vec![item]);
        assert_eq!(normalized[0].status, DownloadStatus::Paused);
        assert_eq!(normalized[0].speed_bytes_per_sec, 0.0);
    }
}
