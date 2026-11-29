pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services   // qmllint disable import
import "notifications.js" as N

// Power menu over IPC: `qs ipc call power toggle` opens (or closes) the power
// overlay from a compositor key bind, e.g. in place of an external logout
// menu. The overlay state is per bar, so this only names the target output —
// the focused one, else the first screen (same rule as the notification
// stack) — and each Bar toggles its own controller when it is the target.
Singleton {
    id: root

    signal toggleRequested(string screenName)

    function toggle() {
        root.toggleRequested(N.popupScreen(NiriService.focusedOutput,
                                           Quickshell.screens.map(s => s.name)))
    }

    IpcHandler {
        target: "power"
        function toggle(): void { root.toggle() }
    }
}
