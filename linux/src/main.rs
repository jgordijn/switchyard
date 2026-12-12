mod source;
use anyhow::{ensure, Context, Result};
use gio::prelude::*;
use serde_json::{json, Value};
use std::{env, os::unix::process::CommandExt, process::Command};
use switchyard::*;

fn destination<'a>(
    url: &str,
    rules: &'a [Value],
) -> Result<(Option<gio::DesktopAppInfo>, Option<&'a Value>)> {
    for rule in rules {
        if rule["enabled"] == false {
            continue;
        }
        for pattern in rule["patterns"].as_array().context("patterns")? {
            if compile(pattern.as_str().context("pattern")?)?.is_match(url.as_bytes())? {
                let id = rule["target"]["app"].as_str().context("target.app")?;
                if id == DEFAULT {
                    return Ok((None, Some(rule)));
                }
                return Ok(
                    match gio::DesktopAppInfo::new(id).filter(|a| a.supports_uris()) {
                        Some(app) => (Some(app), Some(rule)),
                        None => (None, None),
                    },
                );
            }
        }
    }
    Ok((None, None))
}

fn main() -> Result<()> {
    env::remove_var("ELECTRON_RUN_AS_NODE");
    let mut args = env::args().skip(1).peekable();
    let test = args.next_if(|a| a == "--test").is_some();
    let urls: Vec<_> = args.collect();
    ensure!(urls.iter().all(|u| web(u)), "Expected an HTTP(S) URL");
    let settings = config().unwrap_or_else(|e| {
        eprintln!("Switchyard: {e}");
        json!({"rules":[]})
    });
    let log = !test && logging(&settings) && !urls.is_empty();
    let source = if log { source::detect() } else { None };
    let mut remaining = vec![];
    let mut entries = vec![];
    for url in &urls {
        let (app, rule) =
            destination(url, settings["rules"].as_array().unwrap()).unwrap_or_else(|e| {
                eprintln!("Switchyard: {e}");
                (None, None)
            });
        if test {
            println!("{}", app.and_then(|a| a.id()).as_deref().unwrap_or(BROWSER));
            continue;
        }
        let mut entry = source.clone().unwrap_or(json!({}));
        entry["url"] = url.as_str().into();
        entry["target"] = json!({"app":BROWSER});
        entry["name"] = "Omarchy".into();
        entry["rule"] = rule
            .map(|r| {
                r["name"]
                    .as_str()
                    .filter(|s| !s.is_empty())
                    .map(Value::from)
                    .unwrap_or_else(|| r["target"]["app"].clone())
            })
            .unwrap_or_default();
        if let Some(app) = app.filter(|a| {
            a.launch_uris(&[url], gio::AppLaunchContext::NONE)
                .map_err(|e| eprintln!("Switchyard: {e}"))
                .is_ok()
        }) {
            entry["target"]["app"] = app.id().unwrap_or_default().as_str().into();
            entry["name"] = app.display_name().as_str().into();
            if let Some(class) = app
                .startup_wm_class()
                .filter(|_| env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_some())
            {
                let _ = Command::new("omarchy-hyprland-focus-app")
                    .arg(format!("^{}$", escape(&class)))
                    .status();
            }
        } else {
            remaining.push(url)
        }
        if log {
            entries.push(entry)
        }
    }
    if let Err(e) = record(&entries) {
        eprintln!("Switchyard history: {e}")
    }
    if !test && (!remaining.is_empty() || urls.is_empty()) {
        return Err(Command::new(BROWSER).args(remaining).exec().into());
    }
    Ok(())
}
