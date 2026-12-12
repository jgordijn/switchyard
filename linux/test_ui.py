import os
import shutil
import subprocess
import tempfile

tmp = tempfile.TemporaryDirectory()
os.environ["SWITCHYARD_HOME"] = tmp.name
import switchyard_ui as ui
from switchyard_ui import GLib, Gtk, data

shutil.copy("config.json", data.CONFIG)
w = ui.History()
assert len(w.model) == 0
url = "https://foo.example.co.uk/TAB/1?x=ABC#test"
data.record(
    [
        dict(url=url, name="Omarchy", openerName="Coffee Corner", openerSource="focus"),
        dict(
            url="https://tableau.hyphae.nl/TAB/73",
            rule="Tableau-kaarten",
            name="Tableau",
        ),
    ]
)
w.refresh()
assert len(w.model) == 2
assert w.model[0][1] == "Onbekend"
w.search.set_text("coffee")
w.render()
assert len(w.model) == 1 and w.model[0][1] == "≈ Coffee Corner"
w.search.set_text("")
w.render()
w.unmatched.set_active(True)
assert len(w.model) == 1
w.group.set_active(True)
assert w.model[0][0] == "example.co.uk"
w.view.expand_all()
w.view.set_cursor(Gtk.TreePath.new_from_string("0:0"))
assert w.selected() == url


def fill():
    d = next(x for x in Gtk.Window.list_toplevels() if isinstance(x, ui.RuleDialog))
    assert len(d.options) == 4
    d.scope.set_active(1)
    assert d.target.set_active_id("hyphae-tableau.desktop")
    assert d.save.get_sensitive()
    d.response(Gtk.ResponseType.OK)
    return False


GLib.idle_add(fill)
w.view.row_activated(Gtk.TreePath.new_from_string("0:0"), w.view.get_column(0))
assert len(w.list) == 2


def route(link):
    return subprocess.check_output(["./switchyard", "--test", link], text=True).strip()


assert route(url) == "hyphae-tableau.desktop"
assert route("https://foo.example.co.uk/TABz/1") == "omarchy-launch-browser"
w.modify(0)
assert route(url) == "omarchy-launch-browser"
w.modify(1)
assert data.config()["rules"][0]["name"] == "Tableau-kaarten"


def edit():
    d = next(x for x in Gtk.Window.list_toplevels() if isinstance(x, ui.RuleDialog))
    assert d.rule() == data.config()["rules"][1]
    d.name.set_text("Gewijzigd")
    d.target.set_active_id("omarchy-browser.desktop")
    d.scope.set_active(len(d.options))
    d.buffer.set_text("[")
    assert not d.save.get_sensitive()
    d.buffer.set_text("^https://foo[.]example/\n^https://bar[.]example/")
    assert d.save.get_sensitive()
    d.response(Gtk.ResponseType.OK)
    return False


GLib.idle_add(edit)
w.rules.row_activated(Gtk.TreePath.new_from_string("1"), w.rules.get_column(1))
first, second = data.config()["rules"]
assert first == data.json.loads(open("config.json").read())["rules"][0]
assert second["name"] == "Gewijzigd" and second["enabled"] is False
assert (
    second["target"]["app"] == "omarchy-browser.desktop"
    and len(second["patterns"]) == 2
)
d = ui.RuleDialog(w, existing=first)
assert d.rule() == first
d.destroy()
w.logging.set_active(False)
assert data.config()["logHistory"] == False
data.record([dict(url=url)])
assert len(data.history()) == 2
w.logging.set_active(True)
data.clear()
assert not data.history()
assert w.hide_on_delete() and not w.is_visible()
w.present()
w.refresh()
assert len(w.model) == 0
assert w.emit("delete-event", None)
assert not w.is_visible()
data.record([dict(url=f"https://example.com/{i}") for i in range(5003)])
assert len(data.history()) == 5000 and data.history()[-1]["url"].endswith("/3")
assert data.LOG.stat().st_mode & 0o777 == 0o600
print("OK")
