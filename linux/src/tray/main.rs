mod editor;
mod scopes;
mod ui;
use glib::{gobject_ffi::GObject, prelude::*, translate::from_glib_full};
use std::{
    ffi::{c_char, CString},
    process::Command,
};

const ITEM: &str = "/StatusNotifierItem";
const WATCHER: &str = "org.kde.StatusNotifierWatcher";

// libdbusmenu owns the exported menu and retains the root and its children.
#[link(name = "dbusmenu-glib")]
extern "C" {
    fn dbusmenu_server_new(path: *const c_char) -> *mut GObject;
    fn dbusmenu_server_set_root(server: *mut GObject, root: *mut GObject);
    fn dbusmenu_menuitem_new() -> *mut GObject;
    fn dbusmenu_menuitem_property_set(
        item: *mut GObject,
        key: *const c_char,
        value: *const c_char,
    ) -> i32;
    fn dbusmenu_menuitem_child_append(root: *mut GObject, item: *mut GObject) -> i32;
}

fn menu() -> glib::Object {
    // Both constructors return owned GObjects. Keep the server alive through gtk::main.
    unsafe {
        let server: glib::Object = from_glib_full(dbusmenu_server_new(c"/Menu".as_ptr()));
        let root: glib::Object = from_glib_full(dbusmenu_menuitem_new());
        for (index, title) in [
            "Geschiedenis…",
            "Regels…",
            "Link testen…",
            "Configuratiebestand openen…",
        ]
        .iter()
        .enumerate()
        {
            let item: glib::Object = from_glib_full(dbusmenu_menuitem_new());
            let label = CString::new(*title).unwrap();
            dbusmenu_menuitem_property_set(item.as_ptr(), c"label".as_ptr(), label.as_ptr());
            item.connect_local("item-activated", false, move |_| {
                match index {
                    0 | 1 => ui::show(index as u32),
                    2 => ui::test_link(),
                    _ => {
                        if let Err(e) = Command::new("omarchy-launch-editor")
                            .arg(switchyard::root().join("config.json"))
                            .spawn()
                        {
                            eprintln!("{e}");
                        }
                    }
                }
                None
            });
            dbusmenu_menuitem_child_append(root.as_ptr(), item.as_ptr());
        }
        dbusmenu_server_set_root(server.as_ptr(), root.as_ptr());
        server
    }
}

fn main() -> anyhow::Result<()> {
    glib::set_application_name("Switchyard");
    gtk::init()?;
    let bus = gio::bus_get_sync(gio::BusType::Session, gio::Cancellable::NONE)?;
    let info = gio::DBusNodeInfo::for_xml(
        r#"<node><interface name="org.kde.StatusNotifierItem">
 <property name="Id" type="s" access="read"/>
 <property name="Title" type="s" access="read"/>
 <property name="Category" type="s" access="read"/>
 <property name="Status" type="s" access="read"/>
 <property name="IconName" type="s" access="read"/>
 <property name="Menu" type="o" access="read"/>
 <property name="ItemIsMenu" type="b" access="read"/>
 <method name="Activate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
 </interface></node>"#,
    )?;
    bus.register_object(
        ITEM,
        &info.interfaces()[0],
        |_, _, _, _, _, _, call| {
            call.return_value(None);
            ui::show(0);
        },
        |_, _, _, _, key| match key {
            "Id" => "switchyard".to_variant(),
            "Title" => "Switchyard".to_variant(),
            "Category" => "ApplicationStatus".to_variant(),
            "Status" => "Active".to_variant(),
            "IconName" => glib::home_dir()
                .join(".local/share/icons/hicolor/scalable/apps/switchyard.svg")
                .to_string_lossy()
                .as_ref()
                .to_variant(),
            "Menu" => glib::variant::ObjectPath::try_from("/Menu")
                .unwrap()
                .to_variant(),
            "ItemIsMenu" => true.to_variant(),
            _ => unreachable!(),
        },
        |_, _, _, _, _, _| false,
    )?;
    let _menu = menu();
    gio::bus_watch_name_on_connection(
        &bus,
        WATCHER,
        gio::BusNameWatcherFlags::NONE,
        |bus, _, _| {
            bus.call(
                Some(WATCHER),
                "/StatusNotifierWatcher",
                WATCHER,
                "RegisterStatusNotifierItem",
                Some(&(ITEM,).to_variant()),
                None,
                gio::DBusCallFlags::NONE,
                3000,
                gio::Cancellable::NONE,
                |result| {
                    if let Err(e) = result {
                        eprintln!("{e}")
                    }
                },
            );
        },
        |_, _| {},
    );
    gtk::main();
    Ok(())
}
