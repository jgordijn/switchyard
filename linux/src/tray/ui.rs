use super::{
    editor::{apps, Editor},
    scopes,
};
use glib::clone;
use gtk::{prelude::*, ResponseType, TreeStore, TreeView};
use serde_json::Value;
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    process::Command,
    rc::Rc,
    time::SystemTime,
};
use switchyard::*;

pub fn label(s: &str) -> gtk::Label {
    gtk::Label::builder().label(s).xalign(0.).wrap(true).build()
}

fn button(bar: &gtk::Box, text: &str, primary: bool) -> gtk::Button {
    let b = gtk::Button::with_label(text);
    if primary {
        b.style_context().add_class("suggested-action")
    }
    bar.add(&b);
    b
}

fn row(page: &gtk::Box) -> gtk::Box {
    let bar = gtk::Box::new(gtk::Orientation::Horizontal, 10);
    page.add(&bar);
    bar
}

fn page(book: &gtk::Notebook, name: &str) -> gtk::Box {
    let p = gtk::Box::new(gtk::Orientation::Vertical, 12);
    p.set_border_width(16);
    book.append_page(&p, Some(&label(name)));
    p
}

fn table(page: &gtk::Box, columns: &[(&str, i32)]) -> (TreeView, TreeStore) {
    let scroll = gtk::ScrolledWindow::new(gtk::Adjustment::NONE, gtk::Adjustment::NONE);
    page.pack_start(&scroll, true, true, 0);
    let model = TreeStore::new(&vec![String::static_type(); columns.len()]);
    let view = TreeView::with_model(&model);
    view.set_enable_search(false);
    view.set_show_expanders(false);
    scroll.add(&view);
    for (i, &(title, width)) in columns.iter().enumerate() {
        let cell = gtk::CellRendererText::builder()
            .ypad(9)
            .xpad(8)
            .ellipsize(gtk::pango::EllipsizeMode::End)
            .build();
        let col = gtk::TreeViewColumn::with_attributes(title, &cell, &[("text", i as i32)]);
        col.set_sizing(gtk::TreeViewColumnSizing::Fixed);
        col.set_fixed_width(width.abs());
        col.set_expand(width < 0);
        col.set_resizable(true);
        view.append_column(&col);
    }
    (view, model)
}

fn ask(parent: &gtk::Window, text: &str, action: &str) -> bool {
    let d = gtk::MessageDialog::new(
        Some(parent),
        gtk::DialogFlags::MODAL,
        gtk::MessageType::Question,
        gtk::ButtonsType::None,
        text,
    );
    d.add_button("Annuleren", ResponseType::Cancel);
    d.add_button(action, ResponseType::Ok)
        .style_context()
        .add_class("destructive-action");
    let ok = d.run() == ResponseType::Ok;
    d.close();
    ok
}

pub fn test_link() {
    let d = gtk::Dialog::with_buttons(
        Some("Switchyard"),
        gtk::Window::NONE,
        gtk::DialogFlags::empty(),
        &[("Sluiten", ResponseType::Close)],
    );
    d.set_default_width(460);
    let page = d.content_area();
    page.set_border_width(18);
    page.set_spacing(12);
    let entry = gtk::Entry::builder()
        .placeholder_text("Plak een link om de bestemming te testen")
        .build();
    page.add(&entry);
    let test = button(&page, "Test zonder te openen", true);
    let result = label("");
    page.add(&result);
    entry.connect_activate(clone!(@weak test=>move |_|test.emit_clicked()));
    test.connect_clicked(move |_| {
        let text = entry.text();
        let url = text.trim();
        if !web(url) {
            result.set_text("Vul een http- of https-link in.");
            return;
        }
        let router = glib::home_dir().join(".local/bin/switchyard");
        match Command::new(router).args(["--test", url]).output() {
            Ok(out) if out.status.success() && out.stderr.is_empty() => {
                let dest = String::from_utf8_lossy(&out.stdout);
                let title = match dest.trim() {
                    BROWSER => "Standaardbrowser van Omarchy",
                    "hyphae-tableau.desktop" => "Tableau",
                    s => s,
                };
                result.set_text(&format!("Bestemming → {title}"))
            }
            _ => result.set_text("Controleer de regels in config.json."),
        }
    });
    d.show_all();
    d.run();
    d.close();
}
#[derive(Clone, Copy)]
enum Action {
    Edit,
    Up,
    Down,
    Toggle,
    Delete,
}

type Stamp = [Option<SystemTime>; 2];
struct History {
    window: gtk::Window,
    book: gtk::Notebook,
    search: gtk::SearchEntry,
    group: gtk::CheckButton,
    unmatched: gtk::CheckButton,
    view: TreeView,
    model: TreeStore,
    status: gtk::Label,
    make: gtk::Button,
    logging: gtk::CheckButton,
    rules: TreeView,
    list: TreeStore,
    entries: RefCell<Vec<Value>>,
    snapshot: RefCell<Vec<Value>>,
    stamp: Cell<Option<Stamp>>,
    busy: Cell<bool>,
}

impl History {
    fn new() -> Rc<Self> {
        let window = gtk::Window::builder()
            .title("Switchyard")
            .default_width(950)
            .default_height(550)
            .build();
        window.connect_delete_event(|w, _| {
            w.hide();
            glib::Propagation::Stop
        });
        window.connect_key_press_event(|w, e| {
            if e.keyval() == gtk::gdk::keys::constants::Escape {
                w.hide();
                glib::Propagation::Stop
            } else {
                glib::Propagation::Proceed
            }
        });
        let book = gtk::Notebook::new();
        window.add(&book);
        let p = page(&book, "Geschiedenis");
        let bar = row(&p);
        let search = gtk::SearchEntry::builder()
            .placeholder_text("Zoek op link, app of regel")
            .build();
        bar.pack_start(&search, true, true, 0);
        let group = gtk::CheckButton::with_label("Per domein");
        let unmatched = gtk::CheckButton::with_label("Alleen zonder regel");
        bar.add(&group);
        bar.add(&unmatched);
        let (view, model) = table(
            &p,
            &[
                ("Link", -215),
                ("Vanuit", 148),
                ("Bestemming", 130),
                ("Regel", 145),
                ("Datum en tijd", 144),
            ],
        );
        view.set_tooltip_column(0);
        let source = label("Vanuit");
        source.set_tooltip_text(Some(
            "≈ betekent dat Switchyard alleen het actieve venster kon achterhalen.",
        ));
        source.show();
        view.column(1).unwrap().set_widget(Some(&source));
        let bar = row(&p);
        let status = label("");
        bar.pack_start(&status, true, true, 0);
        let make = button(&bar, "Regel maken…", true);
        p.add(&gtk::Separator::new(gtk::Orientation::Horizontal));
        let bar = row(&p);
        let logging = gtk::CheckButton::with_label("Geschiedenis bijhouden");
        bar.add(&logging);
        bar.pack_start(
            &label("Maximaal 5.000 volledige links, alleen op dit apparaat."),
            true,
            true,
            0,
        );
        let clear_button = button(&bar, "Wissen…", false);
        let p = page(&book, "Regels");
        p.add(&label(
            "De eerste ingeschakelde regel die past, bepaalt waar de link opent.",
        ));
        let (rules, list) = table(&p, &[("Status", 110), ("Regel", -320), ("Bestemming", 260)]);
        let bar = row(&p);
        let h = Rc::new(Self {
            window,
            book,
            search,
            group,
            unmatched,
            view,
            model,
            status,
            make,
            logging,
            rules,
            list,
            entries: RefCell::default(),
            snapshot: RefCell::default(),
            stamp: Cell::new(None),
            busy: Cell::new(false),
        });
        for (title, action) in [
            ("Wijzigen…", Action::Edit),
            ("Omhoog", Action::Up),
            ("Omlaag", Action::Down),
            ("Aan / uit", Action::Toggle),
            ("Verwijderen…", Action::Delete),
        ] {
            let b = button(&bar, title, matches!(action, Action::Edit));
            b.set_sensitive(false);
            h.rules.selection().connect_changed(
                clone!(@weak b=>move |sel|b.set_sensitive(sel.selected().is_some())),
            );
            b.connect_clicked(clone!(@weak h=>move |_|h.modify(action)));
        }
        h.rules
            .connect_row_activated(clone!(@weak h=>move |_,_,_|h.modify(Action::Edit)));
        h.search
            .connect_search_changed(clone!(@weak h=>move |_|h.render()));
        for check in [&h.group, &h.unmatched] {
            check.connect_toggled(clone!(@weak h=>move |_|h.render()));
        }
        h.view
            .selection()
            .connect_changed(clone!(@weak h=>move |_|h.make.set_sensitive(h.selected().is_some())));
        h.view.connect_row_activated(clone!(@weak h=>move |v,path,_|{
 if v.row_expanded(path){v.collapse_row(path);}else if !v.expand_row(path,false){h.create();}
 }));
        h.make.connect_clicked(clone!(@weak h=>move |_|h.create()));
        h.logging.connect_toggled(clone!(@weak h=>move |b|{
        if !h.busy.get(){h.change(update(|c|{c["logHistory"]=b.is_active().into();Ok(())}));}
        }));
        clear_button.connect_clicked(clone!(@weak h=>move |_|{
 if ask(&h.window,"Alle opgeslagen links wissen? Je regels blijven bewaard.","Wissen"){h.change(clear());}
 }));
        glib::timeout_add_seconds_local(
            1,
            clone!(@weak h=>@default-return glib::ControlFlow::Break,move ||{h.refresh();glib::ControlFlow::Continue}),
        );
        h
    }

    fn refresh(&self) {
        if !self.window.is_visible() || self.busy.replace(true) {
            return;
        }
        if let Err(e) = self.reload() {
            self.status
                .set_text(&format!("Controleer de configuratie: {e}"))
        }
        self.busy.set(false);
    }

    fn reload(&self) -> anyhow::Result<()> {
        let stamp = ["history.jsonl", "config.json"]
            .map(|p| root().join(p).metadata().and_then(|m| m.modified()).ok());
        if self.stamp.get() == Some(stamp) {
            return Ok(());
        }
        let settings = config()?;
        self.logging.set_active(logging(&settings));
        *self.entries.borrow_mut() = history()?;
        self.render();
        if self.stamp.get().is_none_or(|old| old[1] != stamp[1]) {
            let names: HashMap<_, _> = apps().into_iter().collect();
            self.list.clear();
            let rules = settings["rules"].as_array().unwrap();
            for r in rules {
                let key = r["target"]["app"].as_str().unwrap_or("Onbekend");
                let name = r["name"].as_str().filter(|s| !s.is_empty()).unwrap_or(key);
                let target = names.get(key).map_or(key, String::as_str);
                let on = if r["enabled"] == false { "Uit" } else { "Aan" };
                self.list
                    .insert_with_values(None, None, &[(0, &on), (1, &name), (2, &target)]);
            }
            *self.snapshot.borrow_mut() = rules.clone();
        }
        self.stamp.set(Some(stamp));
        Ok(())
    }

    fn selected(&self) -> Option<String> {
        let (m, it) = self.view.selection().selected()?;
        if m.iter_has_child(&it) {
            return None;
        }
        m.value(&it, 0).get().ok()
    }

    fn render(&self) {
        let query = self.search.text().to_lowercase();
        let mut previous = self.selected();
        self.model.clear();
        self.view.set_show_expanders(self.group.is_active());
        let mut groups = HashMap::new();
        let mut count = 0;
        let entries = self.entries.borrow();
        for e in entries.iter() {
            let url = e["url"].as_str().unwrap();
            let name = e["name"].as_str().unwrap_or_default();
            let rule = e["rule"].as_str().unwrap_or_default();
            if self.unmatched.is_active() && !rule.is_empty() {
                continue;
            }
            let mut source = e["openerName"]
                .as_str()
                .or_else(|| e["opener"].as_str())
                .unwrap_or("Onbekend")
                .to_owned();
            if e["openerSource"] == "focus" {
                source.insert_str(0, "≈ ")
            }
            if !query.is_empty()
                && !format!("{url} {name} {rule} {source}")
                    .to_lowercase()
                    .contains(&query)
            {
                continue;
            }
            let parent = if self.group.is_active() {
                let key = scopes::group(url);
                Some(
                    &*groups
                        .entry(key.clone())
                        .or_insert_with(|| self.model.insert_with_values(None, None, &[(0, &key)])),
                )
            } else {
                None
            };
            let when = glib::DateTime::from_iso8601(e["date"].as_str().unwrap_or_default(), None)
                .and_then(|d| d.to_local())
                .and_then(|d| d.format("%d-%m %H:%M:%S"))
                .unwrap_or_default();
            let rule = if rule.is_empty() { "—" } else { rule };
            let it = self.model.insert_with_values(
                parent,
                None,
                &[(0, &url), (1, &source), (2, &name), (3, &rule), (4, &when)],
            );
            if previous.as_deref() == Some(url) {
                self.view.expand_to_path(&self.model.path(&it).unwrap());
                self.view.selection().select_iter(&it);
                previous = None;
            }
            count += 1;
        }
        self.make.set_sensitive(self.selected().is_some());
        self.status.set_text(&if count > 0 {
            format!("{count} links   ·   Dubbelklik op een link om een regel te maken.")
        } else if entries.is_empty() {
            "Links die je via Switchyard opent, verschijnen hier.".into()
        } else {
            "Geen resultaten.".into()
        });
    }

    fn change(&self, result: anyhow::Result<()>) -> bool {
        if let Err(e) = &result {
            let d = gtk::MessageDialog::new(
                Some(&self.window),
                gtk::DialogFlags::MODAL,
                gtk::MessageType::Error,
                gtk::ButtonsType::Close,
                &e.to_string(),
            );
            d.run();
            d.close();
        }
        self.stamp.set(None);
        self.refresh();
        result.is_ok()
    }

    fn select(&self, index: usize) {
        self.book.set_current_page(Some(1));
        if let Some(it) = self.list.iter_nth_child(None, index as i32) {
            self.rules.selection().select_iter(&it);
        }
    }

    fn create(&self) {
        let Some(url) = self.selected() else { return };
        let dialog = Editor::new(&self.window, &url, None, &self.entries.borrow());
        if let Some(rule) = dialog.run() {
            if self.change(update(|c| {
                c["rules"].as_array_mut().unwrap().insert(0, rule);
                Ok(())
            })) {
                self.select(0)
            }
        }
    }

    fn modify(&self, action: Action) {
        let Some((m, it)) = self.rules.selection().selected() else {
            return;
        };
        let i = m.path(&it).unwrap().indices()[0] as usize;
        let snapshot = self.snapshot.borrow().clone();
        let dest = match action {
            Action::Up if i > 0 => i - 1,
            Action::Down if i + 1 < snapshot.len() => i + 1,
            Action::Up | Action::Down => return,
            _ => i,
        };
        if matches!(action, Action::Delete)
            && !ask(&self.window, "Deze regel verwijderen?", "Verwijderen")
        {
            return;
        }
        let replacement = if matches!(action, Action::Edit) {
            let dialog = Editor::new(&self.window, "", Some(&snapshot[i]), &self.entries.borrow());
            let Some(rule) = dialog.run() else { return };
            Some(rule)
        } else {
            None
        };
        let result = update(|c| {
            let rules = c["rules"].as_array_mut().unwrap();
            anyhow::ensure!(
                *rules == snapshot,
                "De regels zijn intussen gewijzigd. Probeer het opnieuw."
            );
            match action {
                Action::Edit => rules[i] = replacement.unwrap(),
                Action::Delete => {
                    rules.remove(i);
                }
                Action::Toggle => {
                    anyhow::ensure!(rules[i].is_object(), "Ongeldige regel");
                    rules[i]["enabled"] = (rules[i]["enabled"] == false).into();
                }
                Action::Up | Action::Down => rules.swap(i, dest),
            }
            Ok(())
        });
        if self.change(result) {
            self.select(dest)
        }
    }
}

pub fn show(page: u32) {
    thread_local! {static WINDOW:Rc<History>=History::new();}
    WINDOW.with(|h| {
        h.window.show_all();
        h.book.set_current_page(Some(page));
        h.window.present();
        h.refresh();
    });
}

#[test]
#[ignore = "run via test.sh --ui with a temporary desktop and display"]
fn history_and_rules() {
    use serde_json::json;
    let tmp = tempfile::tempdir().unwrap();
    std::env::set_var("SWITCHYARD_HOME", tmp.path());
    std::fs::copy("config.json", root().join("config.json")).unwrap();
    gtk::init().unwrap();
    let h = History::new();
    h.window.show_all();
    h.refresh();
    assert_eq!(h.model.iter_n_children(None), 0);
    let url = "https://foo.example.co.uk/TAB/1?x=ABC#test";
    record(&[
        json!({"url":"https://tableau.hyphae.nl/TAB/73","rule":"Tableau-kaarten","name":"Tableau"}),
        json!({"url":url,"name":"Omarchy","openerName":"Coffee Corner","openerSource":"focus"}),
    ])
    .unwrap();
    h.refresh();
    assert_eq!(h.model.iter_n_children(None), 2);
    h.search.set_text("coffee");
    h.render();
    assert_eq!(h.model.iter_n_children(None), 1);
    assert_eq!(
        h.model
            .value(&h.model.iter_first().unwrap(), 1)
            .get::<String>()
            .unwrap(),
        "≈ Coffee Corner"
    );
    h.search.set_text("");
    h.unmatched.set_active(true);
    assert_eq!(h.model.iter_n_children(None), 1);
    h.group.set_active(true);
    let group = h.model.iter_first().unwrap();
    assert_eq!(
        h.model.value(&group, 0).get::<String>().unwrap(),
        "example.co.uk"
    );
    h.view.expand_all();
    h.view
        .selection()
        .select_iter(&h.model.iter_children(Some(&group)).unwrap());
    assert_eq!(h.selected().as_deref(), Some(url));
    let rule = super::editor::exercise(&h.window, &h.entries.borrow());
    update(|c| {
        c["rules"].as_array_mut().unwrap().insert(0, rule);
        Ok(())
    })
    .unwrap();
    h.refresh();
    h.select(0);
    let route = |u: &str| {
        let out = Command::new(std::env::var("TEST_ROUTER").unwrap())
            .args(["--test", u])
            .output()
            .unwrap();
        assert!(out.status.success());
        String::from_utf8(out.stdout).unwrap().trim().to_owned()
    };
    assert_eq!(route(url), "hyphae-tableau.desktop");
    assert_eq!(route("https://foo.example.co.uk/TABz/1"), BROWSER);
    h.modify(Action::Toggle);
    assert_eq!(route(url), BROWSER);
    h.modify(Action::Down);
    assert_eq!(config().unwrap()["rules"][0]["name"], "Tableau-kaarten");
    h.logging.set_active(false);
    assert!(!logging(&config().unwrap()));
    record(&[json!({"url":url})]).unwrap();
    assert_eq!(history().unwrap().len(), 2);
    h.logging.set_active(true);
    clear().unwrap();
    h.window.hide();
    h.window.present();
    h.refresh();
    assert_eq!(h.model.iter_n_children(None), 0);
    h.window.close();
}
