pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import "hotspot.js" as Hot

// Wi-Fi hotspot (#8): one saved NetworkManager profile, run through
// scripts/hotspot.sh because Quickshell.Networking can't create or start an
// access point. Decisions are pure (hotspot.js); this singleton runs the
// commands and reports what NetworkManager says. The radio goes through
// NetworkService, so the latch and airplane mode see an ordinary Wi-Fi change.
//
// The password is held only while a page shows it. Never log script output.
Singleton {
    id: root

    property var state: Hot.defaults()
    property bool supported: true        // until the adapter says otherwise
    readonly property string phase: state.phase
    readonly property bool on: phase === "on"
    readonly property bool holdsRadio: Hot.holdsRadio(phase)
    // Until the radio is back as it was: the bar and hub show the hotspot, not
    // a Wi-Fi icon that appears for a moment and goes.
    readonly property bool inUse: holdsRadio || _restoring
    property bool _restoring: false
    readonly property string iface: NetworkService.wifiDevice ? NetworkService.wifiDevice.name : ""
    readonly property var row: Hot.hubRow(phase, iface !== "", supported)

    readonly property bool canToggle: Hot.canToggle(phase, WiredService.anyConnected)

    function toggle() {
        if (!canToggle || (!row.enabled && !holdsRadio)) return
        _dispatch({ type: "toggle", wifiOn: NetworkService.wifiEnabled })
    }

    function _dispatch(ev) {
        var r = Hot.next(state, ev)
        if (r.commands.indexOf("radioOff") >= 0) _restoring = true   // before the phase drops
        state = r.state
        r.commands.forEach(_run)
    }
    function _run(cmd) {
        switch (cmd) {
        case "radioOn":  NetworkService.setWifiEnabled(true); break
        case "radioOff": radioOffProc.running = true; break
        case "start":    startProc.running = true; break
        case "stop":     // cancelling: stop only once the start is really over
            if (startProc.running) startProc.running = false
            else stopProc.running = true
            break
        }
    }
    function _script(args) { return ["sh", Quickshell.shellDir + "/scripts/hotspot.sh"].concat(args) }

    // Put the radio back, unless the user has picked a Wi-Fi network meanwhile
    // (e.g. while the hotspot was still starting): that must not be cut off.
    Process {
        id: radioOffProc
        command: root._script(["active", Config.hotspot.name])
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text.trim() !== "other" && !root.holdsRadio) NetworkService.setWifiEnabled(false)
                root._restoring = false
            }
        }
        onExited: root._restoring = false
    }
    Connections {
        target: NetworkService
        function onWifiEnabledChanged() {
            if (!NetworkService.wifiEnabled) root._dispatch({ type: "wifiOff" })
        }
    }

    Process {
        id: startProc
        command: root._script(["start", Config.hotspot.name, root.iface])
        onExited: (exitCode) => {
            if (exitCode !== 0 && root.phase === "starting")
                console.warn("HotspotService: start failed, exit code", exitCode)
            root._dispatch({ type: "startExit", code: exitCode })
            if (root.phase === "stopping") stopProc.running = true   // it was cancelled
            root.refresh()
        }
    }
    Process {
        id: stopProc
        command: root._script(["stop", Config.hotspot.name])
        onExited: (exitCode) => {
            if (exitCode !== 0) console.warn("HotspotService: stop failed, exit code", exitCode)
            root._dispatch({ type: "stopExit", code: exitCode })
            root.refresh()
        }
    }

    // ---- live state: any NM event → debounced check. No polling loop.
    // A check that began before the phase last changed is out of date (a "no"
    // from before a start would switch a running hotspot off): run it again.
    property int _phaseSerial: 0
    property int _checkSerial: 0
    property bool _dirty: false
    onPhaseChanged: {
        _phaseSerial++
        if (phase === "starting" || phase === "on") stoppedForCable = false
    }

    function refresh() {
        if (activeProc.running) { _dirty = true; return }
        _dirty = false
        _checkSerial = _phaseSerial
        activeProc.running = true
    }
    Process {
        id: activeProc
        command: root._script(["active", Config.hotspot.name])
        stdout: StdioCollector { id: activeOut }
        onExited: {
            var answer = activeOut.text.trim()
            if (root._checkSerial !== root._phaseSerial) root._dirty = true
            else if (answer !== "") root._dispatch({ type: "ap", active: answer === "yes", other: answer === "other" })
            if (root._dirty) Qt.callLater(root.refresh)
        }
    }
    Process {
        id: monitorProc
        command: ["nmcli", "monitor"]
        running: true
        stdout: SplitParser { onRead: debounce.restart() }
        onExited: monitorRestart.start()
    }
    Timer { id: debounce; interval: Config.hotspot.refreshDebounceMs; onTriggered: root.refresh() }
    Timer { id: monitorRestart; interval: 2000; onTriggered: monitorProc.running = true }
    Component.onCompleted: refresh()

    onIfaceChanged: {
        supported = true
        if (iface === "") return
        // Set here, not bound: a command bound to `iface` still holds the old
        // name while this handler runs.
        supportedProc.command = _script(["supported", iface])
        supportedProc.running = true
    }
    Process {
        id: supportedProc
        onExited: (exitCode) => root.supported = exitCode === 0
    }

    // ---- cable out: without a wired connection there is nothing to share, and
    // the hotspot keeps this machine off Wi-Fi. Waits a little, for a replug.
    property bool stoppedForCable: false
    readonly property bool _cableMissing: on && !WiredService.anyConnected
    on_CableMissingChanged: _cableMissing ? cableTimer.restart() : cableTimer.stop()
    Timer {
        id: cableTimer
        interval: Config.hotspot.cableGraceMs
        onTriggered: {
            root.stoppedForCable = true
            root._dispatch({ type: "cableLost" })
        }
    }

    // ---- password + QR code, only while a page shows them. Counted: there is
    // one NetworkPopup per screen.
    property int _detailUsers: 0
    readonly property bool _detailsLive: _detailUsers > 0 && on
    property string password: ""
    property var qr: []

    function wantDetails() { _detailUsers++ }
    function releaseDetails() { _detailUsers = Math.max(0, _detailUsers - 1) }

    on_DetailsLiveChanged: {
        password = ""
        qr = []
        if (_detailsLive) passwordProc.running = true
    }
    Process {
        id: passwordProc
        command: root._script(["password", Config.hotspot.name])
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root._detailsLive) return
                root.password = this.text.replace(/\n$/, "")
                if (root.password !== "") { qrProc.stdinEnabled = true; qrProc.running = true }
            }
        }
    }
    Process {
        id: qrProc
        command: root._script(["qr"])
        onStarted: {
            write(Hot.wifiPayload(Config.hotspot.name, root.password))
            stdinEnabled = false   // closes stdin, so qrencode sees the end
        }
        stdout: StdioCollector {
            onStreamFinished: if (root._detailsLive) root.qr = Hot.parseQr(this.text)
        }
    }
}
