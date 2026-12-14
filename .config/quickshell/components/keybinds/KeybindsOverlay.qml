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

    // --- Data ---
    readonly property int columnCount: 3
    readonly property int columnGap: 32
    property var _entries: []
    property var _columns: []          // columnCount arrays of entries
    property string query: ""

    onVisibleChanged: {
        if (visible) {
            if (_entries.length === 0) loadProcess.running = true;
            searchInput.text = "";
            query = "";
            searchInput.forceActiveFocus();
        }
    }

    onQueryChanged: applyFilter()

    // Row heights — keep in sync with KeybindColumn.
    function _h(e) { return e.kind === "section" ? 30 : 28 }

    function applyFilter() {
        let n = columnCount;
        let q = query.toLowerCase();

        // Filtering: flat list of matches, split evenly.
        if (q !== "") {
            let hits = _entries.filter(e => e.kind === "keybind"
                && (e.action.toLowerCase().includes(q) || e.combo.toLowerCase().includes(q)));
            let per = Math.ceil(hits.length / n);
            let cols = [];
            for (let c = 0; c < n; c++) cols.push(hits.slice(c * per, (c + 1) * per));
            _columns = cols;
            return;
        }

        // Unfiltered: never split a section across columns. Try every way to
        // cut at section boundaries into n columns and keep the one whose
        // tallest column is shortest (few sections, so brute force is cheap).
        let starts = [];               // entry index where each section starts
        let offset = [0];              // offset[i] = height of entries [0, i)
        for (let i = 0; i < _entries.length; i++) {
            if (_entries[i].kind === "section" && i > 0) starts.push(i);
            offset.push(offset[i] + _h(_entries[i]));
        }
        let end = _entries.length;
        let best = null, bestMax = Infinity;
        function search(from, picked) {
            if (picked.length === n - 1) {
                let cuts = [0].concat(picked, [end]);
                let tallest = 0;
                for (let c = 0; c < n; c++)
                    tallest = Math.max(tallest, offset[cuts[c + 1]] - offset[cuts[c]]);
                if (tallest < bestMax) { bestMax = tallest; best = cuts; }
                return;
            }
            for (let k = from; k < starts.length; k++)
                search(k + 1, picked.concat([starts[k]]));
        }
        search(0, []);
        if (!best) {                   // fewer sections than columns
            let per = Math.ceil(end / n);
            best = [];
            for (let c = 0; c <= n; c++) best.push(Math.min(c * per, end));
        }
        let cols = [];
        for (let c = 0; c < n; c++) cols.push(_entries.slice(best[c], best[c + 1]));
        _columns = cols;
    }

    // --- Live binds via parse-keybinds.py (hyprctl binds -j) ---
    Process {
        id: loadProcess
        command: ["python3", Config.scriptsDir + "/parse-keybinds.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                let entries = [];
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split('\t');
                    if (parts[0] === "section") {
                        entries.push({ kind: "section", action: parts[1] || "", combo: "" });
                    } else if (parts[0] === "keybind" && parts.length >= 3) {
                        entries.push({ kind: "keybind", action: parts[1], combo: parts[2] });
                    }
                }
                root._entries = entries;
                root.applyFilter();
            }
        }
    }

    // =========================================================================
    // Backdrop — click outside to close, keyboard handling
    // =========================================================================

    MouseArea {
        id: backdrop
        anchors.fill: parent
        focus: true
        onClicked: ShellBus.call("closeKeybinds", "")

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                ShellBus.call("closeKeybinds", "");
                event.accepted = true;
            }
        }
    }

    // =========================================================================
    // Panel — centered, shared overlay box (Config.overlayWidth/Height).
    // Content fills the top in columnCount columns; footer row has the filter
    // (left) and hints (centered). Order = keybinds.lua section order.
    // =========================================================================

    Rectangle {
        id: panel
        width: Math.min(Config.overlayWidth, parent.width - Config.overlayMargin)
        height: Math.min(Config.overlayHeight, parent.height - Config.overlayMargin)
        anchors.centerIn: parent
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1
        radius: Config.radiusPanel
        clip: true

        // Swallow clicks inside panel
        MouseArea { anchors.fill: parent; onClicked: function(mouse) {} }

        // --- Filter: footer row, left (content gets the full height) ---
        Rectangle {
            id: searchBar
            anchors.bottom: parent.bottom; anchors.bottomMargin: Config.panelBottom
            anchors.left: parent.left; anchors.leftMargin: Config.overlayPadding
            width: Config.footerFilterWidth
            height: Config.inputHeight; radius: Config.radiusControl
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
                    color: Theme.fgAlpha(Config.alphaMeta); text: "󰍉"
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
                        text: "Filter..."
                    }

                    onTextChanged: root.query = text
                    Keys.onEscapePressed: function(event) {
                        ShellBus.call("closeKeybinds", "");
                        event.accepted = true;
                    }
                }
            }
        }

        // --- Column area (KeybindColumn x columnCount) ---
        Flickable {
            id: flick
            anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: searchBar.top
            anchors.leftMargin: Config.overlayPadding; anchors.rightMargin: Config.overlayPadding; anchors.bottomMargin: Config.gapBlock
            contentHeight: colRow.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: colRow
                width: parent.width
                spacing: root.columnGap

                Repeater {
                    model: root._columns.length

                    KeybindColumn {
                        required property int index
                        width: (colRow.width - root.columnGap * (root.columnCount - 1)) / root.columnCount
                        entries: root._columns[index]
                    }
                }
            }
        }

        KineticScrollOverlay {
            anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
            anchors.left: parent.left; anchors.right: parent.right
            anchors.bottom: searchBar.top
            anchors.leftMargin: Config.overlayPadding; anchors.rightMargin: Config.overlayPadding; anchors.bottomMargin: Config.gapBlock
            target: flick
        }

        PanelFooter {
            id: footer
            text: "Esc close"
            anchors.bottom: undefined
            anchors.verticalCenter: searchBar.verticalCenter
        }

        // Fade gradient at the bottom of the list when scrollable
        Rectangle {
            anchors.bottom: flick.bottom
            anchors.left: flick.left; anchors.right: flick.right
            height: 24
            visible: flick.contentHeight > flick.height
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
            }
        }
    }

    // =========================================================================
    // Process
    // =========================================================================

}
