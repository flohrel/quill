import QtQuick
import QtTest
import "../services/hotspot.js" as H

TestCase {
    name: "hotspot"

    function st(phase, restoreRadio) { return { phase: phase, restoreRadio: restoreRadio } }
    function toggle(wifiOn) { return { type: "toggle", wifiOn: wifiOn } }
    function startExit(code) { return { type: "startExit", code: code } }
    function stopExit(code) { return { type: "stopExit", code: code } }
    readonly property var wifiOff: ({ type: "wifiOff" })
    readonly property var cableLost: ({ type: "cableLost" })
    function ap(active, other) { return { type: "ap", active: active, other: other === true } }

    function test_defaults() { compare(H.defaults(), st("off", false)) }

    // ---- state machine: one row per transition ----
    function test_next_data() {
        return [
            { tag: "off, radio off: turn on",     from: st("off", false),      ev: toggle(false), to: st("starting", true),  cmds: ["radioOn", "start"] },
            { tag: "off, radio on: turn on",      from: st("off", false),      ev: toggle(true),  to: st("starting", false), cmds: ["start"] },
            { tag: "failed, radio off: retry",    from: st("failed", false),   ev: toggle(false), to: st("starting", true),  cmds: ["radioOn", "start"] },
            { tag: "failed, radio on: retry",     from: st("failed", false),   ev: toggle(true),  to: st("starting", false), cmds: ["start"] },
            { tag: "started",                     from: st("starting", true),  ev: startExit(0),  to: st("on", true),        cmds: [] },
            { tag: "start failed, radio was off", from: st("starting", true),  ev: startExit(3),  to: st("failed", false),   cmds: ["radioOff"] },
            { tag: "start failed, radio was on",  from: st("starting", false), ev: startExit(3),  to: st("failed", false),   cmds: [] },
            { tag: "cancelled while starting",    from: st("starting", true),  ev: toggle(true),  to: st("stopping", true),  cmds: ["stop"] },
            { tag: "late start success",          from: st("stopping", true),  ev: startExit(0),  to: st("stopping", true),  cmds: [] },
            { tag: "late start failure",          from: st("stopping", true),  ev: startExit(15), to: st("stopping", true),  cmds: [] },
            { tag: "late start after stop",       from: st("off", false),      ev: startExit(0),  to: st("off", false),      cmds: [] },
            { tag: "turn off, radio was off",     from: st("on", true),        ev: toggle(true),  to: st("stopping", true),  cmds: ["stop"] },
            { tag: "turn off, radio was on",      from: st("on", false),       ev: toggle(true),  to: st("stopping", false), cmds: ["stop"] },
            { tag: "cable gone while on",         from: st("on", true),        ev: cableLost,     to: st("stopping", true),  cmds: ["stop"] },
            { tag: "cable gone while off",        from: st("off", false),      ev: cableLost,     to: st("off", false),      cmds: [] },
            { tag: "cable gone while starting",   from: st("starting", true),  ev: cableLost,     to: st("starting", true),  cmds: [] },
            { tag: "user switches Wi-Fi off",     from: st("on", true),        ev: wifiOff,       to: st("on", false),       cmds: [] },
            { tag: "Wi-Fi off while starting",    from: st("starting", true),  ev: wifiOff,       to: st("starting", false), cmds: [] },
            { tag: "Wi-Fi off, hotspot off",      from: st("off", false),      ev: wifiOff,       to: st("off", false),      cmds: [] },
            { tag: "toggle while stopping",       from: st("stopping", true),  ev: toggle(true),  to: st("stopping", true),  cmds: [] },
            { tag: "stopped, radio was off",      from: st("stopping", true),  ev: stopExit(0),   to: st("off", false),      cmds: ["radioOff"] },
            { tag: "stopped, radio was on",       from: st("stopping", false), ev: stopExit(0),   to: st("off", false),      cmds: [] },
            { tag: "stop failed",                 from: st("stopping", true),  ev: stopExit(1),   to: st("on", true),        cmds: [] },
            { tag: "ended outside, radio was off", from: st("on", true),       ev: ap(false),     to: st("off", false),      cmds: ["radioOff"] },
            { tag: "ended outside, radio was on", from: st("on", false),       ev: ap(false),     to: st("off", false),      cmds: [] },
            { tag: "another network took over",   from: st("on", true),        ev: ap(false, true), to: st("off", false),    cmds: [] },
            { tag: "started outside quill",       from: st("off", false),      ev: ap(true),      to: st("on", false),       cmds: [] },
            { tag: "failed, then seen running",   from: st("failed", false),   ev: ap(true),      to: st("on", false),       cmds: [] },
            { tag: "still on",                    from: st("on", true),        ev: ap(true),      to: st("on", true),        cmds: [] },
            { tag: "still off",                   from: st("off", false),      ev: ap(false),     to: st("off", false),      cmds: [] },
            { tag: "still failed",                from: st("failed", false),   ev: ap(false),     to: st("failed", false),   cmds: [] },
            { tag: "starting ignores up",         from: st("starting", true),  ev: ap(true),      to: st("starting", true),  cmds: [] },
            { tag: "starting ignores down",       from: st("starting", true),  ev: ap(false),     to: st("starting", true),  cmds: [] },
            { tag: "stopping ignores up",         from: st("stopping", true),  ev: ap(true),      to: st("stopping", true),  cmds: [] },
            { tag: "stopping ignores down",       from: st("stopping", true),  ev: ap(false),     to: st("stopping", true),  cmds: [] }
        ]
    }
    function test_next(row) {
        var before = JSON.stringify(row.from)
        var r = H.next(row.from, row.ev)
        compare(r.state, row.to)
        compare(r.commands, row.cmds)
        compare(JSON.stringify(row.from), before)   // input never mutated
    }

    // ---- labels ----
    function test_switchOn() {
        compare(["off", "starting", "on", "stopping", "failed"].map(H.switchOn), [false, true, true, false, false])
    }
    function test_holdsRadio() {
        compare(["off", "starting", "on", "stopping", "failed"].map(H.holdsRadio), [false, true, true, true, false])
    }
    function test_hubRow() {
        compare(H.hubRow("off", false, true), { enabled: false, status: "No Wi-Fi adapter" })
        compare(H.hubRow("off", true, false), { enabled: false, status: "Not supported by this adapter" })
        compare(H.hubRow("off", true, true), { enabled: true, status: "Off" })
        compare(H.hubRow("starting", true, true), { enabled: true, status: "Starting…" })
        compare(H.hubRow("on", true, true), { enabled: true, status: "On" })
        compare(H.hubRow("stopping", true, true), { enabled: true, status: "Stopping…" })
        compare(H.hubRow("failed", true, true), { enabled: true, status: "Couldn't start" })
    }
    function test_pageLine() {
        compare(H.pageLine("off", true, false, false), "Shares your wired connection.")
        compare(H.pageLine("off", true, true, false), "Shares your wired connection. Wi-Fi disconnects while it's on.")
        compare(H.pageLine("starting", true, true, false), "Starting…")
        compare(H.pageLine("on", true, false, false), "Sharing Ethernet")
        compare(H.pageLine("stopping", true, false, false), "Stopping…")
        compare(H.pageLine("failed", true, false, false), "Couldn't start")
    }
    function test_pageLine_without_cable() {
        compare(H.pageLine("off", false, true, false), "Connect a cable to share.")
        compare(H.pageLine("on", false, false, false), "No wired connection. Stopping in a few seconds…")
        compare(H.pageLine("off", false, false, true), "Stopped: no wired connection. Connect a cable to share.")
        compare(H.pageLine("off", true, false, true), "Shares your wired connection.")   // cable back
    }
    function test_canToggle() {
        var phases = ["off", "starting", "on", "stopping", "failed"]
        compare(phases.map(function (p) { return H.canToggle(p, true) }), [true, true, true, false, true])
        compare(phases.map(function (p) { return H.canToggle(p, false) }), [false, true, true, false, false])
    }

    // ---- QR code ----
    function test_payload() {
        compare(H.wifiPayload("quill-hotspot", "abc"), "WIFI:T:WPA;S:quill-hotspot;P:abc;;")
    }
    function test_payload_escapes() {
        var b = "\\"   // one backslash
        compare(H.wifiPayload('a;b,c:d"e' + b + "f", "p;w"),
                "WIFI:T:WPA;S:a" + b + ";b" + b + ",c" + b + ":d" + b + '"e' + b + b + "f;P:p" + b + ";w;;")
    }
    function test_parseQr() {
        compare(H.parseQr("##  \n  ##\n"), ["10", "01"])
        compare(H.parseQr("    \n  ##\n"), ["00", "01"])
    }
    function test_parseQr_unusable() {
        compare(H.parseQr(""), [])
        compare(H.parseQr(undefined), [])
        compare(H.parseQr("##  \n##\n"), [])
        compare(H.parseQr("##  \n"), [])
        compare(H.parseQr("error"), [])
    }
}
