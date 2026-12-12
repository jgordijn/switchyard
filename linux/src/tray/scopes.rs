use std::ffi::{c_char, c_void, CStr, CString};
use switchyard::escape;

#[link(name = "psl")]
extern "C" {
    fn psl_builtin() -> *const c_void;
    fn psl_registrable_domain(psl: *const c_void, host: *const c_char) -> *const c_char;
}

fn domain(host: &str) -> Option<String> {
    if host.contains(':') || host.chars().all(|c| c.is_ascii_digit() || c == '.') {
        return None;
    }
    let name = CString::new(host).ok()?;
    // libpsl returns a suffix of name. Copy it before name goes out of scope.
    unsafe {
        let ptr = psl_registrable_domain(psl_builtin(), name.as_ptr());
        (!ptr.is_null()).then(|| CStr::from_ptr(ptr).to_string_lossy().into_owned())
    }
}

fn parse(url: &str) -> Option<(String, String)> {
    let u = glib::Uri::parse(url, glib::UriFlags::ENCODED).ok()?;
    let host = u.host()?.to_lowercase();
    if host.is_empty() || u.userinfo().is_some() || host.contains('\\') {
        return None;
    }
    let host = if host.contains(':') {
        format!("[{host}]")
    } else {
        host
    };
    Some((host, u.path().split('/').nth(1).unwrap_or_default().into()))
}

pub fn group(url: &str) -> String {
    parse(url)
        .map(|(h, _)| domain(&h).unwrap_or(h))
        .unwrap_or_else(|| "Overig".into())
}

pub fn options(url: &str) -> Vec<(String, String)> {
    if url.is_empty() {
        return vec![];
    }
    let mut opts = vec![(
        "Alleen deze exacte URL".into(),
        format!(r"(?-i:^{}\Z)", escape(url)),
    )];
    let Some((host, segment)) = parse(url) else {
        return opts;
    };
    let prefix = format!("^https?://{}(?::[0-9]+)?", escape(&host));
    let end = "(?:[/?#]|$)";
    if !segment.is_empty() {
        opts.push((
            format!("{host}/{segment}/…"),
            format!("{prefix}/{}{end}", escape(&segment)),
        ))
    }
    opts.push((format!("Alleen {host}"), format!("{prefix}{end}")));
    if let Some(base) = domain(&host).filter(|s| s.contains('.')) {
        opts.push((
            format!("{base} en alle subdomeinen"),
            format!(
                r"^https?://(?:[a-z0-9_-]+\.)*{}(?::[0-9]+)?{end}",
                escape(&base)
            ),
        ));
    }
    opts
}
