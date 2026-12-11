pragma Singleton
import QtQuick

// In-process bridge from components to shell.qml's IPC functions.
// Replaces spawning `quickshell ipc call shell <fn>` (a whole new process) just
// to reach our own ShellRoot. shell.qml listens and dispatches on the next
// event-loop turn, so a handler never tears down the item it is running in.
//
//   ShellBus.call("closeMenu")
//   ShellBus.call("openMenu", "wifi")
QtObject {
    signal call(string fn, string arg)
}
