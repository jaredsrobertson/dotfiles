pragma Singleton
import QtQuick

// In-process bridge from components to shell.qml's IPC functions, plus the
// little shell state components read (menu open + page, bar windows).
// shell.qml listens and dispatches on the next event-loop turn, so a handler
// never tears down the item it is running in.
//
//   ShellBus.call("closeMenu")
//   ShellBus.call("openMenu", "wifi")
QtObject {
    signal call(string fn, string arg)

    // Written by shell.qml: drives the bar's active-page pill.
    property bool menuOpen: false
    property string menuPage: ""

    // Local agent (~/.config/agent): idle | listening | recording | thinking |
    // speaking. Set over IPC (agentState); drives the bar indicator.
    property string agentState: "idle"

    // Bar windows (one per screen). The menu's focus grab includes them.
    property var bars: []
    function registerBar(w) { if (bars.indexOf(w) < 0) bars = bars.concat([w]) }
    function unregisterBar(w) { bars = bars.filter(b => b !== w) }
}
