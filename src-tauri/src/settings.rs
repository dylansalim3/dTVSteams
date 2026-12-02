use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};
use sysinfo::Disks;
use tauri::{AppHandle, Manager, State};
use tauri_plugin_dialog::DialogExt;

fn default_true() -> bool {
    true
}

fn default_home_page_default() -> String {
    "tv".to_string()
}

fn default_precache_percent() -> u8 {
    5
}

fn normalize_precache_percent(val: u8) -> u8 {
    val.min(50)
}

fn normalize_home_page(val: &str) -> String {
    match val.trim() {
        "duboku" => "duboku".to_string(),
        "kubb" => "kubb".to_string(),
        "xiaobao" => "xiaobao".to_string(),
        _ => "tv".to_string(),
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopSettings {
    pub download_dir: String,
    pub theme_id: String,
    pub brightness: String,
    pub auto_play_next: bool,
    #[serde(default = "default_true")]
    pub keep_screen_awake: bool,
    #[serde(default = "default_home_page_default")]
    pub default_home_page: String,
    #[serde(default = "default_precache_percent")]
    pub precache_percent: u8,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopSettingsPatch {
    pub download_dir: Option<String>,
    pub theme_id: Option<String>,
    pub brightness: Option<String>,
    pub auto_play_next: Option<bool>,
    pub keep_screen_awake: Option<bool>,
    pub default_home_page: Option<String>,
    pub precache_percent: Option<u8>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StorageInfo {
    pub download_dir: String,
    pub default_download_dir: String,
    pub is_using_custom_dir: bool,
    pub available_bytes: u64,
    pub total_bytes: u64,
}

pub struct SettingsState {
    pub inner: Arc<Mutex<DesktopSettings>>,
    pub settings_path: PathBuf,
}

pub fn default_download_dir(app: &AppHandle) -> PathBuf {
    if let Ok(dl) = app.path().download_dir() {
        return dl.join("dTVSteams");
    }
    if let Ok(home) = app.path().home_dir() {
        return home.join("Downloads").join("dTVSteams");
    }
    if let Ok(data) = app.path().app_data_dir() {
        return data.join("downloads");
    }
    PathBuf::from("downloads")
}

pub fn init_settings_state(app: &AppHandle) -> SettingsState {
    let data_dir = app
        .path()
        .app_data_dir()
        .unwrap_or_else(|_| PathBuf::from("."));
    let _ = fs::create_dir_all(&data_dir);
    let settings_path = data_dir.join("settings.json");

    let fallback_dl = default_download_dir(app);
    let _ = fs::create_dir_all(&fallback_dl);

    let loaded = fs::read_to_string(&settings_path)
        .ok()
        .and_then(|raw| serde_json::from_str::<DesktopSettings>(&raw).ok())
        .map(|mut s| {
            if s.download_dir.trim().is_empty() {
                s.download_dir = fallback_dl.to_string_lossy().to_string();
            }
            if s.theme_id.trim().is_empty() {
                s.theme_id = "boardui".to_string();
            }
            if s.brightness != "light" && s.brightness != "dark" {
                s.brightness = "dark".to_string();
            }
            s.default_home_page = normalize_home_page(&s.default_home_page);
            s.precache_percent = normalize_precache_percent(s.precache_percent);
            s
        })
        .unwrap_or_else(|| DesktopSettings {
            download_dir: fallback_dl.to_string_lossy().to_string(),
            theme_id: "boardui".to_string(),
            brightness: "dark".to_string(),
            auto_play_next: true,
            keep_screen_awake: true,
            default_home_page: "tv".to_string(),
            precache_percent: 5,
        });

    let _ = fs::create_dir_all(&loaded.download_dir);
    persist_settings(&settings_path, &loaded);

    SettingsState {
        inner: Arc::new(Mutex::new(loaded)),
        settings_path,
    }
}

fn persist_settings(path: &Path, settings: &DesktopSettings) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if let Ok(json) = serde_json::to_string_pretty(settings) {
        let _ = fs::write(path, json);
    }
}

pub fn query_disk_space(target_dir: &str) -> (u64, u64) {
    let disks = Disks::new_with_refreshed_list();
    let target = fs::canonicalize(target_dir).unwrap_or_else(|_| PathBuf::from(target_dir));
    let mut best_len = 0usize;
    let mut best = (0u64, 0u64);
    for disk in disks.list() {
        let mp = disk.mount_point();
        if target.starts_with(mp) {
            let len = mp.as_os_str().len();
            if len >= best_len {
                best_len = len;
                best = (disk.available_space(), disk.total_space());
            }
        }
    }
    best
}

#[tauri::command]
pub fn get_desktop_settings(state: State<'_, SettingsState>) -> Result<DesktopSettings, String> {
    state
        .inner
        .lock()
        .map(|s| s.clone())
        .map_err(|_| "Failed to lock settings state".to_string())
}

#[tauri::command]
pub fn update_desktop_settings(
    patch: DesktopSettingsPatch,
    state: State<'_, SettingsState>,
) -> Result<DesktopSettings, String> {
    let mut guard = state
        .inner
        .lock()
        .map_err(|_| "Failed to lock settings state".to_string())?;
    if let Some(dir) = patch.download_dir {
        let trimmed = dir.trim().to_string();
        if !trimmed.is_empty() {
            fs::create_dir_all(&trimmed)
                .map_err(|e| format!("Cannot create directory {}: {}", trimmed, e))?;
            guard.download_dir = trimmed;
        }
    }
    if let Some(theme_id) = patch.theme_id {
        if !theme_id.trim().is_empty() {
            guard.theme_id = theme_id.trim().to_string();
        }
    }
    if let Some(brightness) = patch.brightness {
        if brightness == "light" || brightness == "dark" {
            guard.brightness = brightness;
        }
    }
    if let Some(auto_play_next) = patch.auto_play_next {
        guard.auto_play_next = auto_play_next;
    }
    if let Some(keep_screen_awake) = patch.keep_screen_awake {
        guard.keep_screen_awake = keep_screen_awake;
    }
    if let Some(default_home_page) = patch.default_home_page {
        guard.default_home_page = normalize_home_page(&default_home_page);
    }
    if let Some(precache_percent) = patch.precache_percent {
        guard.precache_percent = normalize_precache_percent(precache_percent);
    }

    let snapshot = guard.clone();
    persist_settings(&state.settings_path, &snapshot);
    Ok(snapshot)
}

#[tauri::command]
pub async fn pick_download_directory(
    app: AppHandle,
    state: State<'_, SettingsState>,
) -> Result<Option<DesktopSettings>, String> {
    let current_dir = {
        let guard = state
            .inner
            .lock()
            .map_err(|_| "Failed to lock settings state".to_string())?;
        guard.download_dir.clone()
    };

    let (tx, rx) = tokio::sync::oneshot::channel();
    app.dialog()
        .file()
        .set_title("選擇離線下載資料夾")
        .set_directory(PathBuf::from(&current_dir))
        .pick_folder(move |folder| {
            let _ = tx.send(folder.and_then(|fp| fp.into_path().ok()));
        });

    let picked = rx.await.map_err(|_| "Folder picker cancelled".to_string())?;
    let Some(path) = picked else {
        return Ok(None);
    };
    let dir_str = path.to_string_lossy().to_string();
    fs::create_dir_all(&path).map_err(|e| format!("Failed creating directory: {}", e))?;

    let mut guard = state
        .inner
        .lock()
        .map_err(|_| "Failed to lock settings state".to_string())?;
    guard.download_dir = dir_str;
    let snapshot = guard.clone();
    persist_settings(&state.settings_path, &snapshot);
    Ok(Some(snapshot))
}

#[tauri::command]
pub fn reset_download_directory(
    app: AppHandle,
    state: State<'_, SettingsState>,
) -> Result<DesktopSettings, String> {
    let default_dir = default_download_dir(&app);
    fs::create_dir_all(&default_dir)
        .map_err(|e| format!("Failed creating default directory: {}", e))?;
    let dir_str = default_dir.to_string_lossy().to_string();

    let mut guard = state
        .inner
        .lock()
        .map_err(|_| "Failed to lock settings state".to_string())?;
    guard.download_dir = dir_str;
    let snapshot = guard.clone();
    persist_settings(&state.settings_path, &snapshot);
    Ok(snapshot)
}

#[tauri::command]
pub fn get_storage_info(
    app: AppHandle,
    state: State<'_, SettingsState>,
) -> Result<StorageInfo, String> {
    let dir = {
        let guard = state
            .inner
            .lock()
            .map_err(|_| "Failed to lock settings state".to_string())?;
        guard.download_dir.clone()
    };
    let default_dir = default_download_dir(&app).to_string_lossy().to_string();
    let is_custom = !dir.trim().is_empty() && dir.trim() != default_dir.trim();
    let _ = fs::create_dir_all(&dir);
    let (available_bytes, total_bytes) = query_disk_space(&dir);
    Ok(StorageInfo {
        download_dir: dir,
        default_download_dir: default_dir,
        is_using_custom_dir: is_custom,
        available_bytes,
        total_bytes,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn settings_round_trip_serialization() {
        let s = DesktopSettings {
            download_dir: "C:/Downloads/dTVSteams".to_string(),
            theme_id: "boardui".to_string(),
            brightness: "dark".to_string(),
            auto_play_next: true,
            keep_screen_awake: true,
            default_home_page: "duboku".to_string(),
            precache_percent: 15,
        };
        let raw = serde_json::to_string(&s).unwrap();
        assert!(raw.contains("downloadDir"));
        assert!(raw.contains("autoPlayNext"));
        assert!(raw.contains("keepScreenAwake"));
        assert!(raw.contains("defaultHomePage"));
        assert!(raw.contains("precachePercent"));
        let decoded: DesktopSettings = serde_json::from_str(&raw).unwrap();
        assert_eq!(decoded.theme_id, "boardui");
        assert!(decoded.auto_play_next);
        assert!(decoded.keep_screen_awake);
        assert_eq!(decoded.default_home_page, "duboku");
        assert_eq!(decoded.precache_percent, 15);
        assert_eq!(normalize_precache_percent(99), 50);
    }

    #[test]
    fn storage_info_serializes_custom_flag() {
        let info = StorageInfo {
            download_dir: "D:/Videos".to_string(),
            default_download_dir: "C:/Downloads/dTVSteams".to_string(),
            is_using_custom_dir: true,
            available_bytes: 1024,
            total_bytes: 2048,
        };
        let raw = serde_json::to_string(&info).unwrap();
        assert!(raw.contains("isUsingCustomDir"));
        assert!(raw.contains("defaultDownloadDir"));
    }
}
