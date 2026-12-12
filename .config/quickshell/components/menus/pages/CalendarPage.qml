import QtQuick
import Quickshell
import "../../../globals"

Column {
    id: calRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 8

    property int viewMonth: SystemState.todayMonth
    property int viewYear: SystemState.todayYear
    property var calendarDays: []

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

    readonly property string monthYearLabel: {
        let n = ["January","February","March","April","May","June","July","August","September","October","November","December"];
        return n[viewMonth - 1] + " " + viewYear;
    }
    readonly property string todayLabel: {
        let d = ["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"];
        let m = ["January","February","March","April","May","June","July","August","September","October","November","December"];
        let now = new Date();
        return d[now.getDay()] + ", " + m[now.getMonth()] + " " + now.getDate();
    }

    function prevMonth() { viewMonth--; if (viewMonth < 1) { viewMonth = 12; viewYear--; } buildCalendar(); }
    function nextMonth() { viewMonth++; if (viewMonth > 12) { viewMonth = 1; viewYear++; } buildCalendar(); }
    function resetToToday() { viewMonth = SystemState.todayMonth; viewYear = SystemState.todayYear; buildCalendar(); }

    Component.onCompleted: buildCalendar()

    // --- Today Label ---
    Text {
        text: calRoot.todayLabel; color: Theme.accent
        font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
    }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    // --- Month Navigation ---
    Row {
        width: parent.width
        Text {
            text: "󰅁"; color: Theme.fgAlpha(Config.alphaSecondary); font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize; width: 24
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: calRoot.prevMonth() }
        }
        Text {
            text: calRoot.monthYearLabel; color: Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
            width: parent.width - 48; horizontalAlignment: Text.AlignHCenter
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: calRoot.resetToToday() }
        }
        Text {
            text: "󰅂"; color: Theme.fgAlpha(Config.alphaSecondary); font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize; width: 24; horizontalAlignment: Text.AlignRight
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: calRoot.nextMonth() }
        }
    }
    Item { width: 1; height: 2 }

    // --- Calendar Grid ---
    Grid {
        id: calGrid; width: parent.width; columns: 7; rowSpacing: 2; columnSpacing: 0
        property real cellW: width / 7

        // Day headers
        Repeater {
            model: ["Mo","Tu","We","Th","Fr","Sa","Su"]
            Text {
                width: calGrid.cellW; height: 24; text: modelData
                color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            }
        }

        // Day cells
        Repeater {
            model: calRoot.calendarDays.length
            Rectangle {
                property int dayNum: calRoot.calendarDays[index] || 0
                property bool isToday: dayNum === SystemState.todayDate && calRoot.viewMonth === SystemState.todayMonth && calRoot.viewYear === SystemState.todayYear
                width: calGrid.cellW; height: 34; radius: Config.radiusControl
                color: isToday ? Theme.accentAlpha(Config.alphaActiveButton) : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: dayNum > 0 ? dayNum.toString() : ""
                    color: isToday ? Theme.accent : Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    font.weight: isToday ? Font.Bold : Font.Normal
                }
            }
        }
    }
}
