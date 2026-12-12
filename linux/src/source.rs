use gio::prelude::*;
use serde_json::{json, Value};
use std::{env, fs, process::Command};

fn hypr(command: &str) -> Option<Value> {
    let out = Command::new("timeout")
        .args(["0.35", "hyprctl", "-j", command])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    serde_json::from_slice(&out.stdout).ok()
}

fn display_name(id: &str) -> String {
    let keys = [
        id,
        id.rsplit('.').next().unwrap_or(id),
        id.strip_suffix("-desktop").unwrap_or(id),
    ];
    let matches = |s: &str| keys.iter().any(|k| k.eq_ignore_ascii_case(s));
    for app in gio::AppInfo::all() {
        if app
            .id()
            .is_some_and(|s| matches(s.strip_suffix(".desktop").unwrap_or(&s)))
            || app
                .downcast_ref::<gio::DesktopAppInfo>()
                .and_then(|a| a.startup_wm_class())
                .is_some_and(|s| matches(&s))
        {
            return app.display_name().to_string();
        }
    }
    id.into()
}

fn parent(pid: i64) -> Option<i64> {
    let stat = fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
    stat.rsplit_once(')')?
        .1
        .split_whitespace()
        .nth(1)?
        .parse()
        .ok()
}

pub fn detect() -> Option<Value> {
    env::var_os("HYPRLAND_INSTANCE_SIGNATURE")?;
    let windows = hypr("clients")?;
    let mut pid = parent(std::process::id().into())?;
    let mut found = None;
    for _ in 0..32 {
        if pid < 2 {
            break;
        }
        found = windows
            .as_array()?
            .iter()
            .find(|c| c["pid"] == pid && c["class"].as_str().is_some_and(|s| !s.is_empty()));
        if found.is_some() {
            break;
        }
        pid = parent(pid).unwrap_or(0);
    }
    let focused;
    let (window, method) = match found {
        Some(w) => (w, "process"),
        None => {
            focused = hypr("activewindow")?;
            (&focused, "focus")
        }
    };
    let id = window["class"]
        .as_str()
        .filter(|s| !s.is_empty())
        .or_else(|| window["initialClass"].as_str())?;
    Some(json!({"opener":id,"openerName":display_name(id),"openerSource":method}))
}
