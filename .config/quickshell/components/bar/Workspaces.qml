import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../../globals"

Item {
    id: root

    width: layout.implicitWidth
    height: parent.height

    Row {
        id: layout
        anchors.centerIn: parent
        spacing: 8

        Repeater {
            model: 10

            Rectangle {
                id: dot
                property int wsId: index + 1

                property var activeWs: Hyprland.focusedWorkspace
                property bool isActive: activeWs ? (activeWs.id == wsId) : false

                property bool isOccupied: {
                    let list = Hyprland.workspaces;
                    if (!list) return false;

                    let len = list.count !== undefined ? list.count : (list.length || 0);

                    for (let i = 0; i < len; i++) {
                        let item = typeof list.get === 'function' ? list.get(i) : list[i];
                        if (item && item.id == wsId) return true;
                    }
                    return false;
                }

                visible: wsId <= 5 || isOccupied || isActive
                anchors.verticalCenter: parent.verticalCenter

                width: isActive ? 12 : 8
                height: isActive ? 12 : 8
                radius: width / 2

                color: {
                    if (isActive) return Theme.fg;
                    if (isOccupied) return Theme.fgAlpha(0.6);
                    return Theme.fgAlpha(0.3);
                }

                Behavior on width  { NumberAnimation { duration: Config.animFast; easing.type: Easing.OutQuint } }
                Behavior on height { NumberAnimation { duration: Config.animFast; easing.type: Easing.OutQuint } }
                Behavior on color  { enabled: !SystemState.themeSwitching; ColorAnimation  { duration: Config.animFast; easing.type: Easing.OutQuint } }
            }
        }
    }
}
