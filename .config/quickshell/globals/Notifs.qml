pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

// Notification daemon (org.freedesktop.Notifications) — replaces mako and
// notification-logger.py.
//
//   popups   live notifications, newest first (components/notifications)
//   history  last 25 as plain records {app, summary, body, time}, newest first;
//            kept in $XDG_RUNTIME_DIR, so it survives a QuickShell restart and
//            is gone after logout/reboot
//   dnd      do-not-disturb: popups hidden (critical still shown), history
//            still recorded. Flag file in $XDG_RUNTIME_DIR shared with
//            scripts/power-mode.sh (Gaming turns it on).
Singleton {
    id: root

    readonly property int maxPopups: 3
    readonly property int timeoutMs: 5000
    readonly property int historySize: 25

    readonly property string _runDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"

    // Tracked = on screen. Untracked notifications are discarded by the server.
    readonly property var popups: _arr(server.trackedNotifications.values).reverse()
    property var history: []
    property bool dnd: false

    // QML list properties -> plain JS arrays (Array methods not guaranteed).
    function _arr(list) { let a = []; for (let i = 0; i < (list ? list.length : 0); i++) a.push(list[i]); return a }

    function setDnd(on) { dnd = on; dndFile.setText(on ? "1\n" : "0\n") }
    function clearHistory() { history = []; historyFile.setText("[]") }

    function _record(n) {
        let rec = { app: n.appName || "", summary: n.summary || "", body: n.body || "",
                    time: Math.floor(Date.now() / 1000) };
        history = [rec].concat(history).slice(0, historySize);
        historyFile.setText(JSON.stringify(history));
    }

    NotificationServer {
        id: server
        actionsSupported: true
        imageSupported: true
        bodySupported: true
        keepOnReload: true

        onNotification: function(n) {
            // Re-emitted after a QuickShell reload: already in history.
            if (!n.lastGeneration && !n.transient) root._record(n);
            if (!root.dnd || n.urgency === NotificationUrgency.Critical)
                n.tracked = true;
        }
    }

    FileView {
        id: historyFile
        path: root._runDir + "/notification-history.json"
        blockLoading: true
        printErrors: false
        onLoaded: { try { root.history = JSON.parse(text()).slice(0, root.historySize); } catch (e) {} }
    }

    FileView {
        id: dndFile
        path: root._runDir + "/notifications-dnd"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.dnd = text().trim() === "1"
        onLoadFailed: root.dnd = false
    }
}
