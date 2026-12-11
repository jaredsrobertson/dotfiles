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
    property var _entries: []
    property var _leftColumn: []
    property var _rightColumn: []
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

    function applyFilter() {
        let q = query.toLowerCase();

        // Filtering: flat list of matches, split evenly.
        if (q !== "") {
            let hits = [];
            for (let i = 0; i < _entries.length; i++) {
                let e = _entries[i];
                if (e.kind !== "keybind") continue;
                if (e.action.toLowerCase().includes(q) || e.combo.toLowerCase().includes(q))
                    hits.push(e);
            }
            let mid = Math.ceil(hits.length / 2);
            _leftColumn = hits.slice(0, mid);
            _rightColumn = hits.slice(mid);
            return;
        }

        // Unfiltered: never split a section across columns. Break at the
        // section boundary that best balances column height (header 36px,
        // row 30px — keep in sync with KeybindColumn).
        let total = 0;
        let starts = [];
        for (let i = 0; i < _entries.length; i++) {
            let isSection = _entries[i].kind === "section";
            if (isSection) starts.push({ index: i, before: total });
            total += isSection ? 36 : 30;
        }
        let split = Math.ceil(_entries.length / 2);
        let best = Infinity;
        for (let k = 0; k < starts.length; k++) {
            if (starts[k].index === 0) continue;
            let d = Math.abs(starts[k].before - total / 2);
            if (d < best) { best = d; split = starts[k].index; }
        }
        _leftColumn = _entries.slice(0, split);
        _rightColumn = _entries.slice(split);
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
    // Panel — centered, 75% of screen
    // =========================================================================

    Rectangle {
        id: panel
        width: Config.menuWidthOverlay
        height: parent.height * 0.75
        anchors.centerIn: parent
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1
        radius: 12
        clip: true

        // Swallow clicks inside panel
        MouseArea { anchors.fill: parent; onClicked: function(mouse) {} }

        // --- Header ---
        Item {
            id: headerRow
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 24
            height: 36

            Text {
                text: "Keybinds"
                color: Theme.accent
                font.family: Theme.fontFamily
                font.pixelSize: 20
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }

            // Search input
            Rectangle {
                width: 220; height: 36; radius: 6
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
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
        }

        Rectangle {
            id: separator
            anchors.top: headerRow.bottom
            anchors.topMargin: 12
            anchors.left: parent.left; anchors.right: parent.right
            anchors.leftMargin: 24; anchors.rightMargin: 24
            height: 1; color: Theme.fgAlpha(Config.alphaSeparator)
        }

        Text {
            id: countText
            anchors.top: separator.bottom; anchors.topMargin: 8
            anchors.left: parent.left; anchors.leftMargin: 24
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 11
            text: {
                let count = 0;
                for (let i = 0; i < _leftColumn.length; i++)
                    if (_leftColumn[i].kind === "keybind") count++;
                for (let i = 0; i < _rightColumn.length; i++)
                    if (_rightColumn[i].kind === "keybind") count++;
                return count + " keybinds";
            }
        }

        // --- Two-column scrollable area (KeybindColumn x2) ---
        Flickable {
            id: flick
            anchors.top: countText.bottom; anchors.topMargin: 8
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.leftMargin: 24; anchors.rightMargin: 24; anchors.bottomMargin: 16
            contentHeight: Math.max(leftCol.implicitHeight, rightCol.implicitHeight)
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                width: parent.width
                spacing: 32

                KeybindColumn {
                    id: leftCol
                    width: (parent.width - 32) / 2
                    entries: root._leftColumn
                }

                KeybindColumn {
                    id: rightCol
                    width: (parent.width - 32) / 2
                    entries: root._rightColumn
                }
            }
        }

        KineticScrollOverlay {
            anchors.top: countText.bottom; anchors.topMargin: 8
            anchors.left: parent.left; anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 24; anchors.rightMargin: 24; anchors.bottomMargin: 16
            target: flick
        }

        // Fade gradient at bottom when scrollable
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left; anchors.right: parent.right
            anchors.bottomMargin: 1; anchors.leftMargin: 1; anchors.rightMargin: 1
            height: 24; radius: 12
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
