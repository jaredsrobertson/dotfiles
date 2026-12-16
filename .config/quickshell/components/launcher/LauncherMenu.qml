import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../globals"
import "../controls"

PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    // --- State ---
    property string query: ""
    // Text the field opens with (":" for the command palette). Set before
    // showing: the window maps asynchronously, so a prefill done right after
    // `visible = true` was wiped by onVisibleChanged.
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

    onVisibleChanged: {
        if (visible) {
            let t = openWith;
            openWith = "";
            if (!_appsCached) buildAppCache();
            searchInput.text = t;
            searchInput.cursorPosition = t.length;
            query = t;
            selectedIndex = 0;
            searchInput.forceActiveFocus();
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
        searchInput.text = text;
        query = text;
        searchInput.cursorPosition = text.length;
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
            if (root.visible && root.query === "") root.filterApps();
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
    // UI — Backdrop
    // =========================================================================

    MouseArea {
        anchors.fill: parent
        onClicked: ShellBus.call("closeLauncher", "")
    }

    // =========================================================================
    // UI — Panel
    // =========================================================================

    Rectangle {
        id: panel
        width: Config.menuWidthNarrow
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: Config.barPosition === "top" ? parent.top : undefined
        anchors.bottom: Config.barPosition === "bottom" ? parent.bottom : undefined
        anchors.topMargin: Config.barPosition === "top" ? Config.barHeight + Config.barMargin + 4 : 0
        anchors.bottomMargin: Config.barPosition === "bottom" ? Config.barHeight + Config.barMargin + 4 : 0
        height: contentCol.implicitHeight + 2 * Config.menuPadding
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1
        radius: Config.radiusPanel
        clip: true

        Behavior on height { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        MouseArea { anchors.fill: parent; onClicked: function(mouse) {} }

        Column {
            id: contentCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Config.menuPadding
            spacing: Config.gapItem

            // =============================================================
            // Search Input
            // =============================================================

            Rectangle {
                width: parent.width; height: Config.inputHeight; radius: Config.radiusControl
                color: Theme.fgAlpha(Config.alphaHover)
                border.color: searchInput.activeFocus ? Theme.accent : Theme.fgAlpha(Config.alphaBorder)
                border.width: searchInput.activeFocus ? 2 : 1
                Behavior on border.color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

                Row {
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                    spacing: 6

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: Theme.fontFamily; font.pixelSize: 14
                        color: Theme.fgAlpha(Config.alphaMeta)
                        text: {
                            if (root.query.startsWith(":")) return "⏻";
                            if (root.query.startsWith("/") || root.query.startsWith("~/")) return "󰉋";
                            return "󰍉";
                        }
                    }

                    TextInput {
                        id: searchInput
                        width: parent.width - 28
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        color: Theme.fg
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.bg
                        clip: true

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !searchInput.text
                            color: Theme.fgAlpha(Config.alphaMuted)
                            font: searchInput.font
                            text: "Search apps..."
                        }

                        onTextChanged: root.query = text

                        Keys.onUpPressed: function(event) {
                            if (root.selectedIndex > 0) root.selectedIndex--;
                            event.accepted = true;
                        }
                        Keys.onDownPressed: function(event) {
                            if (root.selectedIndex < resultsModel.count - 1) root.selectedIndex++;
                            event.accepted = true;
                        }
                        Keys.onReturnPressed: function(event) { root.activateItem(root.selectedIndex); event.accepted = true; }
                        Keys.onEnterPressed: function(event) { root.activateItem(root.selectedIndex); event.accepted = true; }
                        Keys.onEscapePressed: function(event) { ShellBus.call("closeLauncher", ""); event.accepted = true; }
                    }
                }
            }

            // =============================================================
            // Results List
            // =============================================================

            Item {
                width: parent.width
                height: Math.min(resultsList.contentHeight, 200)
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

                    onCurrentIndexChanged: {
                        if (currentIndex >= 0 && currentIndex < count)
                            positionViewAtIndex(currentIndex, ListView.Contain);
                    }

                    delegate: Item {
                        id: delegateItem
                        width: ListView.view.width
                        height: (model.sublabel || "") !== "" ? 48 : 36

                        Rectangle {
                            anchors.fill: parent
                            radius: Config.radiusControl
                            color: index === root.selectedIndex
                                ? Theme.accentAlpha(Config.alphaActiveButton)
                                : (delegateMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")
                            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

                            // Glyph
                            Text {
                                visible: (model.glyph || "") !== ""
                                text: model.glyph || ""
                                font.family: Theme.fontFamily; font.pixelSize: 14
                                color: index === root.selectedIndex ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                                anchors.left: parent.left; anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            // Label
                            Text {
                                id: mainLabel
                                text: model.label
                                color: index === root.selectedIndex ? Theme.accent : Theme.fg
                                font.family: Theme.fontFamily
                                font.pixelSize: Config.menuTextSize
                                font.weight: index === root.selectedIndex ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                                anchors.left: parent.left
                                anchors.leftMargin: (model.glyph || "") !== "" ? 30 : 10
                                anchors.right: parent.right; anchors.rightMargin: 10
                                anchors.verticalCenter: (model.sublabel || "") !== "" ? undefined : parent.verticalCenter
                                anchors.top: (model.sublabel || "") !== "" ? parent.top : undefined
                                anchors.topMargin: (model.sublabel || "") !== "" ? 6 : 0
                            }

                            // Sublabel
                            Text {
                                visible: (model.sublabel || "") !== ""
                                text: model.sublabel || ""
                                color: Theme.fgAlpha(Config.alphaMeta)
                                font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                                elide: Text.ElideMiddle
                                anchors.left: parent.left
                                anchors.leftMargin: (model.glyph || "") !== "" ? 30 : 10
                                anchors.right: parent.right; anchors.rightMargin: 10
                                anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                            }

                            MouseArea {
                                id: delegateMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activateItem(index)
                                onPositionChanged: root.selectedIndex = index
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom; width: parent.width; height: 20; radius: Config.radiusPanel
                    visible: resultsList.contentHeight > resultsList.height
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
                    }
                }
            }

            // Empty state
            Text {
                visible: resultsModel.count === 0 && root.query !== ""
                text: (root.query.startsWith("/") || root.query.startsWith("~/")) ? "Searching..." : "No results"
                color: Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            }

            // Footer — same style as the overlay PanelFooter (this panel is
            // a Column, so it is placed in flow rather than anchored)
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: Config.gapItem
                text: ": commands  ·  / files  ·  Esc close"
                color: Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
            }
        }
    }

    // =========================================================================
    // Processes
    // =========================================================================

    Process { id: launchProcess }
}
