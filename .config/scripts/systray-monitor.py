#!/usr/bin/env python3
"""
systray-monitor.py — Custom StatusNotifierWatcher + item monitor

Bypasses QuickShell's broken SystemTray service. Registers as
org.kde.StatusNotifierWatcher on the session bus, tracks SNI items,
reads their properties and DBusMenu trees, writes JSON for QuickShell.

Started via systemd user service or Hyprland autostart.
"""

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib
import json
import signal
from pathlib import Path

OUTPUT_FILE = Path("/tmp/systray-items.json")
SNI_IFACE = "org.kde.StatusNotifierItem"
DBUSMENU_IFACE = "com.canonical.dbusmenu"
PROPS_IFACE = "org.freedesktop.DBus.Properties"
WATCHER_IFACE = "org.kde.StatusNotifierWatcher"
WATCHER_BUS_NAME = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"


class StatusNotifierWatcher(dbus.service.Object):
    """Implements org.kde.StatusNotifierWatcher on the session bus."""

    def __init__(self, bus):
        self.bus = bus
        self._items = {}       # key -> item dict
        self._hosts = []
        self._write_timer = None
        self._signal_matches = {}  # key -> list of SignalMatch objects (item props)
        self._menu_matches = {}    # key -> SignalMatch (DBusMenu LayoutUpdated)
        self._prop_timers = {}     # key -> GLib source id (debounced re-read)
        self._retry_counts = {}    # key -> int (failed read attempts)

        bus_name = dbus.service.BusName(
            WATCHER_BUS_NAME, bus,
            do_not_queue=True,
            replace_existing=True,
            allow_replacement=True,
        )
        super().__init__(bus, WATCHER_PATH, bus_name)

        # Watch for name owner changes (apps disconnecting)
        bus.add_signal_receiver(
            self._name_owner_changed,
            signal_name="NameOwnerChanged",
            dbus_interface="org.freedesktop.DBus",
        )

        # Write initial empty state
        self._write_json_now()

    # =========================================================================
    # org.kde.StatusNotifierWatcher methods
    # =========================================================================

    @dbus.service.method(WATCHER_IFACE, in_signature="s", out_signature="",
                         sender_keyword="sender")
    def RegisterStatusNotifierItem(self, service, sender=None):
        """Called by apps to register their tray icon."""
        # Determine bus name and object path
        if service.startswith("/"):
            bus_name = sender
            obj_path = service
        elif service.startswith(":"):
            bus_name = service
            obj_path = "/StatusNotifierItem"
        else:
            # Named service — resolve to unique name
            try:
                bus_name = str(self.bus.get_name_owner(service))
            except dbus.DBusException:
                bus_name = service
            obj_path = "/StatusNotifierItem"

        key = f"{bus_name}:{obj_path}"
        if key in self._items:
            return

        print(f"[systray] + {bus_name} {obj_path}", flush=True)
        self._items[key] = {
            "bus_name": str(bus_name),
            "obj_path": str(obj_path),
            "id": "",
            "title": "",
            "icon_name": "",
            "icon_theme_path": "",
            "status": "Active",
            "category": "",
            "only_menu": False,
            "tooltip_title": "",
            "tooltip_desc": "",
            "menu_path": "",
            "menu": [],
        }

        GLib.idle_add(self._read_item, key)
        self.StatusNotifierItemRegistered(f"{bus_name}{obj_path}")

    @dbus.service.method(WATCHER_IFACE, in_signature="s", out_signature="")
    def RegisterStatusNotifierHost(self, service):
        if service not in self._hosts:
            self._hosts.append(service)
            self.StatusNotifierHostRegistered()

    # =========================================================================
    # org.kde.StatusNotifierWatcher signals
    # =========================================================================

    @dbus.service.signal(WATCHER_IFACE, signature="s")
    def StatusNotifierItemRegistered(self, service):
        pass

    @dbus.service.signal(WATCHER_IFACE, signature="s")
    def StatusNotifierItemUnregistered(self, service):
        pass

    @dbus.service.signal(WATCHER_IFACE, signature="")
    def StatusNotifierHostRegistered(self):
        pass

    # =========================================================================
    # org.freedesktop.DBus.Properties
    # =========================================================================

    @dbus.service.method(PROPS_IFACE, in_signature="ss", out_signature="v")
    def Get(self, interface, prop):
        if interface == WATCHER_IFACE:
            if prop == "RegisteredStatusNotifierItems":
                return dbus.Array(
                    [f"{v['bus_name']}{v['obj_path']}" for v in self._items.values()],
                    signature="s",
                )
            if prop == "IsStatusNotifierHostRegistered":
                return dbus.Boolean(True)
            if prop == "ProtocolVersion":
                return dbus.Int32(0)
        raise dbus.exceptions.DBusException(
            "org.freedesktop.DBus.Error.UnknownProperty"
        )

    @dbus.service.method(PROPS_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface == WATCHER_IFACE:
            return {
                "RegisteredStatusNotifierItems": self.Get(
                    WATCHER_IFACE, "RegisteredStatusNotifierItems"
                ),
                "IsStatusNotifierHostRegistered": dbus.Boolean(True),
                "ProtocolVersion": dbus.Int32(0),
            }
        return {}

    # =========================================================================
    # Internal: tracking
    # =========================================================================

    def _name_owner_changed(self, name, old_owner, new_owner):
        """Remove items when their owning app exits."""
        if new_owner:
            return
        to_remove = [
            k for k, v in self._items.items()
            if v["bus_name"] in (name, old_owner)
        ]
        for key in to_remove:
            self._disconnect_signals(key)
            svc = f"{self._items[key]['bus_name']}{self._items[key]['obj_path']}"
            print(f"[systray] - {key} (owner gone)", flush=True)
            del self._items[key]
            self.StatusNotifierItemUnregistered(svc)
        if to_remove:
            self._schedule_write()

    def _disconnect_signals(self, key):
        matches = self._signal_matches.pop(key, [])
        menu_match = self._menu_matches.pop(key, None)
        if menu_match is not None:
            matches.append(menu_match)
        for match in matches:
            try:
                match.remove()
            except Exception:
                pass

    # =========================================================================
    # Internal: reading item properties
    # =========================================================================

    def _read_item(self, key):
        """Read all properties + menu for a registered item."""
        if key not in self._items:
            return False

        item = self._items[key]
        bus_name, obj_path = item["bus_name"], item["obj_path"]

        try:
            proxy = self.bus.get_object(bus_name, obj_path)
            props_iface = dbus.Interface(proxy, PROPS_IFACE)

            try:
                all_props = props_iface.GetAll(SNI_IFACE)
            except dbus.DBusException:
                all_props = {}

            item["id"] = str(all_props.get("Id", ""))
            item["title"] = str(all_props.get("Title", item["id"]))
            item["icon_name"] = str(all_props.get("IconName", ""))
            item["icon_theme_path"] = str(all_props.get("IconThemePath", ""))
            item["status"] = str(all_props.get("Status", "Active"))
            item["category"] = str(all_props.get("Category", ""))
            item["only_menu"] = bool(all_props.get("ItemIsMenu", False))

            # Tooltip is (icon_name, icon_pixmap, title, description)
            tip = all_props.get("ToolTip")
            if tip and len(tip) >= 4:
                item["tooltip_title"] = str(tip[2]) if tip[2] else ""
                item["tooltip_desc"] = str(tip[3]) if tip[3] else ""

            # Menu object path
            menu_path = all_props.get("Menu")
            if menu_path and str(menu_path) not in ("", "/NO_DBUSMENU"):
                item["menu_path"] = str(menu_path)
            else:
                item["menu_path"] = ""

            # Connect change signals. Drop the previous set first: every
            # re-read used to stack another set of handlers, so each signal
            # fanned out into more re-reads (runaway CPU + memory).
            self._disconnect_signals(key)
            matches = []
            for sig in ("NewIcon", "NewTitle", "NewToolTip", "NewAttentionIcon"):
                try:
                    m = proxy.connect_to_signal(
                        sig, lambda *a, k=key: self._on_prop_changed(k),
                        dbus_interface=SNI_IFACE,
                    )
                    matches.append(m)
                except Exception:
                    pass
            try:
                m = proxy.connect_to_signal(
                    "NewStatus",
                    lambda status, k=key: self._on_status_changed(k, str(status)),
                    dbus_interface=SNI_IFACE,
                )
                matches.append(m)
            except Exception:
                pass
            self._signal_matches[key] = matches

            # Clear retry counter on success
            self._retry_counts.pop(key, None)

        except Exception as e:
            print(f"[systray] ! Error reading {key}: {e}", flush=True)
            # Schedule retry (up to 3 attempts, 2s apart)
            retries = self._retry_counts.get(key, 0)
            if retries < 3:
                self._retry_counts[key] = retries + 1
                GLib.timeout_add(2000, self._read_item, key)
                return False
            else:
                print(f"[systray] ! Giving up on {key} after 3 retries", flush=True)
                self._retry_counts.pop(key, None)

        # Read menu (even if menu_path empty, will just set [])
        self._read_menu(key)
        self._schedule_write()
        return False

    def _on_prop_changed(self, key):
        """Re-read properties on change signal (debounced: one pending per key)."""
        pending = self._prop_timers.pop(key, None)
        if pending:
            GLib.source_remove(pending)
        self._prop_timers[key] = GLib.timeout_add(50, self._prop_timer_fired, key)

    def _prop_timer_fired(self, key):
        self._prop_timers.pop(key, None)
        return self._read_item(key)

    def _on_status_changed(self, key, status):
        if key in self._items:
            self._items[key]["status"] = status
            self._schedule_write()

    # =========================================================================
    # Internal: reading DBusMenu
    # =========================================================================

    def _read_menu(self, key):
        """Read the DBusMenu layout for an item."""
        if key not in self._items:
            return

        item = self._items[key]
        menu_path = item.get("menu_path", "")

        if not menu_path:
            item["menu"] = []
            return

        try:
            proxy = self.bus.get_object(item["bus_name"], menu_path)
            menu_iface = dbus.Interface(proxy, DBUSMENU_IFACE)

            # GetLayout(parentId, recursionDepth, propertyNames)
            _revision, layout = menu_iface.GetLayout(0, -1, [])
            item["menu"] = self._parse_layout(layout)

            # Watch for menu structure changes (one handler per item)
            old = self._menu_matches.pop(key, None)
            if old is not None:
                try:
                    old.remove()
                except Exception:
                    pass
            try:
                m = proxy.connect_to_signal(
                    "LayoutUpdated",
                    lambda rev, parent, k=key: GLib.timeout_add(
                        100, lambda: self._reread_menu(k)
                    ),
                    dbus_interface=DBUSMENU_IFACE,
                )
                self._menu_matches[key] = m
            except Exception:
                pass

        except Exception as e:
            # Many items don't have menus — not an error
            item["menu"] = []

    def _reread_menu(self, key):
        if key in self._items:
            self._read_menu(key)
            self._schedule_write()
        return False

    def _parse_layout(self, layout):
        """Recursively parse DBusMenu GetLayout result into JSON-friendly list."""
        _item_id, _props, children = layout

        result = []
        for child in children:
            child_id, child_props, child_children = child

            # Strip mnemonic underscores (GTK: _File) and ampersands (Qt: &File)
            label = str(child_props.get("label", ""))
            label = label.replace("_", "").replace("&", "")

            visible = child_props.get("visible", True)
            if isinstance(visible, dbus.Boolean):
                visible = bool(visible)
            if not visible:
                continue

            enabled = child_props.get("enabled", True)
            if isinstance(enabled, dbus.Boolean):
                enabled = bool(enabled)

            entry = {
                "id": int(child_id),
                "label": label,
                "enabled": enabled,
                "type": str(child_props.get("type", "standard")),
                "icon_name": str(child_props.get("icon-name", "")),
                "toggle_type": str(child_props.get("toggle-type", "")),
                "toggle_state": int(child_props.get("toggle-state", -1)),
                "children": [],
            }

            if child_children:
                entry["children"] = self._parse_layout(child)

            result.append(entry)

        return result

    # =========================================================================
    # Internal: JSON output
    # =========================================================================

    def _schedule_write(self):
        if self._write_timer:
            GLib.source_remove(self._write_timer)
        self._write_timer = GLib.timeout_add(80, self._write_json)

    def _write_json(self):
        self._write_timer = None
        self._write_json_now()
        return False

    def _write_json_now(self):
        output = []
        for key, item in self._items.items():
            if item.get("status") == "Passive":
                continue
            output.append({
                "bus_name": item["bus_name"],
                "obj_path": item["obj_path"],
                "id": item["id"],
                "title": item["title"],
                "icon_name": item["icon_name"],
                "icon_theme_path": item["icon_theme_path"],
                "status": item["status"],
                "category": item["category"],
                "only_menu": item["only_menu"],
                "tooltip_title": item["tooltip_title"],
                "tooltip_desc": item["tooltip_desc"],
                "menu_path": item["menu_path"],
                "menu": item["menu"],
            })

        tmp = OUTPUT_FILE.with_suffix(".tmp")
        try:
            tmp.write_text(json.dumps(output, ensure_ascii=False))
            tmp.rename(OUTPUT_FILE)
        except Exception as e:
            print(f"[systray] ! Write error: {e}", flush=True)


# =============================================================================
# Startup
# =============================================================================

def _scan_existing(bus, watcher):
    """Pick up any SNI items already on the bus from before we started."""
    try:
        proxy = bus.get_object("org.freedesktop.DBus", "/org/freedesktop/DBus")
        iface = dbus.Interface(proxy, "org.freedesktop.DBus")
        for name in iface.ListNames():
            name = str(name)
            if "StatusNotifierItem" in name:
                try:
                    watcher.RegisterStatusNotifierItem(name, sender=name)
                except Exception:
                    pass
    except Exception as e:
        print(f"[systray] ! Scan error: {e}", flush=True)
    return False


def _periodic_scan(bus, watcher):
    """Periodic re-scan: prune dead items and pick up missed registrations."""
    # Prune items whose bus names no longer exist
    try:
        proxy = bus.get_object("org.freedesktop.DBus", "/org/freedesktop/DBus")
        iface = dbus.Interface(proxy, "org.freedesktop.DBus")

        to_remove = []
        for key, item in watcher._items.items():
            bus_name = item["bus_name"]
            try:
                iface.GetNameOwner(bus_name)
            except dbus.DBusException:
                to_remove.append(key)

        for key in to_remove:
            watcher._disconnect_signals(key)
            svc = f"{watcher._items[key]['bus_name']}{watcher._items[key]['obj_path']}"
            print(f"[systray] - {key} (stale, pruned)", flush=True)
            del watcher._items[key]
            watcher._retry_counts.pop(key, None)
            watcher.StatusNotifierItemUnregistered(svc)

        if to_remove:
            watcher._schedule_write()
    except Exception as e:
        print(f"[systray] ! Prune error: {e}", flush=True)

    # Scan for new items
    _scan_existing(bus, watcher)

    return True  # Keep the timer running


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()

    watcher = StatusNotifierWatcher(bus)
    print("[systray] StatusNotifierWatcher registered", flush=True)

    # Scan for pre-existing items after a short delay
    GLib.timeout_add(500, _scan_existing, bus, watcher)

    # Periodic re-scan every 30s — catches missed registrations and prunes dead items
    GLib.timeout_add_seconds(30, _periodic_scan, bus, watcher)

    # Listen for system resume (PrepareForSleep(false)) to re-scan tray items
    # After suspend, DBus connections can break — apps re-register but we may
    # have stale entries or missed registrations
    try:
        system_bus = dbus.SystemBus()
        system_bus.add_signal_receiver(
            lambda sleeping: _on_sleep_changed(sleeping, bus, watcher),
            signal_name="PrepareForSleep",
            dbus_interface="org.freedesktop.login1.Manager",
            bus_name="org.freedesktop.login1",
        )
        print("[systray] Listening for suspend/resume", flush=True)
    except Exception as e:
        print(f"[systray] ! Could not watch sleep signals: {e}", flush=True)

    loop = GLib.MainLoop()

    # Use GLib.unix_signal_add instead of signal.signal — Python signal handlers
    # don't execute while GLib's C main loop is running (it never yields to the
    # Python interpreter). GLib.unix_signal_add hooks directly into the event loop.
    def _shutdown():
        print("[systray] Shutting down", flush=True)
        loop.quit()
        return GLib.SOURCE_REMOVE

    GLib.unix_signal_add(GLib.PRIORITY_HIGH, signal.SIGTERM, _shutdown)
    GLib.unix_signal_add(GLib.PRIORITY_HIGH, signal.SIGINT, _shutdown)

    try:
        loop.run()
    except KeyboardInterrupt:
        pass


def _on_sleep_changed(sleeping, bus, watcher):
    """Called when system sleeps or wakes. Re-scan on wake."""
    if sleeping:
        print("[systray] System suspending", flush=True)
        return

    print("[systray] System resumed — re-scanning tray items", flush=True)

    # Clear stale signal matches (DBus connections may be dead)
    stale_keys = list(watcher._items.keys())
    for key in stale_keys:
        watcher._disconnect_signals(key)

    # Re-read all existing items (refreshes properties + reconnects signals)
    for key in list(watcher._items.keys()):
        GLib.idle_add(watcher._read_item, key)

    # Scan for any new items that registered while we were asleep
    GLib.timeout_add(2000, _scan_existing, bus, watcher)


if __name__ == "__main__":
    main()
