import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Quickshell.Io
import "../../globals"

PanelWindow {
    id: root

    anchors {
        top: Config.barPosition === "top"
        bottom: Config.barPosition === "bottom"
        right: true
    }

    margins {
        top: Config.barPosition === "top" ? Config.barHeight + Config.barMargin + 4 : 0
        bottom: Config.barPosition === "bottom" ? Config.barHeight + Config.barMargin + 4 : 0
        right: 5
    }

    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    implicitWidth: menuW
    implicitHeight: menuH

    // --- Font: two sizes only ---
    readonly property int fh: 16       // headers
    readonly property int ft: 14       // text
    readonly property int fi: 16       // icons
    readonly property int menuPad: 14  // inner padding
    readonly property int menuW: 330   // menu width

    property string currentPage: "all"
    property string requestedPage: ""

    readonly property int menuH: content.height + 2 * menuPad

    // --- STATE ---
    property int volume: 50
    property bool isMuted: false
    property int brightness: 50
    property string wifiState: "disconnected"
    property string wifiSsid: ""
    property string powerProfile: "balanced"
    property string localIp: ""
    property string wifiSignal: ""

    property var battDevice: UPower.displayDevice
    property int battPercent: battDevice ? Math.round(battDevice.percentage * 100) : 0
    property int battState: battDevice ? battDevice.state : UPowerDeviceState.Unknown
    property bool isCharging: battState === UPowerDeviceState.Charging || battState === UPowerDeviceState.FullyCharged

    property bool isRadioEnabled: true
    property string currentActiveSsid: ""

    // Calendar
    property int viewMonth: new Date().getMonth() + 1
    property int viewYear: new Date().getFullYear()
    property var calendarDays: []
    property int todayDate: new Date().getDate()
    property int todayMonth: new Date().getMonth() + 1
    property int todayYear: new Date().getFullYear()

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
        let now = new Date(); return d[now.getDay()] + ", " + m[now.getMonth()] + " " + now.getDate();
    }

    function prevMonth() { viewMonth--; if (viewMonth < 1) { viewMonth = 12; viewYear--; } buildCalendar(); }
    function nextMonth() { viewMonth++; if (viewMonth > 12) { viewMonth = 1; viewYear++; } buildCalendar(); }
    function resetToToday() { let n = new Date(); viewMonth = n.getMonth() + 1; viewYear = n.getFullYear(); buildCalendar(); }

    // --- FETCH ---
    Process { id: fetchVolume; command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"]; stdout: SplitParser { onRead: message => { let p = message.trim().split(" "); if (p.length >= 2) root.volume = Math.round(parseFloat(p[1]) * 100); root.isMuted = message.includes("[MUTED]"); } } }
    Process { id: fetchBrightness; command: ["brightnessctl", "-m", "-d", "nvidia_0"]; stdout: SplitParser { onRead: message => { let p = message.trim().split(","); if (p.length >= 4) root.brightness = parseInt(p[3].replace("%", "")); } } }
    Process { id: fetchWifi; command: ["nmcli", "-t", "-f", "GENERAL.STATE,GENERAL.CONNECTION", "device", "show", "wlan0"]; stdout: StdioCollector { onStreamFinished: { let lines = text.trim().split('\n'); for (let i = 0; i < lines.length; i++) { let l = lines[i].trim(); if (l.startsWith("GENERAL.STATE:")) root.wifiState = l.includes("connected") ? "connected" : "disconnected"; if (l.startsWith("GENERAL.CONNECTION:")) { let s = l.split(":").slice(1).join(":").trim(); if (s && s !== "--") root.wifiSsid = s; } } } } }
    Process { id: fetchWifiDetails; command: ["bash", "-c", "nmcli -t -f SIGNAL device wifi list ifname wlan0 | head -1 && ip -4 -o addr show wlan0 | awk '{print $4}' | cut -d/ -f1"]; stdout: StdioCollector { onStreamFinished: { let lines = text.trim().split('\n'); if (lines.length >= 1) root.wifiSignal = lines[0].trim(); if (lines.length >= 2) root.localIp = lines[1].trim(); } } }
    Process { id: fetchProfile; command: ["powerprofilesctl", "get"]; stdout: SplitParser { onRead: message => { root.powerProfile = message.trim(); } } }
    Process { id: radioStatusProcess; command: ["nmcli", "-t", "radio", "wifi"]; stdout: SplitParser { onRead: message => { let s = message.trim(); if (s !== "") root.isRadioEnabled = (s === "enabled"); } } }
    Process {
        id: scanProcess; command: ["nmcli", "-t", "-f", "ACTIVE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                networkModel.clear();
                let lines = text.split('\n'); let seen = {};
                for (let i = 0; i < lines.length; i++) {
                    let line = lines[i].trim(); if (line === "") continue;
                    let parts = line.split(':'); if (parts.length >= 4) {
                        let security = parts.pop(); let signal = parts.pop();
                        let ssid = parts.slice(1).join(':').replace(/\\:/g, ':'); let active = parts[0];
                        if (ssid !== "" && ssid !== "--" && !seen[ssid]) {
                            seen[ssid] = true;
                            if (active === "yes") { root.currentActiveSsid = ssid; continue; }
                            if (ssid === root.wifiSsid) continue;
                            networkModel.append({ "ssid": ssid, "signal": parseInt(signal), "security": security,
                                "isSecured": security !== "" && security !== "--" && security !== "open",
                                "showInput": false });
                        }
                    }
                }
            }
        }
    }
    ListModel { id: networkModel }

    // --- ACTIONS ---
    Process { id: setVolProcess; property int targetVol: 50; command: ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (targetVol / 100).toFixed(2)]; onExited: fetchVolume.running = true }
    Process { id: setBrightProcess; property int targetBright: 50; command: ["brightnessctl", "-d", "nvidia_0", "set", targetBright + "%"]; onExited: fetchBrightness.running = true }
    Process { id: toggleMuteProcess; command: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]; onExited: fetchVolume.running = true }
    Process { id: setProfileProcess; property string targetProfile: "balanced"; command: ["powerprofilesctl", "set", targetProfile]; onExited: fetchProfile.running = true }
    Process { id: toggleRadioProcess; command: ["nmcli", "radio", "wifi", root.isRadioEnabled ? "off" : "on"]; onExited: { radioStatusProcess.running = true; scanProcess.running = true; } }
    Process { id: connectProcess; property string targetSsid: ""; property string targetPass: ""; command: targetPass === "" ? ["nmcli", "dev", "wifi", "connect", targetSsid] : ["nmcli", "dev", "wifi", "connect", targetSsid, "password", targetPass]; stdout: StdioCollector { onStreamFinished: { scanProcess.running = true; fetchWifiDetails.running = true; fetchWifi.running = true; } } }

    // --- LIFECYCLE ---
    Component.onCompleted: { radioStatusProcess.running = true; scanProcess.running = true; }
    onVisibleChanged: {
        if (visible) {
            fetchVolume.running = true; fetchBrightness.running = true;
            fetchWifi.running = true; fetchProfile.running = true;
            radioStatusProcess.running = true; scanProcess.running = true;
            fetchWifiDetails.running = true;
            if (currentPage === "calendar") buildCalendar();
        }
    }

    // Live volume updates while menu is open
    Process {
        id: volMonitor
        command: ["bash", "-c", "pactl subscribe | grep --line-buffered 'sink'"]
        running: root.visible
        stdout: SplitParser { onRead: message => { fetchVolume.running = true; } }
    }

    // Brightness poll (no event stream available for backlight)
    Timer {
        interval: 500
        running: root.visible
        repeat: true
        onTriggered: fetchBrightness.running = true
    }

    function setPage(page) {
        if (root.currentPage === page) return;
        root.requestedPage = page; fadeAnim.start();
    }

    // --- MENU CONTAINER ---
    Rectangle {
        anchors.fill: parent
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(0.15)
        border.width: 1
        radius: 8

        Flickable {
            id: flick
            anchors.fill: parent; anchors.margins: root.menuPad
            contentHeight: content.height; clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: content
                width: parent.width
                opacity: 1.0
                spacing: 0

                // =====================
                // THEME NAME (header — all page)
                // =====================
                Text {
                    text: Theme.themeName; color: Theme.accent
                    font.family: Theme.fontFamily; font.pixelSize: root.fh; font.weight: Font.DemiBold
                    visible: root.currentPage === "all"
                }
                Item { width: 1; height: 8; visible: root.currentPage === "all" }
                Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(0.08); visible: root.currentPage === "all" }
                Item { width: 1; height: 8; visible: root.currentPage === "all" }

                // =====================
                // NETWORK (connected info only — all page)
                // =====================
                Column {
                    width: parent.width; spacing: 4
                    visible: root.currentPage === "all"

                    Row {
                        width: parent.width; spacing: 8
                        Text { text: root.wifiState === "connected" ? "󰤨" : "󰤭"; color: root.wifiState === "connected" ? Theme.fg : Theme.red; font.family: Theme.fontFamily; font.pixelSize: root.fi; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: root.wifiState === "connected" ? root.wifiSsid : "Disconnected"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.ft; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Text {
                        visible: root.wifiState === "connected"
                        text: root.wifiSignal + "%  ·  " + root.localIp
                        color: Theme.fgAlpha(0.6); font.family: Theme.fontFamily; font.pixelSize: root.ft
                    }
                }

                Item { width: 1; height: 8; visible: root.currentPage === "all" }
                Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(0.08); visible: root.currentPage === "all" }
                Item { width: 1; height: 8; visible: root.currentPage === "all" }

                // =====================
                // VOLUME + BRIGHTNESS
                // =====================
                Column {
                    width: parent.width; spacing: 10
                    visible: root.currentPage === "volume" || root.currentPage === "all"

                    Column {
                        width: parent.width; spacing: 6
                        Row {
                            width: parent.width
                            Text { text: root.isMuted ? "󰝟" : "󰓃"; color: root.isMuted ? Theme.red : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.fi
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleMuteProcess.running = true } }
                            Item { width: 8; height: 1 }
                            Text { text: "Volume"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.ft; anchors.verticalCenter: parent.verticalCenter }
                            Item { width: parent.width - 130; height: 1 }
                            Text { text: root.volume + "%"; color: Theme.fgAlpha(0.4); font.family: Theme.fontFamily; font.pixelSize: root.ft; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Item { width: parent.width; height: 18
                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3; color: Theme.fgAlpha(0.12)
                                Rectangle { width: parent.width * (Math.min(root.volume, 100) / 100); height: parent.height; radius: 3; color: root.isMuted ? Theme.red : Theme.accent; Behavior on width { NumberAnimation { duration: 100 } } } }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: function(mouse) { setVolProcess.targetVol = Math.max(0, Math.min(100, Math.round(mouse.x / width * 100))); setVolProcess.running = true; } }
                        }
                    }
                    Column {
                        width: parent.width; spacing: 6
                        Row {
                            width: parent.width
                            Text { text: "󰃠"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.fi }
                            Item { width: 8; height: 1 }
                            Text { text: "Brightness"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.ft; anchors.verticalCenter: parent.verticalCenter }
                            Item { width: parent.width - 140; height: 1 }
                            Text { text: root.brightness + "%"; color: Theme.fgAlpha(0.4); font.family: Theme.fontFamily; font.pixelSize: root.ft; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Item { width: parent.width; height: 18
                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3; color: Theme.fgAlpha(0.12)
                                Rectangle { width: parent.width * (root.brightness / 100); height: parent.height; radius: 3; color: Theme.yellow; Behavior on width { NumberAnimation { duration: 100 } } } }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: function(mouse) { setBrightProcess.targetBright = Math.max(5, Math.min(100, Math.round(mouse.x / width * 100))); setBrightProcess.running = true; } }
                        }
                    }
                }

                Item { width: 1; height: 8; visible: root.currentPage === "all" }
                Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(0.08); visible: root.currentPage === "all" }
                Item { width: 1; height: 8; visible: root.currentPage === "all" }

                // =====================
                // BATTERY + POWER (all + battery page)
                // =====================
                Column {
                    width: parent.width; spacing: 10
                    visible: root.currentPage === "battery" || root.currentPage === "all"

                    Row {
                        width: parent.width; spacing: 8
                        Text { text: root.isCharging ? "󰂄" : (root.battPercent <= 20 ? "󰁻" : "󰁹"); color: root.isCharging ? Theme.green : (root.battPercent <= 20 ? Theme.red : Theme.fg); font.family: Theme.fontFamily; font.pixelSize: 18; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: root.battPercent + "%"; color: root.isCharging ? Theme.green : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.ft; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "·"; color: Theme.fgAlpha(0.25); font.family: Theme.fontFamily; font.pixelSize: root.ft; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: root.isCharging ? "Charging" : "On battery"; color: Theme.fgAlpha(0.4); font.family: Theme.fontFamily; font.pixelSize: root.ft; anchors.verticalCenter: parent.verticalCenter }
                    }

                    Row {
                        width: parent.width; spacing: 4
                        Repeater {
                            model: [ { label: "Quiet", value: "power-saver" }, { label: "Balanced", value: "balanced" }, { label: "Performance", value: "performance" } ]
                            Rectangle {
                                required property var modelData; required property int index
                                width: Math.floor((parent.width - 8) / 3) + (index === 2 ? (parent.width - 8) % 3 : 0); height: 30; radius: 6
                                color: root.powerProfile === modelData.value ? Theme.accentAlpha(0.2) : Theme.fgAlpha(0.06)
                                border.color: root.powerProfile === modelData.value ? Theme.accent : "transparent"; border.width: 1
                                Text { anchors.centerIn: parent; text: modelData.label; color: root.powerProfile === modelData.value ? Theme.accent : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.ft; font.weight: root.powerProfile === modelData.value ? Font.DemiBold : Font.Normal }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { setProfileProcess.targetProfile = modelData.value; setProfileProcess.running = true; } }
                                Behavior on color { ColorAnimation { duration: Config.animFast } }
                            }
                        }
                    }
                }

                // =====================
                // WIFI PAGE (dedicated — with scan list)
                // =====================
                Column {
                    width: parent.width; spacing: 6
                    visible: root.currentPage === "wifi"

                    Row {
                        width: parent.width; spacing: 8
                        Text { text: root.wifiState === "connected" ? "󰤨" : "󰤭"; color: root.wifiState === "connected" ? Theme.fg : Theme.red; font.family: Theme.fontFamily; font.pixelSize: root.fi; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: root.wifiState === "connected" ? root.wifiSsid : "Disconnected"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.fh; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; width: parent.width - 80 }
                        Rectangle {
                            id: toggleTrack; width: 38; height: 18; radius: 9; anchors.verticalCenter: parent.verticalCenter
                            color: root.isRadioEnabled ? Theme.green : Theme.fgAlpha(0.3); Behavior on color { ColorAnimation { duration: 250 } }
                            Rectangle { width: 14; height: 14; radius: 7; color: Theme.bg; anchors.verticalCenter: parent.verticalCenter; x: root.isRadioEnabled ? toggleTrack.width - width - 2 : 2; Behavior on x { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutBack } } }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleRadioProcess.running = true }
                        }
                    }
                    Text { visible: root.wifiState === "connected"; text: root.wifiSignal + "%  ·  " + root.localIp; color: Theme.fgAlpha(0.6); font.family: Theme.fontFamily; font.pixelSize: root.ft }
                    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(0.08) }

                    Item {
                        width: parent.width; height: 210; clip: true
                        ListView {
                            id: netList; anchors.fill: parent; spacing: 1; model: networkModel
                            delegate: Item {
                                width: ListView.view.width; height: model.showInput ? 60 : 32
                                Rectangle {
                                    anchors.fill: parent; radius: 4; color: ma.containsMouse ? Theme.fgAlpha(0.06) : "transparent"
                                    Row {
                                        anchors.verticalCenter: model.showInput ? undefined : parent.verticalCenter; anchors.top: model.showInput ? parent.top : undefined; anchors.topMargin: model.showInput ? 6 : 0
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                                        Text { text: model.isSecured ? "󰌾" : " "; color: Theme.fgAlpha(0.35); font.family: Theme.fontFamily; font.pixelSize: 12; width: 14; anchors.verticalCenter: parent.verticalCenter }
                                        Text { text: model.ssid; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.ft; width: parent.width - 56; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                                        Text { text: model.signal + "%"; color: Theme.fgAlpha(0.4); font.family: Theme.fontFamily; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                                    }
                                    Row {
                                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; anchors.margins: 6; visible: model.showInput; spacing: 6
                                        Rectangle { width: parent.width - 46; height: 24; radius: 4; color: Theme.bgAlpha(0.5); border.color: Theme.fgAlpha(0.15)
                                            TextInput { id: passInput; anchors.fill: parent; anchors.leftMargin: 8; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.ft; verticalAlignment: TextInput.AlignVCenter; echoMode: TextInput.Password; clip: true } }
                                        Rectangle { width: 40; height: 24; radius: 4; color: Theme.accent
                                            Text { anchors.centerIn: parent; text: "GO"; color: Theme.bg; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { connectProcess.targetSsid = model.ssid; connectProcess.targetPass = passInput.text; connectProcess.running = true; } } }
                                    }
                                    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; z: -1; cursorShape: Qt.PointingHandCursor; onClicked: { if (model.isSecured) networkModel.setProperty(index, "showInput", !model.showInput); else { connectProcess.targetSsid = model.ssid; connectProcess.targetPass = ""; connectProcess.running = true; } } }
                                }
                                Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutExpo } }
                            }
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom; width: parent.width; height: 48
                            visible: netList.contentHeight > netList.height
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "transparent" }
                                GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
                            }
                        }
                    }
                }

                // =====================
                // CALENDAR (dedicated page only)
                // =====================
                Column {
                    width: parent.width; spacing: 8
                    visible: root.currentPage === "calendar"

                    Text { text: root.todayLabel; color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: root.fh; font.weight: Font.DemiBold }
                    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(0.08) }
                    Row {
                        width: parent.width
                        Text { text: "󰅁"; color: Theme.fgAlpha(0.5); font.family: Theme.fontFamily; font.pixelSize: root.fi; width: 24; MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.prevMonth() } }
                        Text { text: root.monthYearLabel; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.fh; font.weight: Font.DemiBold; width: parent.width - 48; horizontalAlignment: Text.AlignHCenter; MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.resetToToday() } }
                        Text { text: "󰅂"; color: Theme.fgAlpha(0.5); font.family: Theme.fontFamily; font.pixelSize: root.fi; width: 24; horizontalAlignment: Text.AlignRight; MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.nextMonth() } }
                    }
                    Item { width: 1; height: 2 }
                    Grid {
                        id: calGrid; width: parent.width; columns: 7; rowSpacing: 2; columnSpacing: 0; property real cellW: width / 7
                        Repeater { model: ["Mo","Tu","We","Th","Fr","Sa","Su"]; Text { width: calGrid.cellW; height: 24; text: modelData; color: Theme.fgAlpha(0.4); font.family: Theme.fontFamily; font.pixelSize: root.ft; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter } }
                        Repeater {
                            model: root.calendarDays.length
                            Rectangle { property int dayNum: root.calendarDays[index] || 0; property bool isToday: dayNum === root.todayDate && root.viewMonth === root.todayMonth && root.viewYear === root.todayYear; width: calGrid.cellW; height: 34; radius: 6; color: isToday ? Theme.accentAlpha(0.2) : "transparent"
                                Text { anchors.centerIn: parent; text: dayNum > 0 ? dayNum.toString() : ""; color: isToday ? Theme.accent : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: root.ft; font.weight: isToday ? Font.Bold : Font.Normal } }
                        }
                    }
                }
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
            anchors.bottomMargin: 1; anchors.leftMargin: 1; anchors.rightMargin: 1
            height: 20; radius: 8
            visible: flick.contentHeight > flick.height
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
            }
        }
    }

    // --- FADE ---
    SequentialAnimation {
        id: fadeAnim
        NumberAnimation { target: content; property: "opacity"; to: 0; duration: 80 }
        ScriptAction { script: { root.currentPage = root.requestedPage; if (root.requestedPage === "calendar") root.buildCalendar(); if (root.requestedPage === "wifi") { scanProcess.running = true; fetchWifiDetails.running = true; } } }
        NumberAnimation { target: content; property: "opacity"; to: 1; duration: 80 }
    }

    // WiFi auto-refresh
    Process { id: menuMonitor; command: ["nmcli", "monitor"]; running: root.visible && (root.currentPage === "wifi" || root.currentPage === "all"); stdout: SplitParser { onRead: message => { scanProcess.running = true; radioStatusProcess.running = true; fetchWifiDetails.running = true; } } }
    Timer { interval: 10000; running: root.visible && (root.currentPage === "wifi" || root.currentPage === "all"); repeat: true; onTriggered: { scanProcess.running = true; fetchWifiDetails.running = true; } }

    // Close via IPC
    Process { id: closeProcess; command: ["quickshell", "ipc", "call", "shell", "closeMenu"] }
}
