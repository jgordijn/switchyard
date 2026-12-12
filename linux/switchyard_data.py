"""Private, bounded Switchyard history and shared rule storage."""

import ctypes
import fcntl
import json
import os
import re
import tempfile
from contextlib import contextmanager
from datetime import datetime
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(os.environ.get("SWITCHYARD_HOME", Path.home() / ".config/switchyard"))
CONFIG = ROOT / "config.json"
LOG = ROOT / "history.jsonl"
LIMIT = 5000


@contextmanager
def locked():
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (ROOT / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def replace(path, text):
    with tempfile.NamedTemporaryFile("w", dir=ROOT, delete=False) as out:
        try:
            out.write(text)
            out.flush()
            os.replace(out.name, path)
        finally:
            Path(out.name).unlink(missing_ok=True)


def config():
    data = json.loads(CONFIG.read_text())
    if not isinstance(data, dict) or not isinstance(data.get("rules"), list):
        raise ValueError("Ongeldige configuratie")
    return data


def update(change):
    with locked():
        data = config()
        change(data)
        replace(CONFIG, json.dumps(data, ensure_ascii=False, indent=2) + "\n")


def record(entries):
    if not entries:
        return
    with locked():
        if not config().get("logHistory", True):
            return
        lines = LOG.read_text().splitlines() if LOG.exists() else []
        lines.extend(
            json.dumps(dict(date=datetime.now().astimezone().isoformat(), **e))
            for e in entries
        )
        replace(LOG, "\n".join(lines[-LIMIT:]) + "\n")


def clear():
    with locked():
        LOG.unlink(missing_ok=True)


def history():
    try:
        lines = LOG.read_text().splitlines()
    except FileNotFoundError:
        return []
    entries = []
    for line in reversed(lines[-LIMIT:]):
        try:
            e = json.loads(line)
            if isinstance(e, dict) and isinstance(e.get("url"), str):
                entries.append(e)
        except ValueError:
            continue
    return entries


psl = ctypes.CDLL("libpsl.so.5")
psl.psl_builtin.restype = ctypes.c_void_p
psl.psl_registrable_domain.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
psl.psl_registrable_domain.restype = ctypes.c_char_p


def domain(host):
    if not host or ":" in host or re.fullmatch(r"[0-9.]+", host):
        return host
    result = psl.psl_registrable_domain(psl.psl_builtin(), host.encode())
    return result.decode() if result else ""


def scopes(url):
    options = [("Alleen deze exacte URL", "(?-i:^" + re.escape(url) + r"\Z)")]
    try:
        u = urlsplit(url)
        host = u.hostname
        if not host or u.username is not None or "\\" in u.netloc:
            return options
        host = f"[{host}]" if ":" in host else host
        prefix = r"^https?://" + re.escape(host) + r"(?::[0-9]+)?"
        end = r"(?:[/?#]|$)"
        segment = u.path.split("/")[1] if u.path.startswith("/") else ""
        if segment:
            options.append(
                (host + "/" + segment + "/…", prefix + "/" + re.escape(segment) + end)
            )
        options.append(("Alleen " + host, prefix + end))
        base = domain(host)
        if base and "." in base and not re.fullmatch("[0-9.]+", base):
            options.append(
                (
                    base + " en alle subdomeinen",
                    r"^https?://(?:[a-z0-9_-]+\.)*"
                    + re.escape(base)
                    + r"(?::[0-9]+)?"
                    + end,
                )
            )
    except ValueError:
        pass
    return options
