pub mod catalog;
pub mod downloads;
pub mod media_server;
pub mod portals;
pub mod power;
pub mod settings;
pub mod updater;
pub mod user_data;

use tauri::Manager;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            if let Some(win) = app.get_webview_window("main") {
                let _ = win.unminimize();
                let _ = win.show();
                let _ = win.set_focus();
            }
        }))
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_process::init())
        .plugin(tauri_plugin_window_state::Builder::default().build())
        .on_window_event(|window, event| {
            if let tauri::WindowEvent::Destroyed = event {
                if window.label() == "main" {
                    power::apply_keep_screen_awake(false);
                    window.app_handle().exit(0);
                }
            }
        })
        .setup(|app| {
            let handle = app.handle();
            let settings_state = settings::init_settings_state(handle);
            let downloads_state = downloads::init_downloads_state(handle);
            let user_data_state = user_data::init_user_data_state(handle);
            let media_port = media_server::start_media_server(&downloads_state);

            app.manage(settings_state);
            app.manage(downloads_state);
            app.manage(user_data_state);
            app.manage(media_server::MediaServerPortState(media_port));

            if let Some(win) = handle.get_webview_window("main") {
                let _ = win.unminimize();
                let _ = win.show();
                let _ = win.set_focus();
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            catalog::fetch_channel_page,
            catalog::resolve_part_stream,
            catalog::fetch_episode_parts,
            portals::fetch_duboku_home,
            portals::fetch_duboku_updates,
            portals::fetch_duboku_category,
            portals::search_duboku,
            portals::fetch_duboku_detail,
            portals::resolve_duboku_play,
            portals::fetch_kubb_home,
            portals::fetch_kubb_conditions,
            portals::fetch_kubb_category,
            portals::search_kubb,
            portals::fetch_kubb_detail,
            portals::resolve_kubb_play,
            portals::fetch_xiaobao_home,
            portals::fetch_xiaobao_updates,
            portals::fetch_xiaobao_category,
            portals::search_xiaobao,
            portals::fetch_xiaobao_detail,
            portals::resolve_xiaobao_play,
            portals::fetch_nunuyy_home,
            portals::fetch_nunuyy_category,
            portals::search_nunuyy,
            portals::fetch_nunuyy_detail,
            portals::resolve_nunuyy_play,
            portals::fetch_huarenok_home,
            portals::fetch_huarenok_category,
            portals::search_huarenok,
            portals::fetch_huarenok_detail,
            portals::resolve_huarenok_play,
            portals::fetch_kkys20_home,
            portals::fetch_kkys20_category,
            portals::search_kkys20,
            portals::fetch_kkys20_detail,
            portals::resolve_kkys20_play,
            portals::fetch_girigiri_home,
            portals::fetch_girigiri_category,
            portals::search_girigiri,
            portals::fetch_girigiri_detail,
            portals::resolve_girigiri_play,
            portals::fetch_kazumi_home,
            portals::fetch_kazumi_category,
            portals::search_kazumi,
            portals::fetch_kazumi_detail,
            portals::resolve_kazumi_play,
            portals::fetch_xifanacg_home,
            portals::fetch_xifanacg_category,
            portals::search_xifanacg,
            portals::fetch_xifanacg_detail,
            portals::resolve_xifanacg_play,
            media_server::get_media_server_port,
            settings::get_desktop_settings,
            settings::update_desktop_settings,
            settings::pick_download_directory,
            settings::reset_download_directory,
            settings::get_storage_info,
            power::set_keep_screen_awake,
            user_data::get_user_data,
            user_data::import_legacy_user_data,
            user_data::save_favorites_list,
            user_data::upsert_history_entry,
            user_data::remove_history_entry,
            user_data::clear_all_history_entries,
            user_data::save_search_history_list,
            downloads::list_downloads,
            downloads::enqueue_episode_downloads,
            downloads::pause_download,
            downloads::resume_download,
            downloads::cancel_download,
            downloads::delete_downloaded_file,
            downloads::pause_all_downloads,
            downloads::delete_all_downloads,
            downloads::reveal_downloaded_file,
            downloads::open_downloads_folder,
            updater::check_desktop_update,
            updater::download_and_open_installer,
            updater::open_external_url
        ])
        .build(tauri::generate_context!())
        .expect("error while building tauri application")
        .run(|_app_handle, event| {
            if let tauri::RunEvent::Exit = event {
                power::apply_keep_screen_awake(false);
                std::process::exit(0);
            }
        });
}
