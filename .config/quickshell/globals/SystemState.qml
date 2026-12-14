pragma Singleton
import QtQuick
import Quickshell.Services.UPower

// Centralized system state — written to by SystemMonitors.qml, read by bar + menu pages
// This eliminates duplicate monitoring processes across components
QtObject {
    id: root

    // --- Hardware capabilities (detected once at startup by SystemMonitors) ---
    // Drive `visible:` gating across the UI so the same config adapts per machine.
    property bool hasBattery: false
    property bool hasBacklight: false

    // --- Theme switch in progress (~300 ms) ---
    // Set by SystemMonitors when resolved-colors.json changes. Every color
    // Behavior is gated on it, so a theme switch snaps instead of easing.
    property bool themeSwitching: false

    // --- Audio ---
    property int volume: 50
    property bool isMuted: false
    property int micVolume: 50
    property bool isMicMuted: false

    // --- Brightness ---
    property int brightness: 50

    // --- Network ---
    property string wifiDevice: "wlan0"
    property string wifiState: "disconnected"
    property string wifiSsid: ""
    property string wifiSignal: ""
    property string localIp: ""
    property bool isRadioEnabled: true

    // --- Ethernet (detected by SystemMonitors) ---
    property string ethDevice: ""
    property string ethState: "disconnected"   // "connected" / "disconnected" / ""

    // --- Primary interface routing ---
    // netDevice = the interface used for live net-speed stats + sysinfo.sh.
    // primaryNet = "eth" | "wifi" | "none" — drives the bar glyph.
    property string netDevice: ""
    property string primaryNet: "none"

    // --- Network details (polled via sysinfo.sh) ---
    property real netDownSpeed: 0     // bytes/sec (calculated from delta)
    property real netUpSpeed: 0       // bytes/sec (calculated from delta)

    // --- Bluetooth ---
    property bool btPowered: false
    property var btConnected: []      // [{mac, name, battery, icon}]

    // --- Battery (reactive via UPower) ---
    property var battDevice: UPower.displayDevice
    property int battPercent: battDevice ? (battState === UPowerDeviceState.FullyCharged ? 100 : Math.round(battDevice.percentage * 100)) : 0
    property int battState: battDevice ? battDevice.state : UPowerDeviceState.Unknown
    property bool isCharging: battState === UPowerDeviceState.Charging || battState === UPowerDeviceState.FullyCharged
    property bool isBattLow: battPercent <= 30

    // --- Battery Detail (polled by SystemMonitors via battery-detail.sh) ---
    property string battTimeRemaining: ""
    property string battPowerDraw: ""
    property int battHealthPercent: -1
    property string battEnergyFull: ""
    property string battEnergyDesign: ""

    // --- Power Profile ---
    property string powerProfile: "balanced"

    // --- PC Info (polled by sysinfo.sh) ---
    property int cpuUsage: 0
    property int cpuTemp: 0
    property bool gpuAsleep: false  // NVIDIA runtime-suspended (Hybrid); stats not polled
    property int gpuUsage: 0
    property int gpuTemp: 0
    property int gpuMemUsed: 0    // MiB
    property int gpuMemTotal: 0   // MiB
    property int ramUsed: 0       // MiB
    property int ramTotal: 0      // MiB
    property int diskUsed: 0      // GiB
    property int diskTotal: 0     // GiB
    property string uptime: ""
    property string kernel: ""
    property string hostname: ""
    property string bootSpeed: ""
    property string cpuModel: ""
    property string gpuModel: ""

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

    // --- Notification History (populated by SystemMonitors from notification-logger.py output) ---
    property var notifications: []

    // --- Media (pushed by the music daemon through globals/Music.qml) ---
    property string mediaState: "stopped"    // "playing" / "paused" / "stopped"
    property bool mediaActive: mediaState === "playing" || mediaState === "paused"
    // True from the moment a track is requested until audio is really running
    // (YouTube needs several seconds to resolve a stream). Drives the player's
    // loading indicator.
    property bool mediaLoading: false
    property string mediaTitle: ""
    property string mediaArtist: ""
    property string mediaAlbum: ""
    property string mediaArtUrl: ""
    property string mediaUri: ""
    property int mediaPosition: 0            // seconds
    property int mediaDuration: 0            // seconds
    property bool mediaShuffle: false
    property bool mediaRepeat: false
    property bool mediaSingle: false

    // --- Helper: format bytes/sec to human-readable speed ---
    function formatSpeed(bytesPerSec) {
        if (bytesPerSec < 1024)
            return bytesPerSec.toFixed(0) + " B/s";
        if (bytesPerSec < 1024 * 1024)
            return (bytesPerSec / 1024).toFixed(1) + " KB/s";
        if (bytesPerSec < 1024 * 1024 * 1024)
            return (bytesPerSec / (1024 * 1024)).toFixed(1) + " MB/s";
        return (bytesPerSec / (1024 * 1024 * 1024)).toFixed(2) + " GB/s";
    }

    // --- Helper: format seconds to m:ss ---
    function formatTime(seconds) {
        if (seconds < 0) return "0:00";
        let m = Math.floor(seconds / 60);
        let s = Math.floor(seconds % 60);
        return m + ":" + s.toString().padStart(2, "0");
    }
}
