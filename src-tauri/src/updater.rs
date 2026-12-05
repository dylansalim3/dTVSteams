use std::path::PathBuf;

use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Emitter, Manager};
use tauri_plugin_opener::OpenerExt;
use tokio::io::AsyncWriteExt;

use crate::catalog::http_client;

const LATEST_RELEASE_API: &str =
    "https://api.github.com/repos/dylansalim3/dTVSteams/releases/latest";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateDownloadProgress {
    pub downloaded_bytes: u64,
    pub total_bytes: u64,
    pub percentage: u8,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopUpdateInfo {
    pub current_version: String,
    pub latest_version: String,
    pub release_title: String,
    pub release_notes: String,
    pub download_url: String,
    pub release_html_url: String,
    pub has_update: bool,
}

pub fn parse_semver_tuple(raw: &str) -> (u64, u64, u64) {
    let cleaned = raw.trim().trim_start_matches('v');
    let core = cleaned.split(['-', '+']).next().unwrap_or("");
    let mut parts = core.split('.');
    let major = parts.next().and_then(|p| p.parse().ok()).unwrap_or(0);
    let minor = parts.next().and_then(|p| p.parse().ok()).unwrap_or(0);
    let patch = parts.next().and_then(|p| p.parse().ok()).unwrap_or(0);
    (major, minor, patch)
}

pub fn is_newer_version(latest: &str, current: &str) -> bool {
    parse_semver_tuple(latest) > parse_semver_tuple(current)
}

pub fn select_platform_asset_url_for_os(
    target_os: &str,
    assets: &[serde_json::Value],
    fallback_html: &str,
) -> String {
    let names_and_urls: Vec<(String, String)> = assets
        .iter()
        .filter_map(|a| {
            let name = a.get("name")?.as_str()?.to_lowercase();
            let url = a.get("browser_download_url")?.as_str()?.to_string();
            Some((name, url))
        })
        .collect();

    if target_os == "macos" {
        if let Some((_, u)) = names_and_urls.iter().find(|(n, _)| n.ends_with(".dmg")) {
            return u.clone();
        }
    } else if target_os == "windows" {
        if let Some((_, u)) = names_and_urls
            .iter()
            .find(|(n, _)| n.ends_with("-setup.exe") || n.ends_with(".exe") || n.ends_with(".msi"))
        {
            return u.clone();
        }
    } else if let Some((_, u)) = names_and_urls
        .iter()
        .find(|(n, _)| n.ends_with(".appimage"))
        .or_else(|| names_and_urls.iter().find(|(n, _)| n.ends_with(".deb")))
        .or_else(|| names_and_urls.iter().find(|(n, _)| n.ends_with(".rpm")))
    {
        return u.clone();
    }

    fallback_html.to_string()
}

fn select_platform_asset_url(assets: &[serde_json::Value], fallback_html: &str) -> String {
    let os = if cfg!(target_os = "macos") {
        "macos"
    } else if cfg!(target_os = "windows") {
        "windows"
    } else {
        "linux"
    };
    select_platform_asset_url_for_os(os, assets, fallback_html)
}

#[tauri::command]
pub async fn check_desktop_update(app: AppHandle) -> Result<DesktopUpdateInfo, String> {
    let current_version = app.package_info().version.to_string();
    let client = http_client()?;
    let res = client
        .get(LATEST_RELEASE_API)
        .header(reqwest::header::ACCEPT, "application/vnd.github+json")
        .send()
        .await
        .map_err(|e| format!("無法檢查更新: {}", e))?;

    if !res.status().is_success() {
        return Err(format!("GitHub Releases 回應 HTTP {}", res.status()));
    }

    let json: serde_json::Value = res
        .json()
        .await
        .map_err(|e| format!("解析版本資訊失敗: {}", e))?;

    let latest_version = json
        .get("tag_name")
        .and_then(|v| v.as_str())
        .unwrap_or(&current_version)
        .trim_start_matches('v')
        .to_string();
    let release_title = json
        .get("name")
        .and_then(|v| v.as_str())
        .unwrap_or(&latest_version)
        .to_string();
    let release_notes = json
        .get("body")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let release_html_url = json
        .get("html_url")
        .and_then(|v| v.as_str())
        .unwrap_or("https://github.com/dylansalim3/dTVSteams/releases/latest")
        .to_string();
    let assets = json
        .get("assets")
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();
    let download_url = select_platform_asset_url(&assets, &release_html_url);

    let has_update = is_newer_version(&latest_version, &current_version);
    Ok(DesktopUpdateInfo {
        current_version,
        latest_version,
        release_title,
        release_notes,
        download_url,
        release_html_url,
        has_update,
    })
}

#[tauri::command]
pub fn open_external_url(app: AppHandle, url: String) -> Result<(), String> {
    app.opener()
        .open_url(url, None::<&str>)
        .map_err(|e| format!("無法開啟連結: {}", e))
}

#[tauri::command]
pub async fn download_and_open_installer(app: AppHandle, url: String) -> Result<String, String> {
    let clean = url.trim().to_string();
    if !clean.starts_with("https://github.com/")
        && !clean.starts_with("https://objects.githubusercontent.com/")
        && !clean.starts_with("https://release-assets.githubusercontent.com/")
    {
        return open_external_url(app, clean).map(|_| "opened_external".to_string());
    }

    let file_name = clean
        .split('/')
        .last()
        .and_then(|s| s.split('?').next())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("dTVSteams-update");

    let target_dir = app
        .path()
        .download_dir()
        .or_else(|_| app.path().temp_dir())
        .unwrap_or_else(|_| PathBuf::from("."));
    let _ = std::fs::create_dir_all(&target_dir);
    let dest = target_dir.join(file_name);

    let client = http_client()?;
    let res = client
        .get(&clean)
        .send()
        .await
        .map_err(|e| format!("下載更新檔失敗: {}", e))?;

    if !res.status().is_success() {
        return Err(format!("下載伺服器回應 HTTP {}", res.status()));
    }

    let total_bytes = res.content_length().unwrap_or(0);
    let mut file = tokio::fs::File::create(&dest)
        .await
        .map_err(|e| format!("無法建立安裝檔: {}", e))?;

    let mut downloaded: u64 = 0;
    let mut stream = res.bytes_stream();
    while let Some(chunk_res) = stream.next().await {
        let chunk = chunk_res.map_err(|e| format!("讀取更新串流失敗: {}", e))?;
        file.write_all(&chunk)
            .await
            .map_err(|e| format!("寫入更新檔失敗: {}", e))?;
        downloaded = downloaded.saturating_add(chunk.len() as u64);
        let pct = if total_bytes > 0 {
            ((downloaded.saturating_mul(100)) / total_bytes).min(100) as u8
        } else {
            0
        };
        let _ = app.emit(
            "update-download-progress",
            UpdateDownloadProgress {
                downloaded_bytes: downloaded,
                total_bytes,
                percentage: pct,
            },
        );
    }
    file.flush()
        .await
        .map_err(|e| format!("完成更新檔失敗: {}", e))?;
    drop(file);

    let dest_str = dest.to_string_lossy().to_string();
    app.opener()
        .open_path(&dest_str, None::<&str>)
        .map_err(|e| format!("已下載至 {}，請手動開啟安裝: {}", dest_str, e))?;
    Ok(dest_str)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compares_semver_cleanly() {
        assert!(is_newer_version("v1.6.0", "1.5.0"));
        assert!(!is_newer_version("v1.5.0", "1.5.0"));
        assert!(!is_newer_version("v1.4.9", "1.5.0"));
    }

    #[test]
    fn selects_correct_installer_per_os() {
        let assets = vec![
            serde_json::json!({ "name": "dTVSteams_1.6.0_universal.dmg", "browser_download_url": "https://example.com/mac.dmg" }),
            serde_json::json!({ "name": "dTVSteams_1.6.0_x64-setup.exe", "browser_download_url": "https://example.com/win.exe" }),
            serde_json::json!({ "name": "dTVSteams_1.6.0_amd64.deb", "browser_download_url": "https://example.com/linux.deb" }),
            serde_json::json!({ "name": "dTVSteams_1.6.0_amd64.AppImage", "browser_download_url": "https://example.com/linux.AppImage" }),
        ];
        assert_eq!(
            select_platform_asset_url_for_os("macos", &assets, "https://fallback"),
            "https://example.com/mac.dmg"
        );
        assert_eq!(
            select_platform_asset_url_for_os("windows", &assets, "https://fallback"),
            "https://example.com/win.exe"
        );
        assert_eq!(
            select_platform_asset_url_for_os("linux", &assets, "https://fallback"),
            "https://example.com/linux.AppImage"
        );
    }
}
