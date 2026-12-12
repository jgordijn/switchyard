"""Identify the calling window before Switchyard changes focus."""

import json
import os
import subprocess
from pathlib import Path

from gi.repository import Gio


def ancestors():
    pid = os.getppid()
    for _ in range(32):
        if pid < 2:
            return
        yield pid
        try:
            stat = Path(f"/proc/{pid}/stat").read_text()
            pid = int(stat.rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            return


def display_name(identity):
    keys = {
        identity.casefold(),
        identity.split(".")[-1].casefold(),
        identity.removesuffix("-desktop").casefold(),
    }
    for app in Gio.AppInfo.get_all():
        app_id = app.get_id() or ""
        if app_id.removesuffix(".desktop").casefold() in keys:
            return app.get_display_name()
        wm = getattr(app, "get_startup_wm_class", lambda: None)()
        if wm and wm.casefold() in keys:
            return app.get_display_name()
    return identity


def hypr(command):
    return json.loads(
        subprocess.check_output(
            ["hyprctl", "-j", command], timeout=0.35, stderr=subprocess.DEVNULL
        )
    )


def detect():
    if not os.getenv("HYPRLAND_INSTANCE_SIGNATURE"):
        return {}
    try:
        by_pid = {
            c["pid"]: c for c in hypr("clients") if c.get("class") and c.get("pid")
        }
        window = next((by_pid[pid] for pid in ancestors() if pid in by_pid), None)
        method = "process" if window else "focus"
        if not window:
            window = hypr("activewindow")
        identity = window.get("class") or window.get("initialClass")
        if identity:
            return dict(
                opener=identity, openerName=display_name(identity), openerSource=method
            )
    except (OSError, ValueError, AttributeError, TypeError, subprocess.SubprocessError):
        pass
    return {}
