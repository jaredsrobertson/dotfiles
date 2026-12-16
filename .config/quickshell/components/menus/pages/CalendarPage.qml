import QtQuick
import Quickshell
import "../../../globals"
import "../../controls"

// Today + month grid (Monday first). Click the month to jump back to today.
Column {
    id: calRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: Config.gapItem

    property int viewMonth: SystemState.todayMonth
    property int viewYear: SystemState.todayYear
    property var calendarDays: []

    readonly property var monthNames: ["January","February","March","April","May","June","July","August","September","October","November","December"]
    readonly property var dayNames: ["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"]

    function buildCalendar() {
        let firstDay = new Date(viewYear, viewMonth - 1, 1);
        let dow = firstDay.getDay();
        let startOffset = (dow === 0) ? 6 : dow - 1;
        let daysInMonth = new Date(viewYear, viewMonth, 0).getDate();
        let cells = [];
        for (let i = 0; i < 42; i++) {
            let d = i - startOffset + 1;
            cells.push((d >= 1 && d <= daysInMonth) ? d : 0);
        }
        calendarDays = cells;
    }

    readonly property string monthYearLabel: monthNames[viewMonth - 1] + " " + viewYear
    readonly property string todayLabel: {
        let now = new Date(SystemState.todayYear, SystemState.todayMonth - 1, SystemState.todayDate);
        return dayNames[now.getDay()] + ", " + monthNames[now.getMonth()] + " " + now.getDate();
    }

    function prevMonth() { viewMonth--; if (viewMonth < 1) { viewMonth = 12; viewYear--; } buildCalendar(); }
    function nextMonth() { viewMonth++; if (viewMonth > 12) { viewMonth = 1; viewYear++; } buildCalendar(); }
    function resetToToday() { viewMonth = SystemState.todayMonth; viewYear = SystemState.todayYear; buildCalendar(); }

    Component.onCompleted: buildCalendar()

    component NavButton: Rectangle {
        id: nb
        property string glyph: ""
        signal clicked()
        width: Config.rowHeight; height: Config.rowHeight; radius: Config.radiusControl
        color: nbMa.containsMouse ? Theme.hoverBg : "transparent"
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }
        Glyph { anchors.centerIn: parent; text: nb.glyph; color: Theme.fgAlpha(Config.alphaSecondary) }
        MouseArea { id: nbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: nb.clicked() }
    }

    Label { text: calRoot.todayLabel; color: Theme.accent; size: Config.textHeader; bold: true }

    Separator { gap: Config.gapTight }

    // Month navigation
    Item {
        width: parent.width; height: Config.rowHeight

        NavButton { anchors.left: parent.left; glyph: "󰅁"; onClicked: calRoot.prevMonth() }
        Label {
            anchors.centerIn: parent
            text: calRoot.monthYearLabel
            size: Config.textHeader
            bold: true
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: calRoot.resetToToday() }
        }
        NavButton { anchors.right: parent.right; glyph: "󰅂"; onClicked: calRoot.nextMonth() }
    }

    Grid {
        id: calGrid
        width: parent.width
        columns: 7
        rowSpacing: 2
        readonly property real cellW: width / 7

        // Day headers
        Repeater {
            model: ["Mo","Tu","We","Th","Fr","Sa","Su"]
            Label {
                required property string modelData
                width: calGrid.cellW; height: Config.controlSm
                text: modelData
                bold: true
                color: Theme.fgAlpha(Config.alphaMeta)
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            }
        }

        // Day cells
        Repeater {
            model: calRoot.calendarDays.length
            Rectangle {
                required property int index
                readonly property int dayNum: calRoot.calendarDays[index] || 0
                readonly property bool isToday: dayNum === SystemState.todayDate && calRoot.viewMonth === SystemState.todayMonth && calRoot.viewYear === SystemState.todayYear
                width: calGrid.cellW; height: Config.rowHeight
                radius: Config.radiusControl
                color: isToday ? Theme.activeBg : "transparent"
                Label {
                    anchors.centerIn: parent
                    text: parent.dayNum > 0 ? parent.dayNum.toString() : ""
                    color: parent.isToday ? Theme.accent : Theme.fg
                    bold: parent.isToday
                }
            }
        }
    }
}
