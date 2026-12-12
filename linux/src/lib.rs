use anyhow::{ensure, Result};
use serde_json::Value;
use std::{
    env,
    fs::{self, File},
    io::{self, Write},
    os::unix::fs::DirBuilderExt,
    path::PathBuf,
};
use tempfile::NamedTempFile;

pub const DEFAULT: &str = "omarchy-browser.desktop";
pub const BROWSER: &str = "omarchy-launch-browser";
const LIMIT: usize = 5000;
pub fn root() -> PathBuf {
    env::var_os("SWITCHYARD_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| glib::home_dir().join(".config/switchyard"))
}

pub fn config() -> Result<Value> {
    let c: Value = serde_json::from_slice(&fs::read(root().join("config.json"))?)?;
    ensure!(c["rules"].is_array(), "Ongeldige configuratie");
    Ok(c)
}

fn lock() -> Result<File> {
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(root())?;
    let f = File::options()
        .create(true)
        .append(true)
        .open(root().join(".lock"))?;
    f.lock()?;
    Ok(f)
}

pub fn update(change: impl FnOnce(&mut Value) -> Result<()>) -> Result<()> {
    let _lock = lock()?;
    let mut c = config()?;
    change(&mut c)?;
    let mut out = NamedTempFile::new_in(root())?;
    writeln!(out, "{}", serde_json::to_string_pretty(&c)?)?;
    out.persist(root().join("config.json"))?;
    Ok(())
}

pub fn logging(c: &Value) -> bool {
    c["logHistory"] != false
}

fn lines() -> io::Result<String> {
    match fs::read_to_string(root().join("history.jsonl")) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(String::new()),
        r => r,
    }
}

pub fn record(entries: &[Value]) -> Result<()> {
    if entries.is_empty() {
        return Ok(());
    }
    let _lock = lock()?;
    if !logging(&config()?) {
        return Ok(());
    }
    let old = lines()?;
    let mut file = NamedTempFile::new_in(root())?;
    let mut out = io::BufWriter::new(&mut file);
    let keep: Vec<_> = old
        .lines()
        .rev()
        .take(LIMIT.saturating_sub(entries.len()))
        .collect();
    for line in keep.into_iter().rev() {
        writeln!(out, "{line}")?;
    }
    let date = glib::DateTime::now_local()?.format_iso8601()?;
    for entry in &entries[entries.len().saturating_sub(LIMIT)..] {
        let mut entry = entry.clone();
        entry["date"] = date.as_str().into();
        writeln!(out, "{entry}")?;
    }
    out.flush()?;
    drop(out);
    file.persist(root().join("history.jsonl"))?;
    Ok(())
}

pub fn history() -> Result<Vec<Value>> {
    Ok(lines()?
        .lines()
        .rev()
        .take(LIMIT)
        .filter_map(|s| serde_json::from_str::<Value>(s).ok())
        .filter(|e| e["url"].is_string())
        .collect())
}

pub fn clear() -> Result<()> {
    let _lock = lock()?;
    match fs::remove_file(root().join("history.jsonl")) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
        r => Ok(r?),
    }
}

pub fn compile(pattern: &str) -> Result<pcre2::bytes::Regex> {
    Ok(pcre2::bytes::RegexBuilder::new()
        .caseless(true)
        .utf(true)
        .build(pattern)?)
}

pub fn web(url: &str) -> bool {
    ["https://", "http://"].iter().any(|prefix| {
        url.get(..prefix.len())
            .is_some_and(|s| s.eq_ignore_ascii_case(prefix))
    })
}

pub fn escape(s: &str) -> String {
    let mut result = String::new();
    for c in s.chars() {
        if r"()[]{}?*+-|^$\.&~# ".contains(c) || c.is_ascii_whitespace() {
            result.push('\\')
        }
        result.push(c)
    }
    result
}

#[test]
fn bounded_private_history() {
    use std::os::unix::fs::PermissionsExt;
    let tmp = tempfile::tempdir().unwrap();
    env::set_var("SWITCHYARD_HOME", tmp.path());
    fs::copy("config.json", root().join("config.json")).unwrap();
    let entries: Vec<_> = (0..5003)
        .map(|i| serde_json::json!({"url":format!("https://example.com/{i}")}))
        .collect();
    record(&entries).unwrap();
    let log = history().unwrap();
    assert_eq!(log.len(), LIMIT);
    assert_eq!(log.last().unwrap()["url"], "https://example.com/3");
    assert_eq!(
        fs::metadata(root().join("history.jsonl"))
            .unwrap()
            .permissions()
            .mode()
            & 0o777,
        0o600
    );
}
