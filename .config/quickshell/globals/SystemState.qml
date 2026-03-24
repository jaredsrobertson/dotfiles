pragma Singleton
import QtQuick
import Quickshell.Services.UPower

// Centralized system state — written to by shell.qml monitors, read by bar + menu pages
// This eliminates duplicate monitoring processes across components
QtObject {
    id: root

    // --- Audio ---
    property int volume: 50
    property bool isMuted: false

    // --- Brightness ---
    property int brightness: 50

    // --- Network ---
    property string wifiDevice: "wlan0"
    property string wifiState: "disconnected"
    property string wifiSsid: ""
    property string wifiSignal: ""
    property string localIp: ""
    property bool isRadioEnabled: true

    // --- Battery (reactive via UPower) ---
    property var battDevice: UPower.displayDevice
    property int battPercent: battDevice ? (battState === UPowerDeviceState.FullyCharged ? 100 : Math.round(battDevice.percentage * 100)) : 0
    property int battState: battDevice ? battDevice.state : UPowerDeviceState.Unknown
    property bool isCharging: battState === UPowerDeviceState.Charging || battState === UPowerDeviceState.FullyCharged
    property bool isBattLow: battPercent <= 30

    // --- Power Profile ---
    property string powerProfile: "balanced"

    // --- Calendar (live date tracking) ---
    property int todayDate: new Date().getDate()
    property int todayMonth: new Date().getMonth() + 1
    property int todayYear: new Date().getFullYear()

    function refreshToday() {
        let now = new Date();
        todayDate = now.getDate();
        todayMonth = now.getMonth() + 1;
        todayYear = now.getFullYear();
    }

    // --- Notification History (populated by shell.qml from notification-logger.py output) ---
    property var notifications: []

    // --- System Tray (populated by shell.qml from systray-monitor.py output) ---
    property var trayItems: []
}
