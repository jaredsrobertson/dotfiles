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
    property var _themes: []

    // Active marker is local state, not re-read from disk: set on click for
    // instant feedback, and followed from Theme.themeId (updated by the live
    // reloadTheme IPC) so Super+T cycling while open also moves it.
    property string _activeId: Theme.themeId
    Connections {
        target: Theme
        function onThemeIdChanged() { root._activeId = Theme.themeId }
    }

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
        command: ["python3", "-c", "\nimport json, glob, os\nresult = []\nfor f in sorted(glob.glob(os.path.expanduser('~/.config/themes/*.json'))):\n    try:\n        d = json.load(open(f))\n        result.append({'name': d['name'], 'id': d['id'], 'colors': d['colors']})\n    except: pass\nprint(json.dumps(result))\n"]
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
        root._activeId = themeId;
        ShellBus.call("switchTheme", themeId);
    }

    // =========================================================================
    // Backdrop
    // =========================================================================

    MouseArea {
        id: backdrop
        anchors.fill: parent
        focus: true
        onClicked: ShellBus.call("closeThemes", "")

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                ShellBus.call("closeThemes", "");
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
        // content + top padding + gap + footer + bottom
        height: Math.min(contentCol.implicitHeight + Config.overlayPadding + Config.gapBlock
                         + footer.implicitHeight + Config.panelBottom,
                         parent.height * 0.80)
        anchors.centerIn: parent
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1
        radius: Config.radiusPanel
        clip: true

        MouseArea { anchors.fill: parent; onClicked: function(mouse) {} }

        Flickable {
            id: flick
            SmoothScroll { flickable: flick }
            anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
            anchors.left: parent.left; anchors.right: parent.right
            anchors.leftMargin: Config.overlayPadding; anchors.rightMargin: Config.overlayPadding
            anchors.bottom: footer.top; anchors.bottomMargin: Config.gapBlock
            contentHeight: contentCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: contentCol
                width: parent.width
                spacing: Config.gapBlock

                // =============================================================
                // Theme Grid — 2 columns, each card in its own theme colors
                // =============================================================

                Grid {
                    id: themeGrid
                    width: parent.width
                    columns: 2
                    spacing: Config.gapBlock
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
                            property bool isActive: t ? t.id === root._activeId : false
                            property bool isHovered: cardMa.containsMouse

                            width: themeGrid.cellW
                            height: 120
                            radius: Config.radiusCard
                            color: c ? c.bg : "#1a1b26"
                            border.color: isActive ? (c ? c.accent : Theme.accent) : (isHovered ? Qt.rgba(1, 1, 1, 0.15) : "transparent")
                            border.width: isActive ? 2 : (isHovered ? 1 : 0)

                            Behavior on border.color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

                            // --- Accent bar at top ---
                            Rectangle {
                                anchors.top: parent.top; anchors.topMargin: 1
                                anchors.left: parent.left; anchors.leftMargin: 1
                                anchors.right: parent.right; anchors.rightMargin: 1
                                height: 4
                                radius: Config.radiusCard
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
                                        font.pixelSize: Config.menuHeaderSize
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
                                            font.pixelSize: Config.textBadge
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
                                        radius: Config.radiusSmall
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
                                        radius: Config.radiusSmall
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
            }
        }

        PanelFooter { id: footer; text: "click apply  ·  Super+T cycle  ·  Esc close" }

        // Scroll fade at the bottom of the grid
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
}
