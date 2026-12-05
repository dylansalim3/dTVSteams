use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Manager, State};

use crate::catalog::CatalogEpisode;

const MAX_SEARCH_HISTORY: usize = 10;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopHistoryEntry {
    pub episode_id: String,
    pub part_index: usize,
    pub current_time: u64,
    pub duration: u64,
    pub percentage: u8,
    pub completed: bool,
    pub updated_at: u64,
    pub title: Option<String>,
    pub show_name: Option<String>,
    pub part_label: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopUserData {
    pub favorites: Vec<CatalogEpisode>,
    pub history: Vec<DesktopHistoryEntry>,
    pub search_history: Vec<String>,
}

pub struct UserDataState {
    pub inner: Arc<Mutex<DesktopUserData>>,
    pub data_dir: PathBuf,
}

fn read_json_or_default<T: serde::de::DeserializeOwned + Default>(path: &Path) -> T {
    fs::read_to_string(path)
        .ok()
        .and_then(|raw| serde_json::from_str::<T>(&raw).ok())
        .unwrap_or_default()
}

fn write_json_pretty<T: Serialize>(path: &Path, val: &T) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if let Ok(json) = serde_json::to_string_pretty(val) {
        let _ = fs::write(path, json);
    }
}

pub fn init_user_data_state(app: &AppHandle) -> UserDataState {
    let data_dir = app
        .path()
        .app_data_dir()
        .unwrap_or_else(|_| PathBuf::from("."));
    let _ = fs::create_dir_all(&data_dir);

    let favorites: Vec<CatalogEpisode> = read_json_or_default(&data_dir.join("favorites.json"));
    let mut history: Vec<DesktopHistoryEntry> =
        read_json_or_default(&data_dir.join("history.json"));
    history.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
    let mut search_history: Vec<String> =
        read_json_or_default(&data_dir.join("search_history.json"));
    search_history.truncate(MAX_SEARCH_HISTORY);

    UserDataState {
        inner: Arc::new(Mutex::new(DesktopUserData {
            favorites,
            history,
            search_history,
        })),
        data_dir,
    }
}

pub fn merge_user_data(existing: &mut DesktopUserData, incoming: DesktopUserData) -> bool {
    let mut changed = false;
    for fav in incoming.favorites {
        if !existing.favorites.iter().any(|x| x.id == fav.id) {
            existing.favorites.push(fav);
            changed = true;
        }
    }
    for rec in incoming.history {
        if !existing
            .history
            .iter()
            .any(|x| x.episode_id == rec.episode_id)
        {
            existing.history.push(rec);
            changed = true;
        }
    }
    existing
        .history
        .sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
    for term in incoming.search_history {
        let clean = term.trim().to_string();
        if !clean.is_empty()
            && existing.search_history.len() < MAX_SEARCH_HISTORY
            && !existing
                .search_history
                .iter()
                .any(|x| x.eq_ignore_ascii_case(&clean))
        {
            existing.search_history.push(clean);
            changed = true;
        }
    }
    changed
}

#[tauri::command]
pub fn get_user_data(state: State<'_, UserDataState>) -> Result<DesktopUserData, String> {
    state
        .inner
        .lock()
        .map(|s| s.clone())
        .map_err(|_| "Failed to lock user data state".to_string())
}

#[tauri::command]
pub fn import_legacy_user_data(
    payload: DesktopUserData,
    state: State<'_, UserDataState>,
) -> Result<DesktopUserData, String> {
    let mut guard = state
        .inner
        .lock()
        .map_err(|_| "Failed to lock user data state".to_string())?;
    if merge_user_data(&mut guard, payload) {
        write_json_pretty(&state.data_dir.join("favorites.json"), &guard.favorites);
        write_json_pretty(&state.data_dir.join("history.json"), &guard.history);
        write_json_pretty(
            &state.data_dir.join("search_history.json"),
            &guard.search_history,
        );
    }
    Ok(guard.clone())
}

#[tauri::command]
pub fn save_favorites_list(
    favorites: Vec<CatalogEpisode>,
    state: State<'_, UserDataState>,
) -> Result<Vec<CatalogEpisode>, String> {
    let mut guard = state
        .inner
        .lock()
        .map_err(|_| "Failed to lock user data state".to_string())?;
    guard.favorites = favorites;
    write_json_pretty(&state.data_dir.join("favorites.json"), &guard.favorites);
    Ok(guard.favorites.clone())
}

#[tauri::command]
pub fn upsert_history_entry(
    entry: DesktopHistoryEntry,
    state: State<'_, UserDataState>,
) -> Result<Vec<DesktopHistoryEntry>, String> {
    let mut guard = state
        .inner
        .lock()
        .map_err(|_| "Failed to lock user data state".to_string())?;
    guard.history.retain(|x| x.episode_id != entry.episode_id);
    guard.history.insert(0, entry);
    write_json_pretty(&state.data_dir.join("history.json"), &guard.history);
    Ok(guard.history.clone())
}

#[tauri::command]
pub fn remove_history_entry(
    episode_id: String,
    state: State<'_, UserDataState>,
) -> Result<Vec<DesktopHistoryEntry>, String> {
    let mut guard = state
        .inner
        .lock()
        .map_err(|_| "Failed to lock user data state".to_string())?;
    guard.history.retain(|x| x.episode_id != episode_id);
    write_json_pretty(&state.data_dir.join("history.json"), &guard.history);
    Ok(guard.history.clone())
}

#[tauri::command]
pub fn clear_all_history_entries(
    state: State<'_, UserDataState>,
) -> Result<Vec<DesktopHistoryEntry>, String> {
    let mut guard = state
        .inner
        .lock()
        .map_err(|_| "Failed to lock user data state".to_string())?;
    guard.history.clear();
    write_json_pretty(&state.data_dir.join("history.json"), &guard.history);
    Ok(guard.history.clone())
}

#[tauri::command]
pub fn save_search_history_list(
    search_history: Vec<String>,
    state: State<'_, UserDataState>,
) -> Result<Vec<String>, String> {
    let mut guard = state
        .inner
        .lock()
        .map_err(|_| "Failed to lock user data state".to_string())?;
    let mut clean: Vec<String> = search_history
        .into_iter()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect();
    clean.truncate(MAX_SEARCH_HISTORY);
    guard.search_history = clean;
    write_json_pretty(
        &state.data_dir.join("search_history.json"),
        &guard.search_history,
    );
    Ok(guard.search_history.clone())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn merges_legacy_local_storage_without_duplicates() {
        let mut existing = DesktopUserData {
            favorites: vec![],
            history: vec![],
            search_history: vec!["澎湖".to_string()],
        };
        let incoming = DesktopUserData {
            favorites: vec![],
            history: vec![DesktopHistoryEntry {
                episode_id: "ep1".to_string(),
                part_index: 0,
                current_time: 120,
                duration: 600,
                percentage: 20,
                completed: false,
                updated_at: 500,
                title: Some("Ep 1".to_string()),
                show_name: None,
                part_label: None,
            }],
            search_history: vec!["澎湖".to_string(), "憲哥".to_string()],
        };
        assert!(merge_user_data(&mut existing, incoming));
        assert_eq!(existing.history.len(), 1);
        assert_eq!(
            existing.search_history,
            vec!["澎湖".to_string(), "憲哥".to_string()]
        );
    }
}
