import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"
import "../controls"

// Clipboard history (SUPER+Shift+V): text entries left, image thumbnails
// right, filter in the footer.
ShellOverlay {
    id: root

    onDismissed: ShellBus.call("closeClipboard", "")

    // --- State ---
    property var _clipCache: []
    property var _imageCache: []
    property string query: ""
    property int selectedIndex: 0
    property int selectedImageIndex: -1
    property bool hasImages: false
    property int _loadTimestamp: 0
    property int _lastLoadTime: 0

    onShownChanged: {
        if (shown) {
            search.setText("");
            query = "";
            selectedIndex = 0;
            selectedImageIndex = -1;
            search.focusInput();
            _loadTimestamp = Date.now();
            let now = Date.now();
            if (now - _lastLoadTime > 2000) {
                loadClipboard.running = true;
                loadImages.running = true;
                _lastLoadTime = now;
            }
        }
    }

    onQueryChanged: {
        selectedIndex = 0;
        filterClipboard();
    }

    // =========================================================================
    // Text Data
    // =========================================================================

    ListModel { id: clipModel }

    Process {
        id: loadClipboard
        command: ["bash", "-c", "cliphist list 2>/dev/null | head -80"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                let cache = [];
                for (let i = 0; i < lines.length; i++) {
                    let line = lines[i];
                    if (!line) continue;
                    let tabIdx = line.indexOf('\t');
                    let display = tabIdx >= 0 ? line.substring(tabIdx + 1) : line;
                    if (display.startsWith("[[ binary data")) continue;
                    cache.push({ label: display.substring(0, 200), fullLine: line });
                }
                root._clipCache = cache;
                root.filterClipboard();
            }
        }
    }

    function filterClipboard() {
        let q = query.toLowerCase();
        clipModel.clear();
        for (let i = 0; i < _clipCache.length; i++) {
            let c = _clipCache[i];
            if (q === "" || c.label.toLowerCase().includes(q)) {
                clipModel.append({ label: c.label, fullLine: c.fullLine });
            }
        }
    }

    function pasteTextItem(index) {
        if (index < 0 || index >= clipModel.count) return;
        let item = clipModel.get(index);
        pasteProcess.command = ["" + Config.scriptsDir + "/cliphist-action.sh", "paste", item.fullLine];
        pasteProcess.running = true;
        ShellBus.call("closeClipboard", "");
    }

    function deleteTextItem(index) {
        if (index < 0 || index >= clipModel.count) return;
        let item = clipModel.get(index);
        deleteProcess.command = ["" + Config.scriptsDir + "/cliphist-action.sh", "delete", item.fullLine];
        deleteProcess.running = true;
        let label = item.label;
        clipModel.remove(index);
        for (let i = 0; i < _clipCache.length; i++) {
            if (_clipCache[i].label === label) {
                _clipCache.splice(i, 1);
                break;
            }
        }
        if (selectedIndex >= clipModel.count && selectedIndex > 0) selectedIndex--;
    }

    // =========================================================================
    // Image Data
    // =========================================================================

    ListModel { id: imageModel }

    Process {
        id: loadImages
        command: ["python3", Config.scriptsDir + "/cliphist-images.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                imageModel.clear();
                let lines = text.trim().split('\n');
                let cache = [];
                for (let i = 0; i < lines.length; i++) {
                    let line = lines[i].trim();
                    if (!line) continue;
                    // Format: fullLine\tfilepath\tsize_label
                    let lastTab = line.lastIndexOf('\t');
                    if (lastTab < 0) continue;
                    let sizeLabel = line.substring(lastTab + 1);
                    let rest = line.substring(0, lastTab);
                    let secondTab = rest.lastIndexOf('\t');
                    if (secondTab < 0) continue;
                    let filePath = rest.substring(secondTab + 1);
                    let fullLine = rest.substring(0, secondTab);
                    cache.push({ fullLine: fullLine, filePath: filePath, sizeLabel: sizeLabel });
                    imageModel.append({ fullLine: fullLine, filePath: filePath, sizeLabel: sizeLabel });
                }
                root._imageCache = cache;
                root.hasImages = cache.length > 0;
            }
        }
    }

    function pasteImageItem(index) {
        if (index < 0 || index >= imageModel.count) return;
        let item = imageModel.get(index);
        pasteProcess.command = ["" + Config.scriptsDir + "/cliphist-action.sh", "paste", item.fullLine];
        pasteProcess.running = true;
        ShellBus.call("closeClipboard", "");
    }

    function deleteImageItem(index) {
        if (index < 0 || index >= imageModel.count) return;
        let item = imageModel.get(index);
        deleteProcess.command = ["" + Config.scriptsDir + "/cliphist-action.sh", "delete-image", item.fullLine, item.filePath];
        deleteProcess.running = true;
        imageModel.remove(index);
        _imageCache.splice(index, 1);
        hasImages = _imageCache.length > 0;
        if (selectedImageIndex >= imageModel.count) selectedImageIndex = -1;
    }

    // =========================================================================
    // Panel content
    // =========================================================================

    // Footer row: filter (left), hints (centered), "Clear all" (right)
    SearchField {
        id: search
        anchors.bottom: parent.bottom; anchors.bottomMargin: Config.panelBottom
        anchors.left: parent.left; anchors.leftMargin: Config.overlayPadding
        width: Config.footerFilterWidth
        placeholder: "Filter..."
        onTextEdited: function(text) { root.query = text }
        onUpPressed: if (root.selectedIndex > 0) root.selectedIndex--
        onDownPressed: if (root.selectedIndex < clipModel.count - 1) root.selectedIndex++
        onAccepted: root.pasteTextItem(root.selectedIndex)
        onEscapePressed: ShellBus.call("closeClipboard", "")
    }

    PanelFooter {
        text: "↵ paste  ·  right-click delete  ·  Esc close"
        anchors.bottom: undefined
        anchors.verticalCenter: search.verticalCenter
    }

    Label {
        anchors.right: parent.right; anchors.rightMargin: Config.overlayPadding
        anchors.verticalCenter: search.verticalCenter
        visible: clipModel.count > 0 || imageModel.count > 0
        text: "Clear all"
        size: Config.textSmall
        color: clearMa.containsMouse ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }

        MouseArea {
            id: clearMa
            anchors.fill: parent; anchors.margins: -Config.gapTight
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                clearAllProcess.running = true;
                root._clipCache = [];
                root._imageCache = [];
                clipModel.clear();
                imageModel.clear();
                root.hasImages = false;
            }
        }
    }

    Item {
        id: contentArea
        anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
        anchors.left: parent.left; anchors.right: parent.right
        anchors.bottom: search.top; anchors.bottomMargin: Config.gapBlock
        anchors.leftMargin: Config.overlayPadding; anchors.rightMargin: Config.overlayPadding

        // =================================================================
        // Left pane — text entries
        // =================================================================

        Item {
            id: textPane
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: parent.width * 0.40

            Label {
                id: textHeader
                text: "Text"
                size: Config.textMeta
                color: Theme.fgAlpha(Config.alphaMuted)
            }

            Label {
                visible: clipModel.count === 0
                anchors.top: textHeader.bottom; anchors.topMargin: Config.gapBlock
                text: root.query === "" ? "No text entries" : "No matches"
                color: Theme.fgAlpha(Config.alphaMuted)
            }

            ListView {
                id: clipList
                SmoothScroll { flickable: clipList }
                anchors.top: textHeader.bottom; anchors.topMargin: Config.gapItem
                anchors.left: parent.left
                anchors.right: parent.right; anchors.rightMargin: Config.gapItem
                anchors.bottom: parent.bottom
                model: clipModel
                spacing: Config.gapTight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                currentIndex: root.selectedIndex
                interactive: false

                onCurrentIndexChanged: {
                    if (currentIndex >= 0 && currentIndex < count)
                        positionViewAtIndex(currentIndex, ListView.Contain);
                }

                delegate: Rectangle {
                    id: clipRow
                    required property int index
                    required property var model
                    readonly property bool isSel: index === root.selectedIndex
                    width: ListView.view.width
                    height: clipContent.implicitHeight + 2 * Config.gapBlock
                    radius: Config.radiusControl
                    color: isSel ? Theme.activeBg : (clipMa.containsMouse ? Theme.hoverBg : "transparent")
                    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }

                    MouseArea {
                        id: clipMa
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) root.deleteTextItem(clipRow.index);
                            else root.pasteTextItem(clipRow.index);
                        }
                        onPositionChanged: root.selectedIndex = clipRow.index
                    }

                    Label {
                        id: clipContent
                        anchors.left: parent.left; anchors.leftMargin: Config.gapBlock
                        anchors.right: deleteBtn.left; anchors.rightMargin: Config.gapItem
                        anchors.verticalCenter: parent.verticalCenter
                        text: clipRow.model.label
                        color: clipRow.isSel ? Theme.accent : Theme.fg
                        bold: clipRow.isSel
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 3
                    }

                    Glyph {
                        id: deleteBtn
                        anchors.right: parent.right; anchors.rightMargin: Config.gapBlock
                        anchors.verticalCenter: parent.verticalCenter
                        visible: clipMa.containsMouse || deleteMa.containsMouse || clipRow.isSel
                        text: "󰅖"
                        size: Config.textSmall
                        color: deleteMa.containsMouse ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
                        MouseArea {
                            id: deleteMa
                            anchors.fill: parent; anchors.margins: -Config.gapTight
                            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.deleteTextItem(clipRow.index)
                        }
                    }
                }
            }

            ScrollFade { target: clipList }
        }

        // Vertical divider
        Rectangle {
            id: paneDivider
            anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
            anchors.bottom: parent.bottom; anchors.bottomMargin: Config.gapItem
            anchors.left: textPane.right; anchors.leftMargin: Config.gapTight
            width: 1
            color: Theme.separatorColor
        }

        // =================================================================
        // Right pane — image thumbnails (3-column grid)
        // =================================================================

        Item {
            id: imagePane
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: paneDivider.right; anchors.leftMargin: Config.gapItem
            anchors.right: parent.right

            Label {
                id: imageHeader
                text: "Images"
                size: Config.textMeta
                color: Theme.fgAlpha(Config.alphaMuted)
            }

            Label {
                visible: imageModel.count === 0
                anchors.top: imageHeader.bottom; anchors.topMargin: Config.gapBlock
                text: "No image entries"
                color: Theme.fgAlpha(Config.alphaMuted)
            }

            Flickable {
                id: imageFlick
                SmoothScroll { flickable: imageFlick }
                anchors.top: imageHeader.bottom; anchors.topMargin: Config.gapItem
                anchors.left: parent.left; anchors.right: parent.right
                anchors.bottom: parent.bottom
                contentHeight: thumbGrid.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Grid {
                    id: thumbGrid
                    width: parent.width
                    columns: 3
                    spacing: Config.gapItem
                    readonly property real cellW: (width - spacing * 2) / 3

                    Repeater {
                        model: imageModel.count

                        Rectangle {
                            id: imgDelegate
                            required property int index
                            readonly property var imgData: index < root._imageCache.length ? root._imageCache[index] : null
                            readonly property bool isSelected: index === root.selectedImageIndex

                            width: thumbGrid.cellW
                            height: thumbGrid.cellW + Config.controlSm
                            radius: Config.radiusCard
                            color: isSelected ? Theme.activeBg : (imgMa.containsMouse ? Theme.hoverBg : Theme.cardBg)
                            border.color: isSelected ? Theme.accent : "transparent"
                            border.width: 1
                            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }

                            MouseArea {
                                id: imgMa
                                anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(mouse) {
                                    if (mouse.button === Qt.RightButton) root.deleteImageItem(imgDelegate.index);
                                    else root.pasteImageItem(imgDelegate.index);
                                }
                                onEntered: root.selectedImageIndex = imgDelegate.index
                            }

                            Image {
                                anchors.top: parent.top; anchors.topMargin: Config.gapTight
                                anchors.left: parent.left; anchors.leftMargin: Config.gapTight
                                anchors.right: parent.right; anchors.rightMargin: Config.gapTight
                                height: thumbGrid.cellW - 2 * Config.gapTight
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                smooth: true
                                cache: false
                                source: imgDelegate.imgData
                                    ? "file://" + imgDelegate.imgData.filePath + "?t=" + root._loadTimestamp
                                    : ""
                            }

                            Label {
                                anchors.bottom: parent.bottom; anchors.bottomMargin: Config.gapTight
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: parent.width - 2 * Config.gapItem
                                horizontalAlignment: Text.AlignHCenter
                                text: imgDelegate.imgData ? imgDelegate.imgData.sizeLabel : ""
                                size: Config.textBadge
                                color: Theme.fgAlpha(Config.alphaMeta)
                            }

                            Glyph {
                                anchors.top: parent.top; anchors.topMargin: Config.gapTight
                                anchors.right: parent.right; anchors.rightMargin: Config.gapTight
                                visible: imgMa.containsMouse || imgDelMa.containsMouse || imgDelegate.isSelected
                                text: "󰅖"
                                size: Config.textMeta
                                color: imgDelMa.containsMouse ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
                                MouseArea {
                                    id: imgDelMa
                                    anchors.fill: parent; anchors.margins: -Config.gapTight
                                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.deleteImageItem(imgDelegate.index)
                                }
                            }
                        }
                    }
                }
            }

            ScrollFade { target: imageFlick }
        }
    }

    // =========================================================================
    // Processes
    // =========================================================================

    Process { id: pasteProcess }
    Process { id: deleteProcess }
    Process { id: clearAllProcess; command: ["cliphist", "wipe"] }
}
