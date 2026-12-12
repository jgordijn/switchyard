use super::{scopes, ui::label};
use gtk::{prelude::*, ResponseType};
use serde_json::{json, Value};
use std::rc::Rc;
use switchyard::{compile, DEFAULT};

pub fn apps() -> Vec<(String, String)> {
    let mut apps: Vec<_> = gio::AppInfo::all()
        .into_iter()
        .filter(|a| a.should_show() && a.supports_uris())
        .filter_map(|a| Some((a.id()?.to_string(), a.display_name().to_string())))
        .filter(|(id, _)| id != DEFAULT)
        .collect();
    apps.sort_by_key(|(_, name)| name.to_lowercase());
    apps.insert(0, (DEFAULT.into(), "Standaardbrowser van Omarchy".into()));
    apps
}

pub struct Editor {
    dialog: gtk::Dialog,
    name: gtk::Entry,
    scope: gtk::ComboBoxText,
    target: gtk::ComboBoxText,
    custom: gtk::Box,
    buffer: gtk::TextBuffer,
    hint: gtk::Label,
    options: Vec<(String, String)>,
    urls: Vec<String>,
    original: Value,
}

impl Editor {
    pub fn new(
        parent: &gtk::Window,
        link: &str,
        existing: Option<&Value>,
        entries: &[Value],
    ) -> Rc<Self> {
        let editing = existing.is_some();
        let mut original = existing
            .filter(|r| r.is_object())
            .cloned()
            .unwrap_or(json!({"enabled":true}));
        if !original["target"].is_object() {
            original["target"] = json!({});
        }
        let urls: Vec<_> = entries
            .iter()
            .filter_map(|e| e["url"].as_str().map(String::from))
            .collect();
        let patterns: Vec<_> = original["patterns"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
            .collect();
        let compiled: Vec<_> = patterns.iter().filter_map(|p| compile(p).ok()).collect();
        let url = if editing {
            urls.iter()
                .find(|u| {
                    compiled
                        .iter()
                        .any(|re| re.is_match(u.as_bytes()).unwrap_or(false))
                })
                .map_or("", String::as_str)
        } else {
            link
        };
        let options = scopes::options(url);
        let dialog = gtk::Dialog::with_buttons(
            Some(if editing {
                "Regel wijzigen"
            } else {
                "Regel maken"
            }),
            Some(parent),
            gtk::DialogFlags::MODAL,
            &[("Annuleren", ResponseType::Cancel)],
        );
        dialog.set_default_width(560);
        dialog
            .add_button(
                if editing {
                    "Wijzigingen opslaan"
                } else {
                    "Regel opslaan"
                },
                ResponseType::Ok,
            )
            .style_context()
            .add_class("suggested-action");
        let page = dialog.content_area();
        page.set_border_width(18);
        page.set_spacing(10);
        page.add(&label("Naam van de regel"));
        let name = gtk::Entry::new();
        name.set_text(original["name"].as_str().unwrap_or_default());
        page.add(&name);
        if !url.is_empty() {
            page.add(&label("Voorbeeldlink uit je geschiedenis"));
            page.add(&gtk::Entry::builder().text(url).editable(false).build());
        }
        page.add(&label("Toepassen op"));
        let scope = gtk::ComboBoxText::new();
        let mut active = if editing { options.len() } else { 0 };
        for (i, (title, pattern)) in options.iter().enumerate() {
            let short = if title.chars().count() > 64 {
                format!("{:.62}…", title)
            } else {
                title.clone()
            };
            scope.append_text(&short);
            if patterns == [pattern.as_str()] {
                active = i;
            }
        }
        scope.append_text("Eigen patroon (regex)");
        scope.set_active(Some(active as u32));
        page.add(&scope);
        let custom = gtk::Box::new(gtk::Orientation::Vertical, 6);
        custom.add(&label(
            "Eén reguliere expressie per regel. Eén overeenkomst is voldoende.",
        ));
        let scroll = gtk::ScrolledWindow::builder()
            .min_content_height(88)
            .build();
        let editor = gtk::TextView::builder()
            .monospace(true)
            .wrap_mode(gtk::WrapMode::Char)
            .left_margin(8)
            .right_margin(8)
            .top_margin(6)
            .build();
        let buffer = editor.buffer().unwrap();
        buffer.set_text(&if patterns.is_empty() {
            options.first().map(|o| o.1.clone()).unwrap_or_default()
        } else {
            patterns.join("\n")
        });
        scroll.add(&editor);
        custom.add(&scroll);
        page.add(&custom);
        page.add(&label("Openen met"));
        let target = gtk::ComboBoxText::new();
        for (key, title) in apps() {
            target.append(Some(&key), &title)
        }
        if let Some(id) = original["target"]["app"].as_str() {
            if !target.set_active_id(Some(id)) {
                target.append(Some(id), &format!("{id} (niet beschikbaar)"));
                target.set_active_id(Some(id));
            }
        }
        page.add(&target);
        let hint = label("");
        page.add(&hint);
        if !editing {
            page.add(&label(
                "De nieuwe regel komt bovenaan. De eerste passende regel bepaalt de bestemming.",
            ))
        }
        let ed = Rc::new(Self {
            dialog,
            name,
            scope,
            target,
            custom,
            buffer,
            hint,
            options,
            urls,
            original,
        });
        ed.scope
            .connect_changed(glib::clone!(@weak ed=>move |_|ed.preview()));
        ed.target
            .connect_changed(glib::clone!(@weak ed=>move |_|ed.preview()));
        ed.buffer
            .connect_changed(glib::clone!(@weak ed=>move |_|ed.preview()));
        ed.dialog.show_all();
        ed.preview();
        ed
    }

    fn patterns(&self) -> Vec<String> {
        if let Some(o) = self.options.get(self.scope.active().unwrap() as usize) {
            return vec![o.1.clone()];
        }
        let (start, end) = self.buffer.bounds();
        self.buffer
            .text(&start, &end, false)
            .unwrap_or_default()
            .lines()
            .filter(|s| !s.trim().is_empty())
            .map(String::from)
            .collect()
    }

    fn preview(&self) {
        let i = self.scope.active().unwrap() as usize;
        self.custom.set_visible(i == self.options.len());
        let title = if i == 0 && !self.options.is_empty() {
            "Exacte URL".into()
        } else {
            self.scope.active_text().unwrap_or_default()
        };
        self.name.set_placeholder_text(Some(&format!(
            "{title} → {}",
            self.target.active_text().as_deref().unwrap_or("…")
        )));
        self.dialog.set_response_sensitive(ResponseType::Ok, false);
        let patterns = self.patterns();
        if patterns.is_empty() {
            self.hint.set_text("Vul ten minste één patroon in.");
            return;
        }
        let matches = patterns
            .iter()
            .map(|p| compile(p))
            .collect::<anyhow::Result<Vec<_>>>();
        match matches {
            Err(e) => self.hint.set_text(&format!("Ongeldig patroon: {e}")),
            Ok(res) => {
                let count = self
                    .urls
                    .iter()
                    .filter(|url| {
                        res.iter()
                            .any(|re| re.is_match(url.as_bytes()).unwrap_or(false))
                    })
                    .count();
                self.hint
                    .set_text(&format!("Passende links in je geschiedenis: {count}"));
                self.dialog
                    .set_response_sensitive(ResponseType::Ok, self.target.active_id().is_some());
            }
        }
    }

    fn rule(&self) -> Value {
        let mut rule = self.original.clone();
        let name = self.name.text();
        rule["name"] = if name.trim().is_empty() {
            self.name
                .placeholder_text()
                .unwrap_or_default()
                .as_str()
                .into()
        } else {
            name.trim().into()
        };
        rule["patterns"] = json!(self.patterns());
        rule["target"]["app"] = self.target.active_id().unwrap().as_str().into();
        rule
    }

    pub fn run(&self) -> Option<Value> {
        let result = (self.dialog.run() == ResponseType::Ok).then(|| self.rule());
        self.dialog.close();
        result
    }
}

#[cfg(test)]
pub fn exercise(parent: &gtk::Window, entries: &[Value]) -> Value {
    let url = entries[0]["url"].as_str().unwrap();
    let ed = Editor::new(parent, url, None, entries);
    assert_eq!(ed.options.len(), 4);
    ed.scope.set_active(Some(1));
    assert!(ed.target.set_active_id(Some("hyphae-tableau.desktop")));
    assert!(ed
        .dialog
        .widget_for_response(ResponseType::Ok)
        .unwrap()
        .is_sensitive());
    let rule = ed.rule();
    ed.dialog.close();
    let edit = Editor::new(parent, "", Some(&rule), entries);
    assert_eq!(edit.rule(), rule);
    edit.scope.set_active(Some(edit.options.len() as u32));
    edit.buffer.set_text("[");
    let save = edit.dialog.widget_for_response(ResponseType::Ok).unwrap();
    assert!(!save.is_sensitive());
    edit.buffer
        .set_text("^https://foo[.]example/\n^https://bar[.]example/");
    edit.name.set_text("Gewijzigd");
    edit.target.set_active_id(Some(DEFAULT));
    assert!(save.is_sensitive());
    assert_eq!(edit.rule()["patterns"].as_array().unwrap().len(), 2);
    assert_eq!(edit.rule()["name"], "Gewijzigd");
    assert_eq!(edit.rule()["target"]["app"], DEFAULT);
    edit.dialog.close();
    rule
}
