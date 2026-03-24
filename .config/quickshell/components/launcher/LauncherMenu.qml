import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../globals"

PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    // --- Pages ---
    readonly property var pages: ["apps", "clipboard", "keybinds", "themes"]
    readonly property var pageLabels: ["Apps", "Clipboard", "Keybinds", "Themes"]
    property int pageIndex: 0
    property string currentPage: pages[pageIndex]

    // --- State ---
    property string query: ""
    property int selectedIndex: 0

    // --- Caches ---
    property var _appCache: []
    property bool _appsCached: false
    property var _keybindCache: []
    property bool _keybindsCached: false
    property var _history: []
    readonly property string _historyFile: "/.local/state/quickshell/launcher-history"

    // =========================================================================
    // Page Navigation
    // =========================================================================

    function setPage(page) {
        let idx = pages.indexOf(page);
        if (idx >= 0) {
            pageIndex = idx;
            currentPage = pages[idx];
            searchInput.text = "";
            query = "";
            selectedIndex = 0;
            loadPageData();
        }
    }

    function nextPage() {
        pageIndex = (pageIndex + 1) % pages.length;
        currentPage = pages[pageIndex];
        searchInput.text = "";
        query = "";
        selectedIndex = 0;
        loadPageData();
    }

    function prevPage() {
        pageIndex = (pageIndex - 1 + pages.length) % pages.length;
        currentPage = pages[pageIndex];
        searchInput.text = "";
        query = "";
        selectedIndex = 0;
        loadPageData();
    }

    function loadPageData() {
        switch (currentPage) {
            case "apps":
                if (!_appsCached) loadAppsProcess.running = true;
                else { loadHistory.running = true; filterApps(); }
                break;
            case "clipboard":
                loadClipboard.running = true;
                break;
            case "keybinds":
                if (!_keybindsCached) loadKeybinds.running = true;
                else filterKeybinds();
                break;
            case "themes":
                loadThemes.running = true;
                break;
        }
    }

    // =========================================================================
    // Visibility + Query Handling
    // =========================================================================

    onVisibleChanged: {
        if (visible) {
            searchInput.text = "";
            query = "";
            selectedIndex = 0;
            searchInput.forceActiveFocus();
            loadPageData();
        }
    }

    onQueryChanged: {
        selectedIndex = 0;
        if (currentPage === "apps") {
            if (query.startsWith(":")) filterCommands();
            else if (query.startsWith("/") || query.startsWith("~/")) { fileDebounce.restart(); }
            else filterApps();
        } else if (currentPage === "clipboard") {
            filterClipboard();
        } else if (currentPage === "keybinds") {
            filterKeybinds();
        } else if (currentPage === "themes") {
            filterThemes();
        }
    }

    function prefill(text) {
        searchInput.text = text;
        query = text;
        searchInput.cursorPosition = text.length;
    }

    // =========================================================================
    // Shared ListModel — all pages write here
    // =========================================================================

    ListModel { id: resultsModel }

    // =========================================================================
    // APPS — .desktop parser, history, commands, files
    // =========================================================================

    Process {
        id: loadHistory
        command: ["bash", "-c", "cat $HOME" + _historyFile + " 2>/dev/null | tail -50"]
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
                if (root.currentPage === "apps" && root.query === "" && root._appsCached) root.filterApps();
            }
        }
    }

    function recordLaunch(label) {
        recordProcess.command = ["bash", "-c",
            "mkdir -p $HOME/.local/state/quickshell && echo '" +
            label.replace(/'/g, "'\\''") + "' >> $HOME" + _historyFile +
            " && tail -200 $HOME" + _historyFile + " > $HOME" + _historyFile + ".tmp" +
            " && mv $HOME" + _historyFile + ".tmp $HOME" + _historyFile
        ];
        recordProcess.running = true;
    }
    Process { id: recordProcess }

    Process {
        id: loadAppsProcess
        command: ["python3", "-c", "\nimport configparser, glob, os, re\npaths = glob.glob('/usr/share/applications/*.desktop') + glob.glob(os.path.expanduser('~/.local/share/applications/*.desktop'))\nfor f in sorted(paths):\n    try:\n        c = configparser.ConfigParser(interpolation=None)\n        c.read(f)\n        s = c['Desktop Entry']\n        if s.get('NoDisplay','false').lower() == 'true': continue\n        if s.get('Hidden','false').lower() == 'true': continue\n        if s.get('Type','') != 'Application': continue\n        name = s.get('Name','')\n        if not name: continue\n        icon = s.get('Icon','')\n        ex = re.sub(r' %[fFuUdDnNickvm]', '', s.get('Exec',''))\n        term = s.get('Terminal','false').lower()\n        print(f'{name}\\t{icon}\\t{ex}\\t{term}')\n    except: pass\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                let cache = [];
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split('\t');
                    if (parts.length < 3 || !parts[0]) continue;
                    cache.push({ label: parts[0], exec: parts[2] || "", terminal: (parts[3] || "") === "true" });
                }
                root._appCache = cache;
                root._appsCached = true;
                loadHistory.running = true;
                root.filterApps();
            }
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
                        resultsModel.append({ kind: "app", label: _appCache[i].label, sublabel: "", glyph: "", actionData: _appCache[i].exec, flag: _appCache[i].terminal });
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
                resultsModel.append({ kind: "app", label: remaining[i].label, sublabel: "", glyph: "", actionData: remaining[i].exec, flag: remaining[i].terminal });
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
                resultsModel.append({ kind: "app", label: filtered[i].label, sublabel: "", glyph: "", actionData: filtered[i].exec, flag: filtered[i].terminal });
            }
        }
    }

    // --- Commands (: prefix on apps page) ---
    readonly property var commandList: [
        { label: "Lock",     glyph: "󰌾", cmd: "hyprlock" },
        { label: "Suspend",  glyph: "󰤄", cmd: "systemctl suspend" },
        { label: "Logout",   glyph: "󰍃", cmd: "hyprctl dispatch exit" },
        { label: "Reboot",   glyph: "󰜉", cmd: "systemctl reboot" },
        { label: "Shutdown", glyph: "⏻",  cmd: "systemctl poweroff" }
    ]

    function filterCommands() {
        let q = query.substring(1).toLowerCase().trim();
        resultsModel.clear();
        for (let i = 0; i < commandList.length; i++) {
            let c = commandList[i];
            if (q === "" || c.label.toLowerCase().includes(q)) {
                resultsModel.append({ kind: "command", label: c.label, sublabel: "", glyph: c.glyph, actionData: c.cmd, flag: false });
            }
        }
    }

    // --- File search (/ prefix on apps page) ---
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
        fileSearchProcess.running = true;
    }

    Process {
        id: fileSearchProcess
        property string fdPattern: ""
        command: ["bash", "-c",
            "fd --hidden --max-results 40 --color never" +
            (fdPattern.includes('.*') || fdPattern.includes('.') ? " --regex" : "") +
            " -- '" + fdPattern.replace(/'/g, "'\\''") + "'" +
            " $HOME 2>/dev/null"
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
                    resultsModel.append({ kind: "file", label: filename, sublabel: path, glyph: glyph, actionData: path, flag: false });
                }
            }
        }
    }

    // =========================================================================
    // CLIPBOARD — cliphist list, first line per item
    // =========================================================================

    property var _clipCache: []

    Process {
        id: loadClipboard
        command: ["bash", "-c", "cliphist list 2>/dev/null | head -50"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                let cache = [];
                for (let i = 0; i < lines.length; i++) {
                    let line = lines[i];
                    if (!line) continue;
                    // cliphist format: ID\tTEXT
                    let tabIdx = line.indexOf('\t');
                    let display = tabIdx >= 0 ? line.substring(tabIdx + 1) : line;
                    // Skip binary entries
                    if (display.startsWith("[[ binary data")) continue;
                    cache.push({ label: display.substring(0, 120), fullLine: line });
                }
                root._clipCache = cache;
                root.filterClipboard();
            }
        }
    }

    function filterClipboard() {
        let q = query.toLowerCase();
        resultsModel.clear();
        for (let i = 0; i < _clipCache.length; i++) {
            let c = _clipCache[i];
            if (q === "" || c.label.toLowerCase().includes(q)) {
                resultsModel.append({ kind: "clip", label: c.label, sublabel: "", glyph: "󰆏", actionData: c.fullLine, flag: false });
            }
        }
    }

    // =========================================================================
    // KEYBINDS — parse keybinds.conf
    // =========================================================================

    Process {
        id: loadKeybinds
        command: ["python3", "-c", "\nimport re, os\npath = os.path.expanduser('~/.config/hypr/keybinds.conf')\nin_sub = False\nfor l in open(path):\n    l = l.strip()\n    if 'submap = resize' in l: in_sub = True; continue\n    if 'submap = reset' in l: in_sub = False; continue\n    if in_sub: continue\n    m = re.match(r'bind\\w*\\s*=\\s*(.+)', l)\n    if not m: continue\n    p = [x.strip() for x in m.group(1).split(',')]\n    if len(p) < 3: continue\n    mod = p[0].replace('$mod','Super').replace('SHIFT','Shift').replace('CTRL','Ctrl').replace('ALT','Alt')\n    key = p[1].replace('XF86Audio','').replace('XF86MonBrightness','').replace('Caps_Lock','CapsLock')\n    disp, args = p[2], p[3].strip() if len(p) > 3 else ''\n    a = {'killactive':'Kill window','togglefloating':'Toggle float','fullscreen':'Fullscreen','pseudo':'Pseudo tile','togglesplit':'Toggle split','exit':'Exit Hyprland'}\n    if disp == 'exec':\n        act = re.sub(r'~/\\S*/','',args).replace('quickshell ipc call shell ','')\n        if act.startswith(\"bash -c '\"): act = act[9:]\n    elif disp in a: act = a[disp]\n    elif 'workspace' in disp: act = disp + ' ' + args\n    elif 'focus' in disp or 'swap' in disp: act = disp + ' ' + args\n    else: act = (disp + ' ' + args).strip()\n    combo = (mod + ' + ' + key).strip(' +')\n    print(act + '\\t' + combo)\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                let cache = [];
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split('\t');
                    if (parts.length < 2) continue;
                    cache.push({ label: parts[0], combo: parts[1] });
                }
                root._keybindCache = cache;
                root._keybindsCached = true;
                root.filterKeybinds();
            }
        }
    }

    function filterKeybinds() {
        let q = query.toLowerCase();
        resultsModel.clear();
        for (let i = 0; i < _keybindCache.length; i++) {
            let kb = _keybindCache[i];
            if (q === "" || kb.label.toLowerCase().includes(q) || kb.combo.toLowerCase().includes(q)) {
                resultsModel.append({ kind: "keybind", label: kb.label, sublabel: kb.combo, glyph: "󰌌", actionData: kb.combo, flag: false });
            }
        }
    }

    // =========================================================================
    // THEMES — read theme JSONs
    // =========================================================================

    property var _themeCache: []

    Process {
        id: loadThemes
        command: ["python3", "-c", "\nimport json, glob, os\ncur = open(os.path.expanduser('~/.config/themes/.current')).read().strip()\nfor f in sorted(glob.glob(os.path.expanduser('~/.config/themes/*.json'))):\n    d = json.load(open(f))\n    active = '1' if d['id'] == cur else '0'\n    print(d['name'] + '\\t' + d['id'] + '\\t' + active)\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                let cache = [];
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split('\t');
                    if (parts.length < 3) continue;
                    cache.push({ label: parts[0], themeId: parts[1], active: parts[2] === "1" });
                }
                root._themeCache = cache;
                root.filterThemes();
            }
        }
    }

    function filterThemes() {
        let q = query.toLowerCase();
        resultsModel.clear();
        for (let i = 0; i < _themeCache.length; i++) {
            let t = _themeCache[i];
            if (q === "" || t.label.toLowerCase().includes(q) || t.themeId.toLowerCase().includes(q)) {
                resultsModel.append({
                    kind: "theme",
                    label: (t.active ? "● " : "  ") + t.label,
                    sublabel: t.themeId,
                    glyph: "󰏘",
                    actionData: t.themeId,
                    flag: false
                });
            }
        }
    }

    // =========================================================================
    // Activate — dispatch by kind
    // =========================================================================

    function activateItem(index) {
        if (index < 0 || index >= resultsModel.count) return;
        let item = resultsModel.get(index);

        if (item.kind === "app") {
            recordLaunch(item.label);
            closeLauncherIpc.running = true;
            if (item.flag) { launchProcess.command = ["kitty", "-e", "bash", "-c", item.actionData]; }
            else { launchProcess.command = ["bash", "-c", "exec " + item.actionData + " &"]; }
            launchProcess.running = true;
        } else if (item.kind === "command") {
            closeLauncherIpc.running = true;
            launchProcess.command = ["bash", "-c", item.actionData];
            launchProcess.running = true;
        } else if (item.kind === "file") {
            closeLauncherIpc.running = true;
            launchProcess.command = ["xdg-open", item.actionData];
            launchProcess.running = true;
        } else if (item.kind === "clip") {
            clipCopyProcess.command = ["bash", "-c", "echo " + JSON.stringify(item.actionData) + " | cliphist decode | wl-copy"];
            clipCopyProcess.running = true;
            closeLauncherIpc.running = true;
        } else if (item.kind === "keybind") {
            keyCopyProcess.command = ["wl-copy", "--", item.actionData];
            keyCopyProcess.running = true;
            closeLauncherIpc.running = true;
        } else if (item.kind === "theme") {
            closeLauncherIpc.running = true;
            launchProcess.command = ["bash", "-c", "theme-switch " + item.actionData];
            launchProcess.running = true;
        }
    }

    // =========================================================================
    // UI — Backdrop
    // =========================================================================

    MouseArea {
        anchors.fill: parent
        onClicked: closeLauncherIpc.running = true
    }

    // =========================================================================
    // UI — Panel
    // =========================================================================

    Rectangle {
        id: panel
        width: 338
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: Config.barPosition === "top" ? parent.top : undefined
        anchors.bottom: Config.barPosition === "bottom" ? parent.bottom : undefined
        anchors.topMargin: Config.barPosition === "top" ? Config.barHeight + Config.barMargin + 4 : 0
        anchors.bottomMargin: Config.barPosition === "bottom" ? Config.barHeight + Config.barMargin + 4 : 0
        height: contentCol.implicitHeight + 2 * Config.menuPadding
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1
        radius: 8
        clip: true

        Behavior on height { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        MouseArea { anchors.fill: parent; onClicked: function(mouse) {} }

        Column {
            id: contentCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Config.menuPadding
            spacing: 6

            // =============================================================
            // Page Tabs
            // =============================================================

            Row {
                width: parent.width
                spacing: 0

                Repeater {
                    model: root.pageLabels

                    Text {
                        required property string modelData
                        required property int index
                        text: modelData
                        width: Math.floor(parent.width / root.pages.length)
                        horizontalAlignment: Text.AlignHCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: index === root.pageIndex ? Font.DemiBold : Font.Normal
                        color: index === root.pageIndex ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                        Behavior on color { ColorAnimation { duration: 150 } }

                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: root.setPage(root.pages[index])
                        }
                    }
                }
            }

            // =============================================================
            // Search Input
            // =============================================================

            Rectangle {
                width: parent.width; height: 36; radius: 6
                color: Theme.fgAlpha(Config.alphaHover)
                border.color: searchInput.activeFocus ? Theme.accent : Theme.fgAlpha(Config.alphaBorder)
                border.width: searchInput.activeFocus ? 2 : 1
                Behavior on border.color { ColorAnimation { duration: 150 } }

                Row {
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                    spacing: 6

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: Theme.fontFamily; font.pixelSize: 14
                        color: Theme.fgAlpha(Config.alphaMeta)
                        text: {
                            if (root.currentPage === "apps") {
                                if (root.query.startsWith(":")) return "⏻";
                                if (root.query.startsWith("/") || root.query.startsWith("~/")) return "󰉋";
                                return "󰍉";
                            }
                            if (root.currentPage === "clipboard") return "󰆏";
                            if (root.currentPage === "keybinds") return "󰌌";
                            if (root.currentPage === "themes") return "󰏘";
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
                            text: {
                                if (root.currentPage === "apps") return "Search apps...";
                                if (root.currentPage === "clipboard") return "Filter clipboard...";
                                if (root.currentPage === "keybinds") return "Filter keybinds...";
                                if (root.currentPage === "themes") return "Filter themes...";
                                return "Search...";
                            }
                        }

                        onTextChanged: root.query = text

                        Keys.onLeftPressed: function(event) {
                            if (searchInput.text === "") { root.prevPage(); event.accepted = true; }
                        }
                        Keys.onRightPressed: function(event) {
                            if (searchInput.text === "") { root.nextPage(); event.accepted = true; }
                        }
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
                        Keys.onEscapePressed: function(event) { closeLauncherIpc.running = true; event.accepted = true; }
                        Keys.onTabPressed: function(event) { root.nextPage(); event.accepted = true; }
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
                            radius: 6
                            color: index === root.selectedIndex
                                ? Theme.accentAlpha(Config.alphaActiveButton)
                                : (delegateMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")
                            Behavior on color { ColorAnimation { duration: 80 } }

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
                                font.family: Theme.fontFamily; font.pixelSize: 11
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
                    anchors.bottom: parent.bottom; width: parent.width; height: 20; radius: 8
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
                text: root.currentPage === "apps" && (root.query.startsWith("/") || root.query.startsWith("~/")) ? "Searching..." : "No results"
                color: Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            }

            // Footer
            Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

            Text {
                text: {
                    if (resultsModel.count > 0) return resultsModel.count + " results";
                    if (root.currentPage === "apps" && root.query === "") {
                        if (!root._appsCached) return "Loading...";
                        return ": commands  ·  / files";
                    }
                    if (root.query === "") {
                        if (root.currentPage === "clipboard") return "↵ paste  ·  ← → pages";
                        if (root.currentPage === "keybinds") return "↵ copy combo  ·  ← → pages";
                        if (root.currentPage === "themes") return "↵ apply  ·  ← → pages";
                    }
                    return "No matches";
                }
                color: Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: 11
            }
        }
    }

    // =========================================================================
    // Processes
    // =========================================================================

    Process { id: closeLauncherIpc; command: ["quickshell", "ipc", "call", "shell", "closeLauncher"] }
    Process { id: launchProcess }
    Process { id: clipCopyProcess }
    Process { id: keyCopyProcess }
}
