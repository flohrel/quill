.pragma library

// Pure hotspot logic (#8): the on/off state machine, labels, and the QR code's
// text. No Qt, no I/O — unit-tested in tests/tst_hotspot.qml. HotspotService
// feeds it events and runs the commands it returns.

// restoreRadio: quill switched the Wi-Fi radio on for this start, so it
// switches it off again when the hotspot ends (or can't start).
function defaults() { return { phase: "off", restoreRadio: false } }

function _step(phase, restoreRadio, commands) {
    return { state: { phase: phase, restoreRadio: restoreRadio }, commands: commands || [] }
}

// → { state, commands }, commands ∈ radioOn | radioOff | start | stop, in order.
function next(state, ev) {
    var phase = state.phase, restore = state.restoreRadio
    var idle = phase === "off" || phase === "failed"
    var restoreCmds = restore ? ["radioOff"] : []
    switch (ev.type) {
    case "toggle":
        if (idle) return ev.wifiOn ? _step("starting", false, ["start"])
                                   : _step("starting", true, ["radioOn", "start"])
        if (phase !== "stopping") return _step("stopping", restore, ["stop"])
        break
    case "wifiOff":     // the radio went off by itself or by hand: no longer ours to restore
        return _step(phase, false)
    case "cableLost":   // no wired connection for a while: nothing left to share
        if (phase === "on") return _step("stopping", restore, ["stop"])
        break
    case "startExit":   // after a cancel the phase is already "stopping": ignored
        if (phase !== "starting") break
        return ev.code === 0 ? _step("on", restore) : _step("failed", false, restoreCmds)
    case "stopExit":
        if (phase !== "stopping") break
        return ev.code === 0 ? _step("off", false, restoreCmds) : _step("on", restore)
    case "ap":          // what NetworkManager reports; quill's own start/stop in progress wins
        // Ended outside quill: the radio goes back as it was, unless another
        // network is using it now.
        if (phase === "on" && !ev.active) return _step("off", false, ev.other ? [] : restoreCmds)
        if (idle && ev.active) return _step("on", false)
        break
    }
    return _step(phase, restore)
}

function switchOn(phase) { return phase === "starting" || phase === "on" }
function holdsRadio(phase) { return switchOn(phase) || phase === "stopping" }

var _labels = { off: "Off", starting: "Starting…", on: "On", stopping: "Stopping…", failed: "Couldn't start" }

function hubRow(phase, hasAdapter, supported) {
    if (!hasAdapter) return { enabled: false, status: "No Wi-Fi adapter" }
    if (!supported) return { enabled: false, status: "Not supported by this adapter" }
    return { enabled: true, status: _labels[phase] }
}

// stoppedForCable: the hotspot last ended because the cable was out.
function pageLine(phase, wiredConnected, wifiConnected, stoppedForCable) {
    if (phase === "off" && !wiredConnected)
        return (stoppedForCable ? "Stopped: no wired connection. " : "") + "Connect a cable to share."
    if (phase === "off")
        return "Shares your wired connection." + (wifiConnected ? " Wi-Fi disconnects while it's on." : "")
    if (phase === "on")
        return wiredConnected ? "Sharing Ethernet" : "No wired connection. Stopping in a few seconds…"
    return _labels[phase]
}

// Starting needs a cable; switching off always works.
function canToggle(phase, wiredConnected) {
    return switchOn(phase) || (phase !== "stopping" && wiredConnected)
}

// Text of a Wi-Fi QR code. \ ; , : and " are escaped with a backslash.
function wifiPayload(ssid, psk) {
    function esc(s) { return String(s).replace(/([;,:"\\])/g, "\\$1") }
    return "WIFI:T:WPA;S:" + esc(ssid) + ";P:" + esc(psk) + ";;"
}

// `qrencode -t ASCII -m 0` (two characters per module, "#" = dark) → one
// "0101…" string per row; [] unless it is a complete square.
function parseQr(text) {
    var lines = String(text || "").split("\n")
    if (lines[lines.length - 1] === "") lines.pop()
    var out = []
    for (var i = 0; i < lines.length; i++) {
        if (lines[i].length !== lines.length * 2) return []
        var row = ""
        for (var x = 0; x < lines[i].length; x += 2) row += lines[i][x] === "#" ? "1" : "0"
        out.push(row)
    }
    return out
}
