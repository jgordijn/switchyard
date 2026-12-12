import re
from datetime import datetime
from urllib.parse import urlsplit

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gio, GLib, Gtk, Pango

import switchyard_data as data

DEFAULT = "omarchy-browser.desktop"


def button(label, callback, primary=False):
    b = Gtk.Button(label=label)
    b.connect("clicked", callback)
    if primary:
        b.get_style_context().add_class("suggested-action")
    return b


def pack(box, widget, grow=False):
    box.pack_start(widget, grow, grow, 0)
    return widget


def row(parent):
    return pack(parent, Gtk.Box(spacing=10))


def label(text):
    return Gtk.Label(label=text, xalign=0, wrap=True)


def ask(parent, title, action):
    d = Gtk.MessageDialog(transient_for=parent, modal=True, text=title)
    d.add_button("Annuleren", Gtk.ResponseType.CANCEL)
    d.add_button(action, Gtk.ResponseType.OK).get_style_context().add_class(
        "destructive-action"
    )
    ok = d.run() == Gtk.ResponseType.OK
    d.destroy()
    return ok


def apps():
    return {
        DEFAULT: "Standaardbrowser van Omarchy",
        **{
            a.get_id(): a.get_display_name()
            for a in sorted(
                Gio.AppInfo.get_all(), key=lambda a: a.get_display_name().casefold()
            )
            if a.get_id()
            and a.get_id() != DEFAULT
            and a.should_show()
            and a.supports_uris()
        },
    }


def table(box, model, columns):
    scroll = pack(box, Gtk.ScrolledWindow(), True)
    scroll.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
    view = Gtk.TreeView(model=model, enable_search=False)
    scroll.add(view)
    for i, (name, width) in enumerate(columns):
        cell = Gtk.CellRendererText(ypad=9, xpad=8, ellipsize=Pango.EllipsizeMode.END)
        col = Gtk.TreeViewColumn(name, cell, text=i)
        col.set_sizing(Gtk.TreeViewColumnSizing.FIXED)
        col.set_fixed_width(abs(width))
        col.set_expand(width < 0)
        col.set_resizable(True)
        view.append_column(col)
    return view


class RuleDialog(Gtk.Dialog):
    def __init__(self, parent, url="", existing=None):
        editing = existing is not None
        super().__init__(
            title="Regel wijzigen" if editing else "Regel maken",
            transient_for=parent,
            modal=True,
            default_width=560,
        )
        self.add_button("Annuleren", Gtk.ResponseType.CANCEL)
        self.save = self.add_button(
            "Wijzigingen opslaan" if editing else "Regel opslaan", Gtk.ResponseType.OK
        )
        self.save.get_style_context().add_class("suggested-action")
        box = self.get_content_area()
        box.set_border_width(18)
        box.set_spacing(10)
        self.original = existing or {}
        self.urls = [e["url"] for e in data.history()]
        patterns = self.original.get("patterns", [])
        if editing:
            try:
                matches = [re.compile(p, re.IGNORECASE | re.ASCII) for p in patterns]
                url = next(
                    (u for u in self.urls if any(p.search(u) for p in matches)), ""
                )
            except re.error:
                pass
        self.url = url
        self.options = data.scopes(url) if url else []
        pack(box, label("Naam van de regel"))
        self.name = pack(box, Gtk.Entry(text=self.original.get("name", "")))
        if url:
            pack(box, label("Voorbeeldlink uit je geschiedenis"))
            pack(box, Gtk.Entry(text=url, editable=False))
        pack(box, label("Toepassen op"))
        self.scope = pack(box, Gtk.ComboBoxText())
        active = len(self.options) if editing else 0
        for i, (title, pattern) in enumerate(self.options):
            self.scope.append_text(title if len(title) < 65 else title[:62] + "…")
            if patterns == [pattern]:
                active = i
        self.scope.append_text("Eigen patroon (regex)")
        self.scope.set_active(active)
        self.custom = pack(
            box, Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        )
        pack(
            self.custom,
            label("Eén reguliere expressie per regel. Eén overeenkomst is voldoende."),
        )
        scroll = pack(self.custom, Gtk.ScrolledWindow(min_content_height=88))
        editor = Gtk.TextView(
            monospace=True,
            wrap_mode=Gtk.WrapMode.CHAR,
            left_margin=8,
            right_margin=8,
            top_margin=6,
        )
        scroll.add(editor)
        self.buffer = editor.get_buffer()
        self.buffer.set_text(
            "\n".join(patterns or [self.options[0][1] if self.options else ""])
        )
        pack(box, label("Openen met"))
        self.target = pack(box, Gtk.ComboBoxText())
        choices = apps()
        current = self.original.get("target", {}).get("app")
        if current and current not in choices:
            choices[current] = current + " (niet beschikbaar)"
        for key, name in choices.items():
            self.target.append(key, name)
        if current:
            self.target.set_active_id(current)
        self.hint = pack(box, label(""))
        if not editing:
            pack(
                box,
                label(
                    "De nieuwe regel komt bovenaan. De eerste passende regel bepaalt de bestemming."
                ),
            )
        self.scope.connect("changed", self.preview)
        self.target.connect("changed", self.preview)
        self.buffer.connect("changed", self.preview)
        self.show_all()
        self.preview()

    def patterns(self):
        index = self.scope.get_active()
        if index < len(self.options):
            return [self.options[index][1]]
        text = self.buffer.get_text(*self.buffer.get_bounds(), False)
        return [p for p in text.splitlines() if p.strip()]

    def preview(self, *_):
        self.custom.set_visible(self.scope.get_active() == len(self.options))
        self.name.set_placeholder_text(self.suggestion())
        self.save.set_sensitive(False)
        try:
            matches = [re.compile(p, re.IGNORECASE | re.ASCII) for p in self.patterns()]
        except (re.error, OverflowError, RecursionError) as error:
            self.hint.set_text("Ongeldig patroon: " + str(error))
            return
        if not matches:
            self.hint.set_text("Vul ten minste één patroon in.")
            return
        count = sum(any(p.search(u) for p in matches) for u in self.urls)
        self.hint.set_text(f"Passende links in je geschiedenis: {count}")
        self.save.set_sensitive(bool(self.target.get_active_id()))

    def suggestion(self):
        index = self.scope.get_active()
        title = self.options[index][0] if index < len(self.options) else "Eigen patroon"
        if index == 0 and self.url:
            title = urlsplit(self.url).hostname or "Exacte URL"
        return title[:80] + " → " + (self.target.get_active_text() or "…")

    def rule(self):
        result = dict(self.original) if self.original else {"enabled": True}
        result.update(
            name=self.name.get_text().strip() or self.suggestion(),
            patterns=self.patterns(),
            target=dict(result.get("target", {}), app=self.target.get_active_id()),
        )
        return result


class History(Gtk.Window):
    def __init__(self):
        super().__init__(title="Switchyard", default_width=950, default_height=550)
        self.connect("delete-event", lambda *_: self.hide_on_delete())
        self.connect(
            "key-press-event",
            lambda w, e: self.hide_on_delete() if e.keyval == 65307 else False,
        )
        self.book = Gtk.Notebook()
        self.add(self.book)
        page = Gtk.Box(
            orientation=Gtk.Orientation.VERTICAL, spacing=12, border_width=16
        )
        self.book.append_page(page, label("Geschiedenis"))
        bar = row(page)
        self.search = pack(
            bar, Gtk.SearchEntry(placeholder_text="Zoek op link, app of regel"), True
        )
        self.group = pack(bar, Gtk.CheckButton(label="Per domein"))
        self.unmatched = pack(bar, Gtk.CheckButton(label="Alleen zonder regel"))
        self.model = Gtk.TreeStore(str, str, str, str, str, str)
        self.view = table(
            page,
            self.model,
            [
                ("Link", -215),
                ("Vanuit", 148),
                ("Bestemming", 130),
                ("Regel", 145),
                ("Datum en tijd", 144),
            ],
        )
        self.view.set_tooltip_column(0)
        source_header = Gtk.Label(label="Vanuit")
        source_header.set_tooltip_text(
            "≈ betekent dat Switchyard alleen het actieve venster kon achterhalen."
        )
        source_header.show()
        self.view.get_column(1).set_widget(source_header)
        self.view.connect("row-activated", self.activate)
        actions = row(page)
        self.status = pack(actions, label(""), True)
        self.make = pack(actions, button("Regel maken…", self.create, True))
        self.view.get_selection().connect(
            "changed", lambda *_: self.make.set_sensitive(bool(self.selected()))
        )
        pack(page, Gtk.Separator())
        footer = row(page)
        self.logging = pack(footer, Gtk.CheckButton(label="Geschiedenis bijhouden"))
        self.logging.connect("clicked", self.toggle_logging)
        pack(
            footer,
            label("Maximaal 5.000 volledige links, alleen op dit apparaat."),
            True,
        )
        pack(footer, button("Wissen…", self.clear))
        self.search.connect("search-changed", self.render)
        for check in (self.group, self.unmatched):
            check.connect("toggled", self.render)
        rules = Gtk.Box(
            orientation=Gtk.Orientation.VERTICAL, spacing=12, border_width=16
        )
        self.book.append_page(rules, label("Regels"))
        pack(
            rules,
            label(
                "De eerste ingeschakelde regel die past, bepaalt waar de link opent."
            ),
        )
        self.list = Gtk.ListStore(str, str, str)
        self.rules = table(
            rules, self.list, [("Status", 110), ("Regel", -320), ("Bestemming", 260)]
        )
        controls = row(rules)
        self.edit = pack(
            controls, button("Wijzigen…", lambda _: self.modify("edit"), True)
        )
        self.edit.set_sensitive(False)
        self.rules.get_selection().connect(
            "changed",
            lambda sel: self.edit.set_sensitive(sel.get_selected()[1] is not None),
        )
        self.rules.connect("row-activated", lambda *_: self.modify("edit"))
        for text, op in [
            ("Omhoog", -1),
            ("Omlaag", 1),
            ("Aan / uit", 0),
            ("Verwijderen…", None),
        ]:
            pack(controls, button(text, lambda _, op=op: self.modify(op)))
        self.stamp = None
        self.busy = False
        self.entries = []
        self.show_all()
        self.refresh()
        GLib.timeout_add_seconds(1, self.refresh)

    def refresh(self):
        if not self.is_visible() or self.busy:
            return True
        try:
            stamp = tuple(
                p.stat().st_mtime_ns if p.exists() else None
                for p in (data.LOG, data.CONFIG)
            )
            if stamp == self.stamp:
                return True
            settings = data.config()
            self.busy = True
            self.logging.set_active(settings.get("logHistory", True))
            self.entries = data.history()
            self.render()
            if not self.stamp or stamp[1] != self.stamp[1]:
                self.snapshot = settings["rules"]
                names = apps()
                self.list.clear()
                for r in self.snapshot:
                    key = r["target"]["app"]
                    self.list.append(
                        [
                            "Aan" if r.get("enabled", True) else "Uit",
                            r.get("name") or key,
                            names.get(key, key),
                        ]
                    )
            self.stamp = stamp
        except (OSError, ValueError, TypeError, KeyError) as exc:
            self.status.set_text("Controleer de configuratie: " + str(exc))
        finally:
            self.busy = False
        return True

    def render(self, *_):
        query = self.search.get_text().casefold()
        previous = self.selected()
        self.model.clear()
        groups = {}
        count = 0
        for e in self.entries:
            url, name, rule = e["url"], e.get("name", ""), e.get("rule") or ""
            if self.unmatched.get_active() and rule:
                continue
            source = e.get("openerName") or e.get("opener") or "Onbekend"
            if e.get("openerSource") == "focus":
                source = "≈ " + source
            if query not in (url + " " + name + " " + rule + " " + source).casefold():
                continue
            parent = None
            if self.group.get_active():
                try:
                    host = urlsplit(url).hostname or ""
                    key = data.domain(host) or host
                except ValueError:
                    key = "Overig"
                if key not in groups:
                    groups[key] = self.model.append(None, [key, "", "", "", "", ""])
                parent = groups[key]
            when = (
                datetime.fromisoformat(e["date"])
                .astimezone()
                .strftime("%d-%m %H:%M:%S")
            )
            it = self.model.append(parent, [url, source, name, rule or "—", when, url])
            if previous == url:
                self.view.expand_to_path(self.model.get_path(it))
                self.view.get_selection().select_iter(it)
                previous = None
            count += 1
        self.make.set_sensitive(bool(self.selected()))
        self.status.set_text(
            f"{count} links   ·   Dubbelklik op een link om een regel te maken."
            if count
            else (
                "Geen resultaten."
                if self.entries
                else "Links die je via Switchyard opent, verschijnen hier."
            )
        )

    def selected(self):
        model, it = self.view.get_selection().get_selected()
        return model[it][5] if it else None

    def activate(self, view, path, column):
        if self.model[path][5]:
            self.create(None)
        elif view.row_expanded(path):
            view.collapse_row(path)
        else:
            view.expand_row(path, False)

    def change(self, fn):
        try:
            fn()
        except (OSError, ValueError, TypeError, KeyError) as exc:
            d = Gtk.MessageDialog(
                transient_for=self,
                modal=True,
                text=str(exc),
                buttons=Gtk.ButtonsType.CLOSE,
            )
            d.run()
            d.destroy()
        self.stamp = None
        self.refresh()

    def create(self, _):
        url = self.selected()
        if not url:
            return
        d = RuleDialog(self, url)
        if d.run() == Gtk.ResponseType.OK:
            rule = d.rule()
            self.change(lambda: data.update(lambda c: c["rules"].insert(0, rule)))
            self.book.set_current_page(1)
            self.rules.set_cursor(0)
        d.destroy()

    def toggle_logging(self, _):
        if not self.busy:
            self.change(
                lambda: data.update(
                    lambda c: c.update(logHistory=self.logging.get_active())
                )
            )

    def clear(self, _):
        if ask(
            self, "Alle opgeslagen links wissen? Je regels blijven bewaard.", "Wissen"
        ):
            self.change(data.clear)

    def modify(self, op):
        model, it = self.rules.get_selection().get_selected()
        if not it:
            return
        idx = model.get_path(it).get_indices()[0]
        snapshot = self.snapshot
        if op is None and not ask(self, "Deze regel verwijderen?", "Verwijderen"):
            return
        if op == "edit":
            dialog = RuleDialog(self, existing=snapshot[idx])
            try:
                if dialog.run() != Gtk.ResponseType.OK:
                    return
                replacement = dialog.rule()
            finally:
                dialog.destroy()
        dest = idx + (op if isinstance(op, int) else 0)
        if not 0 <= dest < len(snapshot):
            return

        def apply(c):
            rules = c["rules"]
            if rules != snapshot:
                raise ValueError(
                    "De regels zijn intussen gewijzigd. Probeer het opnieuw."
                )
            if op == "edit":
                rules[idx] = replacement
            elif op is None:
                rules.pop(idx)
            elif op:
                rules.insert(dest, rules.pop(idx))
            else:
                rules[idx]["enabled"] = not rules[idx].get("enabled", True)

        self.change(lambda: data.update(apply))
        if dest < len(self.list):
            self.rules.set_cursor(dest)


window = None


def show(page=0):
    global window
    if window is None:
        window = History()
    window.book.set_current_page(page)
    window.present()
    window.refresh()
