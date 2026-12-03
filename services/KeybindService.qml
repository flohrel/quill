pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services   // qmllint disable import
import "keybinds.js" as KB
import "notifications.js" as N

// Keybind cheatsheet (#15): `qs ipc call cheatsheet toggle` opens (or
// closes) the overlay on the focused output, like the power menu. The niri
// config (and every file it includes) is re-read on each toggle, so the
// sheet always matches what is on disk; there is no file watching.
Singleton {
    id: root

    property var groups: []

    signal toggleRequested(string screenName)

    function toggle() {
        root.reload()
        root.toggleRequested(N.popupScreen(NiriService.focusedOutput,
                                           Quickshell.screens.map(s => s.name)))
    }

    function reload() {
        var stats = {}
        var path = KB.configPath({
            NIRI_CONFIG: Quickshell.env("NIRI_CONFIG"),
            XDG_CONFIG_HOME: Quickshell.env("XDG_CONFIG_HOME"),
            HOME: Quickshell.env("HOME")
        })
        // A parser bug must never keep the sheet from opening: fall back to
        // the empty state ("No binds found") and say why in the log.
        try {
            root.groups = KB.buildGroups(KB.loadEntries(path, root.readFile, stats))
        } catch (e) {
            console.warn("keybinds: could not read", path, "-", e)
            root.groups = []
            return
        }
        if (stats.errors > 0)
            console.warn("keybinds: skipped", stats.errors, "unreadable bind(s) in", path)
    }

    // Synchronous read: without blockAllReads, text() right after reload()
    // returns the PREVIOUS file's content (same trap as BrightnessService).
    function readFile(path) {
        try {
            file.path = path
            file.reload()
            return file.text() || ""
        } catch (e) {
            return ""
        }
    }

    FileView {
        id: file
        blockLoading: true
        blockAllReads: true
        printErrors: false
    }

    IpcHandler {
        target: "cheatsheet"
        function toggle(): void { root.toggle() }
    }
}
