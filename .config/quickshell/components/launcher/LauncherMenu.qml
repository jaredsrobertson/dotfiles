import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"
import "../controls"

// App launcher (SUPER+Space), command palette (":" prefix), file search ("/").
// Drops from the bar, centered.
ShellOverlay {
    id: root

    placement: "bar"
    animateHeight: true
    panel.width: Config.menuWidthNarrow
    panel.height: contentCol.implicitHeight + 2 * Config.menuPadding
    onDismissed: ShellBus.call("closeLauncher", "")

    // --- State ---
    property string query: ""
    // Text the field opens with (":" for the command palette). Set before
    // showing; consumed by onShownChanged.
    property string openWith: ""
    property int selectedIndex: 0

    // --- Caches ---
    property var _appCache: []
    property bool _appsCached: false
    property var _history: []
    readonly property string _historyFile: "/.local/state/quickshell/launcher-history"

    // =========================================================================
    // Visibility + Query Handling
    // =========================================================================

    onShownChanged: {
        if (shown) {
            let t = openWith;
            openWith = "";
            if (!_appsCached) buildAppCache();
            search.setText(t);
            query = t;
            selectedIndex = 0;
            search.focusInput();
            loadHistory.running = true;
            // Explicit: query may equal its previous value (no change signal)
            if (t.startsWith(":")) filterCommands();
            else filterApps();
        }
    }

    onQueryChanged: {
        selectedIndex = 0;
        if (query.startsWith(":")) filterCommands();
        else if (query.startsWith("/") || query.startsWith("~/")) { fileDebounce.restart(); }
        else filterApps();
    }

    function prefill(text) {
        search.setText(text);
        query = text;
    }

    // =========================================================================
    // Shared ListModel
    // =========================================================================

    ListModel { id: resultsModel }

    // =========================================================================
    // APPS — .desktop parser, history, commands, files
    // =========================================================================

    Process {
        id: loadHistory
        command: ["tail", "-n", "50", Config.homeDir + _historyFile]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                let seen = {};
                let deduped = [];
                for (let i = lines.length - 1; i >= 0; i--) {
                    let label = lines[i].trim();
                    if (label && !seen[label]) { seen[label] = true; deduped.push(label); }
                }
                root._history = deduped;
                if (root.query === "" && root._appsCached) root.filterApps();
            }
        }
    }

    function recordLaunch(label) {
        recordProcess.command = [Config.scriptsDir + "/launcher-record.sh", label];
        recordProcess.running = true;
    }
    Process { id: recordProcess }

    // Apps come from Quickshell's own desktop-entry index: no Python parse on
    // first open, and it tracks .desktop changes live, so installs/removals
    // show up without restarting QuickShell. Applications already exclude
    // Hidden/NoDisplay entries. Launch (see launch()): GUI apps by desktop id
    // through uwsm when the session runs under it, else execString with field
    // codes stripped; runInTerminal -> kitty. DesktopEntry.execute() is not
    // used: it ignores runInTerminal and keeps apps in QuickShell's unit.
    function buildAppCache() {
        let apps = DesktopEntries.applications.values;
        let cache = [];
        for (let i = 0; i < apps.length; i++) {
            let a = apps[i];
            if (!a || !a.name) continue;
            cache.push({
                label: a.name,
                id: a.id || "",
                exec: (a.execString || "").replace(/ %[fFuUdDnNickvm]/g, ""),
                terminal: a.runInTerminal === true
            });
        }
        cache.sort((x, y) => x.label.toLowerCase().localeCompare(y.label.toLowerCase()));
        root._appCache = cache;
        root._appsCached = true;
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            root.buildAppCache();
            if (root.shown && root.query === "") root.filterApps();
        }
    }

    function filterApps() {
        let q = query.toLowerCase();
        resultsModel.clear();

        if (q === "") {
            let shown = {};
            for (let h = 0; h < _history.length; h++) {
                for (let i = 0; i < _appCache.length; i++) {
                    if (_appCache[i].label === _history[h] && !shown[_history[h]]) {
                        shown[_history[h]] = true;
                        resultsModel.append({ kind: "app", label: _appCache[i].label, sublabel: "", glyph: "", actionData: _appCache[i].exec, flag: _appCache[i].terminal, desktopId: _appCache[i].id });
                        break;
                    }
                }
            }
            let remaining = [];
            for (let i = 0; i < _appCache.length; i++) {
                if (!shown[_appCache[i].label]) remaining.push(_appCache[i]);
            }
            remaining.sort(function(a, b) { return a.label.localeCompare(b.label); });
            let limit = Math.min(remaining.length, 50 - resultsModel.count);
            for (let i = 0; i < limit; i++) {
                resultsModel.append({ kind: "app", label: remaining[i].label, sublabel: "", glyph: "", actionData: remaining[i].exec, flag: remaining[i].terminal, desktopId: remaining[i].id });
            }
        } else {
            let filtered = [];
            for (let i = 0; i < _appCache.length; i++) {
                if (_appCache[i].label.toLowerCase().includes(q)) filtered.push(_appCache[i]);
            }
            filtered.sort(function(a, b) {
                let aS = a.label.toLowerCase().startsWith(q), bS = b.label.toLowerCase().startsWith(q);
                if (aS && !bS) return -1; if (!aS && bS) return 1;
                return a.label.localeCompare(b.label);
            });
            let limit = Math.min(filtered.length, 50);
            for (let i = 0; i < limit; i++) {
                resultsModel.append({ kind: "app", label: filtered[i].label, sublabel: "", glyph: "", actionData: filtered[i].exec, flag: filtered[i].terminal, desktopId: filtered[i].id });
            }
        }
    }

    // --- Commands (: prefix) ---
    readonly property var commandList: [
        { label: "Lock",     glyph: "󰌾", cmd: "loginctl lock-session" },
        { label: "Suspend",  glyph: "󰤄", cmd: "systemctl suspend" },
        { label: "Logout",   glyph: "󰍃", cmd: "uwsm check is-active >/dev/null 2>&1 && exec uwsm stop; hyprctl dispatch 'hl.dsp.exit()'" },
        { label: "Reboot",   glyph: "󰜉", cmd: "systemctl reboot --no-wall" },
        { label: "Shutdown", glyph: "⏻",  cmd: "systemctl poweroff --no-wall" }
    ]

    function filterCommands() {
        let q = query.substring(1).toLowerCase().trim();
        resultsModel.clear();
        for (let i = 0; i < commandList.length; i++) {
            let c = commandList[i];
            if (q === "" || c.label.toLowerCase().includes(q)) {
                resultsModel.append({ kind: "command", label: c.label, sublabel: "", glyph: c.glyph, actionData: c.cmd, flag: false, desktopId: "" });
            }
        }
    }

    // --- File search (/ prefix) ---
    Timer { id: fileDebounce; interval: 200; repeat: false; onTriggered: searchFiles() }

    function globToRegex(pattern) {
        let escaped = pattern.replace(/([.+^${}()|[\]\\])/g, '\\$1');
        escaped = escaped.replace(/\*/g, '.*');
        escaped = escaped.replace(/\?/g, '.');
        return escaped;
    }

    function searchFiles() {
        let q = query;
        if (q.startsWith("~/")) q = q.substring(2);
        else if (q.startsWith("/")) q = q.substring(1);
        q = q.trim();
        if (q.length < 2) { resultsModel.clear(); return; }
        let hasGlob = q.includes('*') || q.includes('?');
        fileSearchProcess.fdPattern = hasGlob ? globToRegex(q) : q;
        fileSearchProcess.fdIsRegex = hasGlob;
        fileSearchProcess.running = true;
    }

    Process {
        id: fileSearchProcess
        property string fdPattern: ""
        property bool fdIsRegex: false
        command: ["bash", "-c",
            "fd --hidden --max-results 40 --color never" +
            (fdIsRegex ? " --regex" : "") +
            " -- \"$1\" \"$HOME\" 2>/dev/null",
            "bash", fdPattern
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                resultsModel.clear();
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let path = lines[i].trim();
                    if (!path) continue;
                    let parts = path.split('/');
                    let filename = parts[parts.length - 1];
                    let glyph = "󰈔";
                    if (path.endsWith('/')) glyph = "󰉋";
                    else if (/\.(jpg|jpeg|png|gif|webp|svg|bmp)$/i.test(path)) glyph = "󰋩";
                    else if (/\.(mp4|mkv|avi|mov|webm)$/i.test(path)) glyph = "󰕧";
                    else if (/\.(mp3|flac|ogg|wav|m4a)$/i.test(path)) glyph = "󰎈";
                    else if (/\.(pdf|doc|docx|odt|txt|md)$/i.test(path)) glyph = "󰈙";
                    else if (/\.(zip|tar|gz|xz|7z|rar)$/i.test(path)) glyph = "󰗄";
                    else if (/\.(py|js|ts|rs|go|c|cpp|h|sh|qml|json|yaml|toml|conf)$/i.test(path)) glyph = "󰲋";
                    resultsModel.append({ kind: "file", label: filename, sublabel: path, glyph: glyph, actionData: path, flag: false, desktopId: "" });
                }
            }
        }
    }

    // =========================================================================
    // Activate — dispatch by kind
    // =========================================================================

    // Detached (setsid -f) so the launcher's Process returns at once. Under
    // uwsm (hypr/session.lua exports DOTFILES_UWSM) each app gets its own
    // unit; otherwise it would live and die with QuickShell's unit.
    readonly property bool _uwsm: (Quickshell.env("DOTFILES_UWSM") || "") !== ""
    function launch(argv) {
        let pre = root._uwsm ? ["setsid", "-f", "uwsm", "app", "--"]
                             : ["setsid", "-f", "systemd-run", "--user", "--scope", "--quiet", "--collect", "--"];
        launchProcess.command = pre.concat(argv);
        launchProcess.running = true;
    }

    function activateItem(index) {
        if (index < 0 || index >= resultsModel.count) return;
        let item = resultsModel.get(index);

        if (item.kind === "app") {
            recordLaunch(item.label);
            ShellBus.call("closeLauncher", "");
            if (item.flag) launch(["kitty", "-e", "bash", "-c", item.actionData]);
            else if (root._uwsm && item.desktopId) launch([item.desktopId.endsWith(".desktop") ? item.desktopId : item.desktopId + ".desktop"]);
            else launch(["bash", "-c", item.actionData]);
        } else if (item.kind === "command") {
            ShellBus.call("closeLauncher", "");
            launchProcess.command = ["bash", "-c", item.actionData];
            launchProcess.running = true;
        } else if (item.kind === "file") {
            ShellBus.call("closeLauncher", "");
            launch(["xdg-open", item.actionData]);
        }
    }

    // =========================================================================
    // UI
    // =========================================================================

    Column {
        id: contentCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Config.menuPadding
        spacing: Config.gapItem

        SearchField {
            id: search
            width: parent.width
            glyph: root.query.startsWith(":") ? "⏻"
                 : (root.query.startsWith("/") || root.query.startsWith("~/")) ? "󰉋" : "󰍉"
            placeholder: "Search apps..."
            onTextEdited: function(text) { root.query = text }
            onUpPressed: if (root.selectedIndex > 0) root.selectedIndex--
            onDownPressed: if (root.selectedIndex < resultsModel.count - 1) root.selectedIndex++
            onAccepted: root.activateItem(root.selectedIndex)
            onEscapePressed: ShellBus.call("closeLauncher", "")
        }

        Item {
            width: parent.width
            height: Math.min(resultsList.contentHeight, 5 * (Config.rowHeight + 1) + Config.rowHeight / 2)
            visible: resultsModel.count > 0

            ListView {
                id: resultsList
                SmoothScroll { flickable: resultsList }
                anchors.fill: parent
                model: resultsModel
                spacing: 1
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                currentIndex: root.selectedIndex
                highlightMoveDuration: 0

                onCurrentIndexChanged: {
                    if (currentIndex >= 0 && currentIndex < count)
                        positionViewAtIndex(currentIndex, ListView.Contain);
                }

                delegate: ListRow {
                    required property int index
                    required property var model
                    width: ListView.view.width
                    glyph: model.glyph || ""
                    label: model.label
                    sublabel: model.sublabel || ""
                    current: index === root.selectedIndex
                    onClicked: root.activateItem(index)
                    onHoveredChanged: if (hovered) root.selectedIndex = index
                }
            }

            ScrollFade { target: resultsList }
        }

        Label {
            visible: resultsModel.count === 0 && root.query !== ""
            text: (root.query.startsWith("/") || root.query.startsWith("~/")) ? "Searching..." : "No results"
            color: Theme.fgAlpha(Config.alphaMuted)
        }

        // Footer — same style as the overlay PanelFooter (in flow here)
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            topPadding: Config.gapTight
            text: ": commands  ·  / files  ·  Esc close"
            size: Config.textMeta
            color: Theme.fgAlpha(Config.alphaMuted)
        }
    }

    // =========================================================================
    // Processes
    // =========================================================================

    Process { id: launchProcess }
}
