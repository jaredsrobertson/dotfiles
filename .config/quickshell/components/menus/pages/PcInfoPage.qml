import QtQuick
import Quickshell
import "../../../globals"

Column {
    id: pcRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 0

    // --- Header ---
    Text {
        text: "System"; color: Theme.accent
        font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
    }
    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 8 }

    // =========================================================================
    // CPU
    // =========================================================================

    Column {
        width: parent.width; spacing: 4

        Item {
            width: parent.width; height: cpuIcon.implicitHeight
            Text {
                id: cpuIcon; text: "󰻠"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: "CPU"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.left: cpuIcon.right; anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.cpuTemp + "°C"
                color: {
                    if (SystemState.cpuTemp >= 90) return Theme.red;
                    if (SystemState.cpuTemp >= 75) return Theme.yellow;
                    return Theme.fgAlpha(Config.alphaMeta);
                }
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: cpuPct.left; anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animNormal } }
            }
            Text {
                id: cpuPct
                text: SystemState.cpuUsage + "%"
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Item {
            width: parent.width; height: 14
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 5; radius: 3
                color: Theme.fgAlpha(Config.alphaTrack)
                Rectangle {
                    width: parent.width * (SystemState.cpuUsage / 100); height: parent.height; radius: 3
                    color: Theme.accent
                    Behavior on width { NumberAnimation { duration: Config.animNormal } }
                }
            }
        }

        Text {
            visible: SystemState.cpuModel !== ""
            text: SystemState.cpuModel
            color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
            width: parent.width; elide: Text.ElideRight
        }
    }

    Item { width: 1; height: 6 }

    // =========================================================================
    // GPU
    // =========================================================================

    Column {
        width: parent.width; spacing: 4

        Item {
            width: parent.width; height: gpuIcon.implicitHeight
            Text {
                id: gpuIcon; text: "󰢮"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: "GPU"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.left: gpuIcon.right; anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.gpuAsleep ? "asleep" : SystemState.gpuTemp + "°C"
                color: {
                    if (SystemState.gpuAsleep) return Theme.fgAlpha(Config.alphaMeta);
                    if (SystemState.gpuTemp >= 85) return Theme.red;
                    if (SystemState.gpuTemp >= 70) return Theme.yellow;
                    return Theme.fgAlpha(Config.alphaMeta);
                }
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: gpuPct.left; anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animNormal } }
            }
            Text {
                id: gpuPct
                text: SystemState.gpuAsleep ? "" : SystemState.gpuUsage + "%"
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Item {
            width: parent.width; height: 14
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 5; radius: 3
                color: Theme.fgAlpha(Config.alphaTrack)
                Rectangle {
                    width: SystemState.gpuAsleep ? 0 : parent.width * (SystemState.gpuUsage / 100); height: parent.height; radius: 3
                    color: Theme.accentAlt
                    Behavior on width { NumberAnimation { duration: Config.animNormal } }
                }
            }
        }

        Text {
            text: {
                let parts = [];
                if (SystemState.gpuModel) parts.push(SystemState.gpuModel);
                if (!SystemState.gpuAsleep) parts.push("VRAM  " + (SystemState.gpuMemUsed / 1024).toFixed(1) + " / " + (SystemState.gpuMemTotal / 1024).toFixed(1) + " GB");
                return parts.join("  ·  ");
            }
            color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
            width: parent.width; elide: Text.ElideRight
        }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 8 }

    // =========================================================================
    // Memory
    // =========================================================================

    Column {
        width: parent.width; spacing: 4

        Item {
            width: parent.width; height: ramIcon.implicitHeight
            Text {
                id: ramIcon; text: "󰍛"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: "Memory"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.left: ramIcon.right; anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: (SystemState.ramUsed / 1024).toFixed(1) + " / " + (SystemState.ramTotal / 1024).toFixed(1) + " GB"
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Item {
            width: parent.width; height: 14
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 5; radius: 3
                color: Theme.fgAlpha(Config.alphaTrack)
                Rectangle {
                    width: parent.width * (SystemState.ramTotal > 0 ? SystemState.ramUsed / SystemState.ramTotal : 0)
                    height: parent.height; radius: 3; color: Theme.blue
                    Behavior on width { NumberAnimation { duration: Config.animNormal } }
                }
            }
        }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 8 }

    // =========================================================================
    // Storage (root partition)
    // =========================================================================

    Column {
        width: parent.width; spacing: 4

        Item {
            width: parent.width; height: diskIcon.implicitHeight
            Text {
                id: diskIcon; text: "󰋊"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: "/"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                anchors.left: diskIcon.right; anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.diskUsed + " / " + SystemState.diskTotal + " GB"
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Item {
            width: parent.width; height: 14
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 5; radius: 3
                color: Theme.fgAlpha(Config.alphaTrack)
                Rectangle {
                    width: parent.width * (SystemState.diskTotal > 0 ? SystemState.diskUsed / SystemState.diskTotal : 0)
                    height: parent.height; radius: 3
                    color: {
                        let pct = SystemState.diskTotal > 0 ? SystemState.diskUsed / SystemState.diskTotal : 0;
                        if (pct >= 0.9) return Theme.red;
                        if (pct >= 0.75) return Theme.yellow;
                        return Theme.cyan;
                    }
                    Behavior on width { NumberAnimation { duration: Config.animNormal } }
                }
            }
        }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 6 }

    // =========================================================================
    // System details
    // =========================================================================

    Column {
        width: parent.width; spacing: 4

        Item {
            width: parent.width; height: 22
            Text {
                text: "Uptime"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.uptime
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: parent.width * 0.6; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
            }
        }

        Item {
            width: parent.width; height: 22
            visible: SystemState.bootSpeed !== ""
            Text {
                text: "Boot"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.bootSpeed
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: parent.width * 0.6; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
            }
        }

        Item {
            width: parent.width; height: 22
            Text {
                text: "Kernel"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.kernel
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: parent.width * 0.6; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
            }
        }

        Item {
            width: parent.width; height: 22
            Text {
                text: "Host"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.hostname
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
