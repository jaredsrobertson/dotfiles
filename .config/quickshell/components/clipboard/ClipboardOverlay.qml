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
    property var _clipCache: []
    property var _imageCache: []
    property string query: ""
    property int selectedIndex: 0
    property int selectedImageIndex: -1
    property bool hasImages: false
    property int _loadTimestamp: 0
    property int _lastLoadTime: 0

    onVisibleChanged: {
        if (visible) {
            searchInput.text = "";
            query = "";
            selectedIndex = 0;
            selectedImageIndex = -1;
            searchInput.forceActiveFocus();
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
    // Backdrop
    // =========================================================================

    MouseArea {
        anchors.fill: parent
        onClicked: ShellBus.call("closeClipboard", "")
    }

    // =========================================================================
    // Panel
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

        MouseArea { anchors.fill: parent; onClicked: function(mouse) {} }

        // Footer row: filter (left), hints (centered), "Clear all" (right)
        Text {
            id: clearAll
            text: "Clear all"
            color: clearMa.containsMouse ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
            anchors.right: parent.right; anchors.rightMargin: Config.overlayPadding
            anchors.verticalCenter: searchBar.verticalCenter
            visible: clipModel.count > 0 || imageModel.count > 0
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

            MouseArea {
                id: clearMa
                anchors.fill: parent; hoverEnabled: true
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

        // --- Filter ---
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

                    Keys.onUpPressed: function(event) {
                        if (root.selectedIndex > 0) root.selectedIndex--;
                        event.accepted = true;
                    }
                    Keys.onDownPressed: function(event) {
                        if (root.selectedIndex < clipModel.count - 1) root.selectedIndex++;
                        event.accepted = true;
                    }
                    Keys.onReturnPressed: function(event) { root.pasteTextItem(root.selectedIndex); event.accepted = true; }
                    Keys.onEnterPressed: function(event) { root.pasteTextItem(root.selectedIndex); event.accepted = true; }
                    Keys.onEscapePressed: function(event) { ShellBus.call("closeClipboard", ""); event.accepted = true; }
                }
            }
        }

        // =====================================================================
        // Two-pane content area
        // =====================================================================

        Item {
            id: contentArea
            anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
            anchors.left: parent.left; anchors.right: parent.right
            anchors.bottom: searchBar.top; anchors.bottomMargin: Config.gapBlock
            anchors.leftMargin: Config.overlayPadding; anchors.rightMargin: Config.overlayPadding

            // =================================================================
            // LEFT PANE — Text entries
            // =================================================================

            Item {
                id: textPane
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                width: parent.width * 0.40

                // Count
                Text {
                    id: textCount
                    anchors.top: parent.top
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                    text: "Text"
                }

                Text {
                    visible: clipModel.count === 0 && root.query === ""
                    text: "No text entries"
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    anchors.top: textCount.bottom; anchors.topMargin: 12
                }

                Text {
                    visible: clipModel.count === 0 && root.query !== ""
                    text: "No matches"
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    anchors.top: textCount.bottom; anchors.topMargin: 12
                }

                ListView {
                    id: clipList
                    anchors.top: textCount.bottom; anchors.topMargin: 8
                    anchors.left: parent.left
                    anchors.right: parent.right; anchors.rightMargin: 8
                    anchors.bottom: parent.bottom
                    model: clipModel
                    spacing: 2
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    currentIndex: root.selectedIndex
                    interactive: false

                    onCurrentIndexChanged: {
                        if (currentIndex >= 0 && currentIndex < count)
                            positionViewAtIndex(currentIndex, ListView.Contain);
                    }

                    delegate: Item {
                        id: clipDelegate
                        width: ListView.view.width
                        height: clipRow.height + (textDivider.visible ? textDivider.height + 4 : 0)

                        Rectangle {
                            id: clipRow
                            width: parent.width
                            height: clipContent.implicitHeight + 20
                            radius: Config.radiusControl
                            color: index === root.selectedIndex
                                ? Theme.accentAlpha(Config.alphaActiveButton)
                                : (clipDelegateMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")
                            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

                            Text {
                                id: clipContent
                                text: model.label
                                color: index === root.selectedIndex ? Theme.accent : Theme.fg
                                font.family: Theme.fontFamily
                                font.pixelSize: Config.menuTextSize
                                font.weight: index === root.selectedIndex ? Font.DemiBold : Font.Normal
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                anchors.left: parent.left; anchors.leftMargin: 14
                                anchors.right: deleteBtn.left; anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Text {
                                id: deleteBtn
                                text: "󰅖"
                                color: deleteMa.containsMouse ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
                                font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                                anchors.right: parent.right; anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                visible: clipDelegateMa.containsMouse || index === root.selectedIndex
                                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

                                MouseArea {
                                    id: deleteMa
                                    anchors.fill: parent; anchors.margins: -4
                                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.deleteTextItem(index)
                                }
                            }

                            MouseArea {
                                id: clipDelegateMa
                                anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(mouse) {
                                    if (mouse.button === Qt.RightButton) root.deleteTextItem(index);
                                    else root.pasteTextItem(index);
                                }
                                onPositionChanged: root.selectedIndex = index
                            }
                        }

                        Rectangle {
                            id: textDivider
                            anchors.top: clipRow.bottom; anchors.topMargin: 1
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 6; anchors.rightMargin: 6
                            height: 1
                            color: Theme.fgAlpha(Config.alphaSeparator)
                            visible: index < clipModel.count - 1
                        }
                    }
                }

                // Text pane fade
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right; anchors.rightMargin: 8
                    height: 24; radius: Config.radiusPanel
                    visible: clipList.contentHeight > clipList.height
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
                    }
                }

				KineticScrollOverlay {
                    anchors.top: textCount.bottom; anchors.topMargin: 8
                    anchors.left: parent.left
                    anchors.right: parent.right; anchors.rightMargin: 8
                    anchors.bottom: parent.bottom
                    target: clipList
                }
                
            }

            // =================================================================
            // Vertical divider
            // =================================================================

            Rectangle {
                id: paneDivider
                visible: true
                anchors.top: parent.top; anchors.topMargin: 20
                anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                anchors.left: textPane.right; anchors.leftMargin: 4
                width: 1
                color: Theme.fgAlpha(Config.alphaSeparator)
            }

            // =================================================================
            // RIGHT PANE — Image thumbnails
            // =================================================================

            Item {
                id: imagePane
                visible: true
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: paneDivider.right; anchors.leftMargin: 8
                anchors.right: parent.right

                // Count
                Text {
                    id: imageCount
                    anchors.top: parent.top
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                    text: "Images"
                }

                Text {
                    visible: imageModel.count === 0
                    anchors.top: imageCount.bottom; anchors.topMargin: 12
                    text: "No image entries"
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                }

                Flickable {
                    id: imageFlick
                    anchors.top: imageCount.bottom; anchors.topMargin: 8
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    contentHeight: imageGrid.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: imageGrid
                        width: parent.width
                        spacing: 6

                        // 3-column grid via Flow
                        Grid {
                            id: thumbGrid
                            width: parent.width
                            columns: 3
                            spacing: 6
                            property real cellW: (width - spacing * 2) / 3

                            Repeater {
                                model: imageModel.count

                                Rectangle {
                                    id: imgDelegate
                                    property var imgData: index < root._imageCache.length ? root._imageCache[index] : null
                                    property bool isSelected: index === root.selectedImageIndex

                                    width: thumbGrid.cellW
                                    height: thumbGrid.cellW + 20
                                    radius: Config.radiusCard
                                    color: isSelected
                                        ? Theme.accentAlpha(Config.alphaActiveButton)
                                        : (imgHoverMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")
                                    border.color: isSelected ? Theme.accent : "transparent"
                                    border.width: isSelected ? 1 : 0
                                    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

                                    Image {
                                        id: thumbImage
                                        anchors.top: parent.top; anchors.topMargin: 4
                                        anchors.left: parent.left; anchors.leftMargin: 4
                                        anchors.right: parent.right; anchors.rightMargin: 4
                                        height: thumbGrid.cellW - 8
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                        cache: false
                                        source: imgDelegate.imgData
                                            ? "file://" + imgDelegate.imgData.filePath + "?t=" + root._loadTimestamp
                                            : ""
                                    }

                                    // Size label
                                    Text {
                                        anchors.bottom: parent.bottom; anchors.bottomMargin: 3
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: imgDelegate.imgData ? imgDelegate.imgData.sizeLabel : ""
                                        color: Theme.fgAlpha(Config.alphaMeta)
                                        font.family: Theme.fontFamily; font.pixelSize: Config.textBadge
                                        elide: Text.ElideRight
                                        width: parent.width - 8
                                        horizontalAlignment: Text.AlignHCenter
                                    }

                                    // Delete button
                                    Text {
                                        text: "󰅖"
                                        color: imgDelMa.containsMouse ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
                                        font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                                        anchors.top: parent.top; anchors.topMargin: 2
                                        anchors.right: parent.right; anchors.rightMargin: 4
                                        visible: imgHoverMa.containsMouse || imgDelegate.isSelected
                                        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

                                        MouseArea {
                                            id: imgDelMa
                                            anchors.fill: parent; anchors.margins: -4
                                            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.deleteImageItem(index)
                                        }
                                    }

                                    MouseArea {
                                        id: imgHoverMa
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: function(mouse) {
                                            if (mouse.button === Qt.RightButton) root.deleteImageItem(index);
                                            else root.pasteImageItem(index);
                                        }
                                        onEntered: root.selectedImageIndex = index
                                    }
                                }
                            }
                        }
                    }
                }

                // Image pane fade
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left; anchors.right: parent.right
                    height: 24; radius: Config.radiusPanel
                    visible: imageFlick.contentHeight > imageFlick.height
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
                    }
                }

				KineticScrollOverlay {
                    anchors.fill: imageFlick
                    target: imageFlick
                }
                
            }
        }

        PanelFooter {
            id: footer
            text: "↵ paste  ·  right-click delete  ·  Esc close"
            anchors.bottom: undefined
            anchors.verticalCenter: searchBar.verticalCenter
        }
    }

    // =========================================================================
    // Processes
    // =========================================================================

    Process { id: pasteProcess }
    Process { id: deleteProcess }
    Process { id: clearAllProcess; command: ["cliphist", "wipe"] }
}
