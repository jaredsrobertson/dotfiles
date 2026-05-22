#!/usr/bin/env python3
"""
kdeconnect-clipboard-bridge.py — Bidirectional clipboard sync for Hyprland

Bridges KDE Connect's clipboard plugin with Wayland's wl-copy/wl-paste.
Needed because KDE Connect's built-in clipboard sync targets Plasma's
clipboard DBus interface, which doesn't exist on non-Plasma Wayland.

Two directions:
  PC → Phone: watches wl-paste for changes, sends to phone via DBus
  Phone → PC: monitors KDE Connect's clipboard DBus signal, pipes to wl-copy

Started via systemd user service or Hyprland autostart.
"""

import subprocess
import signal
import sys
import time
import threading

import dbus
import dbus.mainloop.glib
from gi.repository import GLib

KDECONNECT_BUS = "org.kde.kdeconnect"
CLIPBOARD_IFACE = "org.kde.kdeconnect.device.clipboard"

# Deduplication: prevent echo loops (PC copies → sends to phone → phone sends back)
_last_sent_to_phone = ""
_last_received_from_phone = ""
_lock = threading.Lock()


def get_paired_device_ids():
    """Get list of paired + reachable device IDs."""
    try:
        result = subprocess.run(
            ["kdeconnect-cli", "-a", "--id-only"],
            capture_output=True, text=True, timeout=5,
        )
        return [line.strip() for line in result.stdout.strip().split('\n') if line.strip()]
    except Exception:
        return []


def send_clipboard_to_device(device_id, text):
    """Send clipboard text to a device via DBus."""
    global _last_sent_to_phone
    if not text or not text.strip():
        return

    with _lock:
        if text == _last_sent_to_phone:
            return
        _last_sent_to_phone = text

    try:
        bus = dbus.SessionBus()
        obj = bus.get_object(
            KDECONNECT_BUS,
            f"/modules/kdeconnect/devices/{device_id}/clipboard",
        )
        iface = dbus.Interface(obj, CLIPBOARD_IFACE)
        iface.sendClipboard(text)
    except dbus.DBusException:
        # Device may have disconnected — ignore
        pass
    except Exception as e:
        print(f"[clipboard-bridge] ! Send error: {e}", flush=True)


def watch_local_clipboard():
    """Watch wl-paste for changes and send to all connected devices."""
    global _last_received_from_phone

    while True:
        try:
            proc = subprocess.Popen(
                ["wl-paste", "--watch", "cat"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
            )

            while True:
                line_bytes = proc.stdout.readline()
                if not line_bytes:
                    break

                # Read the full clipboard content (wl-paste --watch cat outputs
                # the entire clipboard each time it changes, terminated by EOF
                # of the subprocess output for that change)
                # Actually wl-paste --watch runs the command on each change,
                # so we need a different approach
                pass

            proc.wait()
        except Exception as e:
            print(f"[clipboard-bridge] ! wl-paste error: {e}", flush=True)
            time.sleep(3)


def watch_local_clipboard_poll():
    """Poll wl-paste every 1s for changes (simpler than --watch for text)."""
    global _last_received_from_phone

    last_content = ""

    while True:
        try:
            result = subprocess.run(
                ["wl-paste", "--no-newline", "-t", "text/plain"],
                capture_output=True, text=True, timeout=3,
            )
            if result.returncode == 0:
                content = result.stdout
                if content and content != last_content:
                    last_content = content

                    # Don't echo back what we just received from the phone
                    with _lock:
                        if content == _last_received_from_phone:
                            continue

                    # Send to all connected devices
                    devices = get_paired_device_ids()
                    for dev_id in devices:
                        send_clipboard_to_device(dev_id, content)
        except subprocess.TimeoutExpired:
            pass
        except Exception as e:
            print(f"[clipboard-bridge] ! Poll error: {e}", flush=True)

        time.sleep(1)


def on_clipboard_changed(content):
    """Called when a phone sends clipboard content to us."""
    global _last_received_from_phone

    if not content or not content.strip():
        return

    with _lock:
        if content == _last_received_from_phone:
            return
        _last_received_from_phone = content

    try:
        proc = subprocess.Popen(
            ["wl-copy"],
            stdin=subprocess.PIPE,
        )
        proc.communicate(input=content.encode(), timeout=5)
    except Exception as e:
        print(f"[clipboard-bridge] ! wl-copy error: {e}", flush=True)


def watch_phone_clipboard(bus):
    """Monitor KDE Connect clipboard DBus signals for incoming clipboard."""

    def signal_handler(*args, **kwargs):
        if args:
            content = str(args[0]) if args else ""
            if content:
                on_clipboard_changed(content)

    # Listen for clipboard changes from any device
    bus.add_signal_receiver(
        signal_handler,
        signal_name="clipboardChanged",
        dbus_interface=CLIPBOARD_IFACE,
        path_keyword="path",
    )


def main():
    print("[clipboard-bridge] Starting KDE Connect clipboard bridge", flush=True)

    # Wait for kdeconnectd
    for attempt in range(10):
        devices = get_paired_device_ids()
        if devices:
            print(f"[clipboard-bridge] Found {len(devices)} device(s)", flush=True)
            break
        print(f"[clipboard-bridge] Waiting for devices... ({attempt + 1}/10)", flush=True)
        time.sleep(3)

    # Set up DBus for receiving phone clipboard
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    watch_phone_clipboard(bus)

    # Start local clipboard watcher in a thread
    poll_thread = threading.Thread(target=watch_local_clipboard_poll, daemon=True)
    poll_thread.start()

    # Run GLib main loop for DBus signals
    loop = GLib.MainLoop()

    def _shutdown():
        print("[clipboard-bridge] Shutting down", flush=True)
        loop.quit()
        return GLib.SOURCE_REMOVE

    GLib.unix_signal_add(GLib.PRIORITY_HIGH, signal.SIGTERM, _shutdown)
    GLib.unix_signal_add(GLib.PRIORITY_HIGH, signal.SIGINT, _shutdown)

    try:
        loop.run()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
