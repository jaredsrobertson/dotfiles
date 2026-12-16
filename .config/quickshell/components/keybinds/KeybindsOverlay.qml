import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"
import "../controls"

// Keybind help (SUPER+/): live binds from Hyprland in columnCount columns,
// filter in the footer. Order = keybinds.lua section order.
ShellOverlay {
    id: root

    onDismissed: ShellBus.call("closeKeybinds", "")

    // --- Data ---
    readonly property int columnCount: 3
    readonly property int columnGap: 32
    property var _entries: []
    property var _columns: []          // columnCount arrays of entries
    property string query: ""

    onShownChanged: {
        if (shown) {
            if (_entries.length === 0) loadProcess.running = true;
            search.setText("");
            query = "";
            search.focusInput();
        }
    }

    onQueryChanged: applyFilter()

    // Row heights — same as KeybindColumn (sectionHeight / rowHeight).
    function _h(e) { return e.kind === "section" ? Config.rowHeight : Config.rowHeight - Config.gapTight }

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
    // Panel content: columns fill the top; footer row = filter (left) + hints
    // =========================================================================

    SearchField {
        id: search
        anchors.bottom: parent.bottom; anchors.bottomMargin: Config.panelBottom
        anchors.left: parent.left; anchors.leftMargin: Config.overlayPadding
        width: Config.footerFilterWidth
        placeholder: "Filter..."
        onTextEdited: function(text) { root.query = text }
        onEscapePressed: ShellBus.call("closeKeybinds", "")
    }

    Flickable {
        id: flick
        SmoothScroll { flickable: flick }
        anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: search.top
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

    ScrollFade { target: flick }

    PanelFooter {
        text: "Esc close"
        anchors.bottom: undefined
        anchors.verticalCenter: search.verticalCenter
    }
}
