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

    // --- Data ---
    property var _themes: []

    onVisibleChanged: {
        if (visible) {
            loadThemes.running = true;
            backdrop.forceActiveFocus();
        }
    }

    // =========================================================================
    // Load all theme data (colors included) as JSON
    // =========================================================================

    Process {
        id: loadThemes
        command: ["python3", "-c", "\nimport json, glob, os\ncur = open(os.path.expanduser('~/.config/themes/.current')).read().strip()\nresult = []\nfor f in sorted(glob.glob(os.path.expanduser('~/.config/themes/*.json'))):\n    try:\n        d = json.load(open(f))\n        result.append({'name': d['name'], 'id': d['id'], 'active': d['id'] == cur, 'colors': d['colors']})\n    except: pass\nprint(json.dumps(result))\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root._themes = JSON.parse(text);
                } catch (e) {
                    root._themes = [];
                }
            }
        }
    }

    // =========================================================================
    // Apply theme
    // =========================================================================

    function applyTheme(themeId) {
        switchThemeIpc.command = ["quickshell", "ipc", "call", "shell", "switchTheme", themeId];
        switchThemeIpc.running = true;
        refreshTimer.restart();
    }

    Process { id: switchThemeIpc }
    Timer { id: refreshTimer; interval: 1500; repeat: false; onTriggered: loadThemes.running = true }

    // =========================================================================
    // Backdrop
    // =========================================================================

    MouseArea {
        id: backdrop
        anchors.fill: parent
        focus: true
        onClicked: closeProcess.running = true

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                closeProcess.running = true;
                event.accepted = true;
            }
        }
    }

    // =========================================================================
    // Panel
    // =========================================================================

    Rectangle {
        id: panel
        width: Config.menuWidthWide
        height: Math.min(contentCol.implicitHeight + 2 * 24, parent.height * 0.80)
        anchors.centerIn: parent
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1
        radius: 12
        clip: true

        MouseArea { anchors.fill: parent; onClicked: function(mouse) {} }

        Flickable {
            id: flick
            anchors.fill: parent; anchors.margins: 24
            contentHeight: contentCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: contentCol
                width: parent.width
                spacing: 16

                // --- Header ---
                Item {
                    width: parent.width; height: 32

                    Text {
                        text: "Themes"
                        color: Theme.accent
                        font.family: Theme.fontFamily
                        font.pixelSize: 20
                        font.weight: Font.DemiBold
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: root._themes.length + " themes"
                        color: Theme.fgAlpha(Config.alphaMuted)
                        font.family: Theme.fontFamily; font.pixelSize: 11
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

                // =============================================================
                // Theme Grid — 2 columns, each card in its own theme colors
                // =============================================================

                Grid {
                    id: themeGrid
                    width: parent.width
                    columns: 2
                    spacing: 12
                    property real cellW: (width - spacing) / 2

                    Repeater {
                        model: root._themes.length

                        // =====================================================
                        // Theme Card
                        // =====================================================

                        Rectangle {
                            id: card
                            property var t: root._themes[index]
                            property var c: t ? t.colors : null
                            property bool isActive: t ? t.active : false
                            property bool isHovered: cardMa.containsMouse

                            width: themeGrid.cellW
                            height: 120
                            radius: 10
                            color: c ? c.bg : "#1a1b26"
                            border.color: isActive ? (c ? c.accent : Theme.accent) : (isHovered ? Qt.rgba(1, 1, 1, 0.15) : "transparent")
                            border.width: isActive ? 2 : (isHovered ? 1 : 0)

                            Behavior on border.color { ColorAnimation { duration: 150 } }

                            // --- Accent bar at top ---
                            Rectangle {
                                anchors.top: parent.top; anchors.topMargin: 1
                                anchors.left: parent.left; anchors.leftMargin: 1
                                anchors.right: parent.right; anchors.rightMargin: 1
                                height: 4
                                radius: 10
                                color: c ? c.accent : "#7aa2f7"

                                // Square off bottom corners
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 3
                                    color: parent.color
                                }
                            }

                            Column {
                                anchors.fill: parent
                                anchors.topMargin: 14
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                anchors.bottomMargin: 12
                                spacing: 10

                                // --- Name + Active badge ---
                                Item {
                                    width: parent.width; height: 22

                                    Text {
                                        text: t ? t.name : ""
                                        color: c ? c.fg : "#a9b1d6"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    Rectangle {
                                        visible: card.isActive
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: activeLabel.implicitWidth + 12
                                        height: 18; radius: 9
                                        color: c ? c.accent : Theme.accent

                                        Text {
                                            id: activeLabel
                                            anchors.centerIn: parent
                                            text: "Active"
                                            color: c ? c.bg : "#1a1b26"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }
                                    }
                                }

                                // --- Color swatches ---
                                Row {
                                    spacing: 6

                                    Repeater {
                                        model: c ? [
                                            c.accent, c.accent_alt,
                                            c.red, c.green, c.yellow,
                                            c.blue, c.magenta, c.cyan, c.orange
                                        ] : []

                                        Rectangle {
                                            required property string modelData
                                            width: 18; height: 18; radius: 9
                                            color: modelData
                                            border.color: Qt.rgba(1, 1, 1, 0.1)
                                            border.width: 1
                                        }
                                    }
                                }

                                // --- Surface strip ---
                                Row {
                                    width: parent.width; height: 12; spacing: 0

                                    Rectangle {
                                        width: parent.width / 3; height: parent.height
                                        radius: 4
                                        color: c ? c.surface0 : "#16161e"
                                        // Square off right side
                                        Rectangle {
                                            anchors.right: parent.right
                                            width: 4; height: parent.height
                                            color: parent.color
                                        }
                                    }
                                    Rectangle {
                                        width: parent.width / 3; height: parent.height
                                        color: c ? c.surface1 : "#1e2030"
                                    }
                                    Rectangle {
                                        width: parent.width / 3; height: parent.height
                                        radius: 4
                                        color: c ? c.surface2 : "#24283b"
                                        // Square off left side
                                        Rectangle {
                                            anchors.left: parent.left
                                            width: 4; height: parent.height
                                            color: parent.color
                                        }
                                    }
                                }
                            }

                            // --- Click to apply ---
                            MouseArea {
                                id: cardMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.applyTheme(t.id)
                            }
                        }
                    }
                }

                // --- Footer ---
                Text {
                    text: "Click to apply  ·  Esc close  ·  Super+T cycle"
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 11
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }

        // Scroll fade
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

    Process { id: closeProcess; command: ["quickshell", "ipc", "call", "shell", "closeThemes"] }
}
