use std::sync::{LazyLock, Mutex};

#[cfg(not(target_os = "windows"))]
use std::process::{Child, Command, Stdio};

#[cfg(target_os = "windows")]
mod win32 {
    pub const ES_CONTINUOUS: u32 = 0x80000000;
    pub const ES_SYSTEM_REQUIRED: u32 = 0x00000001;
    pub const ES_DISPLAY_REQUIRED: u32 = 0x00000002;

    extern "system" {
        pub fn SetThreadExecutionState(esFlags: u32) -> u32;
    }
}

struct WakeLockGuard {
    active: bool,
    #[cfg(not(target_os = "windows"))]
    child: Option<Child>,
}

static WAKE_STATE: LazyLock<Mutex<WakeLockGuard>> = LazyLock::new(|| {
    Mutex::new(WakeLockGuard {
        active: false,
        #[cfg(not(target_os = "windows"))]
        child: None,
    })
});

pub fn apply_keep_screen_awake(enabled: bool) -> bool {
    let Ok(mut state) = WAKE_STATE.lock() else {
        return false;
    };

    if state.active == enabled {
        return state.active;
    }

    #[cfg(target_os = "windows")]
    {
        let flags = if enabled {
            win32::ES_CONTINUOUS | win32::ES_DISPLAY_REQUIRED | win32::ES_SYSTEM_REQUIRED
        } else {
            win32::ES_CONTINUOUS
        };
        unsafe {
            win32::SetThreadExecutionState(flags);
        }
        state.active = enabled;
        return state.active;
    }

    #[cfg(target_os = "macos")]
    {
        if let Some(mut c) = state.child.take() {
            let _ = c.kill();
            let _ = c.wait();
        }
        if enabled {
            let pid = std::process::id().to_string();
            if let Ok(child) = Command::new("caffeinate")
                .args(["-d", "-i", "-w", &pid])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
            {
                state.child = Some(child);
            }
        }
        state.active = enabled;
        return state.active;
    }

    #[cfg(all(not(target_os = "windows"), not(target_os = "macos")))]
    {
        if let Some(mut c) = state.child.take() {
            let _ = c.kill();
            let _ = c.wait();
        }
        if enabled {
            let child_opt = Command::new("systemd-inhibit")
                .args([
                    "--what=idle",
                    "--who=dTVSteams",
                    "--why=Video playback active",
                    "--mode=block",
                    "sleep",
                    "86400",
                ])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
                .ok()
                .or_else(|| {
                    Command::new("gnome-session-inhibit")
                        .args([
                            "--inhibit",
                            "idle",
                            "--app-id",
                            "dTVSteams",
                            "--reason",
                            "Video playback active",
                            "sleep",
                            "86400",
                        ])
                        .stdout(Stdio::null())
                        .stderr(Stdio::null())
                        .spawn()
                        .ok()
                });
            if let Some(child) = child_opt {
                state.child = Some(child);
            }
        }
        state.active = enabled;
        state.active
    }
}

#[tauri::command]
pub fn set_keep_screen_awake(enabled: bool) -> bool {
    apply_keep_screen_awake(enabled)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn toggles_keep_screen_awake_cleanly() {
        assert!(apply_keep_screen_awake(true));
        assert!(!apply_keep_screen_awake(false));
    }
}
