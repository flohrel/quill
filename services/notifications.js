.pragma library

// Pure notification logic for NotificationService (#14). No Qt imports;
// array helpers return new arrays. Spec:
// docs/superpowers/specs/quill-notifications-design.md.

var DEFAULT_TIMEOUT_MS = { low: 3000, normal: 5000, critical: 0 }

// freedesktop urgency byte -> name. Unknown values are treated as normal.
function urgencyName(enumValue) {
    if (enumValue === 0) return "low"
    if (enumValue === 2) return "critical"
    return "normal"
}

// Effective timeout in ms; 0 means "never expires". freedesktop semantics,
// as common daemons: -1 (or any negative) -> urgency default, 0 -> never, >0 -> app value.
function resolveTimeoutMs(urgency, expireTimeoutMs) {
    if (expireTimeoutMs > 0) return expireTimeoutMs
    if (expireTimeoutMs === 0) return 0
    var d = DEFAULT_TIMEOUT_MS[urgency]
    return d === undefined ? DEFAULT_TIMEOUT_MS.normal : d
}

// Quickshell's Notification.expireTimeout -> ms for resolveTimeoutMs. It is
// already in ms (verified live, #14); any negative means "unset" (-1).
function appTimeoutMs(expireTimeout) {
    return expireTimeout < 0 ? -1 : expireTimeout
}

// Newest first. A re-sent (replaced) id keeps its slot.
function pushId(order, id) {
    if (order.indexOf(id) !== -1) return order.slice()
    return [id].concat(order)
}

function removeId(order, id) {
    return order.filter(function (x) { return x !== id })
}

function visibleIds(order, cap) {
    return order.slice(0, cap)
}

// `busctl --user status <name>` prints KEY=value lines; the owner's process
// name is on the Comm= line. No owner -> busctl fails with empty stdout.
function ownerFromBusctl(stdout) {
    var lines = (stdout || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
        if (lines[i].indexOf("Comm=") === 0) return lines[i].slice(5).trim()
    }
    return ""
}

// Next reclaim step for the org.freedesktop.Notifications name. Quickshell's
// D-Bus server is process-wide and re-registers by itself whenever the owner
// leaves, so quill never recreates it: it only re-probes.
// A free name is transient (our server is about to grab it): retry, bounded.
// Another daemon owning the name is never touched: quill gives up and logs.
// No owner found after the retries (busctl missing, or our process listed
// under another name) is "unknown", not a foreign daemon.
function reclaimAction(owner, attempts, maxAttempts) {
    if (owner === "qs" || owner === "quickshell") return "done"
    if (owner !== "") return "giveup"
    if (attempts >= maxAttempts) return "unknown"
    return "retry"
}

// DND toggle + indicator only while quill is (or may be) the daemon.
function dndAvailable(enabled, gaveUp) { return !!enabled && !gaveUp }

// One countdown step over the service's remaining-ms map (id -> ms; ids that
// never expire are absent). Only visible, non-hovered ids tick. Returns a new
// map without the expired ids, plus the expired ids.
function tick(remaining, visible, hovered, elapsedMs) {
    var next = {}, expired = []
    for (var k in remaining) {
        var id = Number(k)
        var ms = remaining[k]
        if (visible.indexOf(id) !== -1 && !hovered[k]) ms -= elapsedMs
        if (ms <= 0) expired.push(id)
        else next[k] = ms
    }
    return { remaining: next, expired: expired }
}

// Which screen shows the popup stack: the focused output, else the first.
function popupScreen(focusedOutput, screenNames) {
    if (screenNames.indexOf(focusedOutput) !== -1) return focusedOutput
    return screenNames.length > 0 ? screenNames[0] : ""
}

// DND gate (#15): with do-not-disturb on, only critical notifications pop up.
function shouldPopup(urgency, dnd) {
    return !dnd || urgency === "critical"
}

// Timeout for a held (DND) notification (#15 review I1). Held ones have no
// card to dismiss, so they must always expire: a resolved 0 ("never") falls
// back to the urgency default; anything else is kept as is.
function heldTimeoutMs(urgency, resolvedMs) {
    return resolvedMs > 0 ? resolvedMs : resolveTimeoutMs(urgency, -1)
}

// Ids the shared ticker counts down: visible cards (capped) plus every held
// id (id -> true map; held ones have no card, so they are never hovered).
// Since #4 only transient notifications are held on a timer.
function tickingIds(order, cap, heldMap) {
    var ids = visibleIds(order, cap)
    for (var k in heldMap) {
        var id = Number(k)
        if (ids.indexOf(id) === -1) ids.push(id)
    }
    return ids
}

// ── #65 duplicate collapse ─────────────────────────────────────────────
// Identity of a notification for collapsing: exact app + summary + body +
// urgency. JSON array join so delimiters inside the text can't collide.
function dupKey(appName, summary, body, urgency) {
    function s(v) { return v === undefined || v === null ? "" : String(v) }
    return JSON.stringify([s(appName), s(summary), s(body), s(urgency)])
}

// Live id (other than excludeId) whose key matches, else -1. At most one
// live id per key: every collapse closes the older copy.
function findDuplicate(keysById, key, excludeId) {
    for (var id in keysById)
        if (Number(id) !== excludeId && keysById[id] === key) return Number(id)
    return -1
}

// Copies folded into one card so far, including the new one.
function foldCount(prevCount) { return (prevCount || 1) + 1 }

// How a repeat takes over: pop/retire follows the NEW copy's gate; the old
// copy's retired state is released (its history row is replaced).
function planCollapse(oldRetired, newPops) {
    return { pop: newPops, unretireOld: oldRetired }
}

// --- Countdown indicator (#67). Spec:
// docs/superpowers/specs/quill-notification-countdown-design.md.

// Popup-model edits for a duplicate takeover (#70), given the model's nids in
// order. The old card's row is re-pointed at the new id (and moved to the
// top), never removed + re-inserted: that would destroy the card and build a
// new one (fade-in, icon reload) — the bump flicker. No card for the old id
// (it was held) → a plain insert at the top.
function takeoverOps(nids, oldId, newId) {
    var i = nids.indexOf(oldId)
    if (i === -1) return [{ op: "insert", index: 0, nid: newId }]
    var ops = [{ op: "set", index: i, nid: newId }]
    if (i > 0) ops.push({ op: "move", from: i, to: 0 })
    return ops
}

// Remaining share of the timeout, clamped to [0, 1]; 0 when it never expires.
function countdownFraction(remaining, total) {
    if (!(total > 0)) return 0
    var f = remaining / total
    if (!(f > 0)) return 0
    return f > 1 ? 1 : f
}

// Which indicator a card shows: the setting, unless the card is critical,
// never expires, or the setting is unknown -> "none".
function countdownStyle(setting, critical, total) {
    if (critical || !(total > 0)) return "none"
    return setting === "bar" || setting === "border" ? setting : "none"
}

// Perimeter of a w x h rectangle with corner radius r (clamped to fit).
function roundedRectPerimeter(w, h, r) {
    var rr = Math.max(0, Math.min(r, w / 2, h / 2))
    return 2 * (w + h) - 8 * rr + 2 * Math.PI * rr
}

// ── #4 history ─────────────────────────────────────────────────────────
// Whether an arrival pops up: the panel being open sends everything into the
// list (even critical); transient notifications ignore the panel.
function popGate(urgency, dnd, historyOpen, transient) {
    if (transient) return shouldPopup(urgency, dnd)
    return !historyOpen && shouldPopup(urgency, dnd)
}

// What an arrival becomes. `known`: the id is already in the persisted
// history ids (re-emitted after a reload).
function arrivalPlan(known, retired, pops, transient) {
    if (transient)
        return { state: pops ? "popup" : "transientHeld", record: false, unseen: false }
    if (known)
        return { state: retired ? "retired" : "popup", record: false, unseen: false }
    return { state: pops ? "popup" : "retired", record: true, unseen: true }
}

// What an in-place update (replaces_id) does to an id that has no card yet:
// a history-only (`retired`) or DND-held transient (`held`) one is promoted
// to a popup when the gate allows (`pops`), else it stays put — a held one
// re-arms its held timer. A popup just restarts its countdown.
// "promote" | "stay" | "rearmHeld" | "rearm"
function refreshAction(retired, held, pops) {
    if (retired) return pops ? "promote" : "stay"
    if (held) return pops ? "promote" : "rearmHeld"
    return "rearm"
}

// Transient cards vanish on timeout; the rest retire into the history.
function timeoutOutcome(transient) { return transient ? "expire" : "retire" }

// Move (or insert) id to index 0 with time t. Aligned arrays; new arrays.
function bumpEntry(ids, times, id, t) {
    var nIds = [id], nTimes = [t]
    for (var i = 0; i < ids.length; i++) {
        if (ids[i] === id) continue
        nIds.push(ids[i])
        nTimes.push(times[i])
    }
    return { ids: nIds, times: nTimes }
}

function dropEntry(ids, times, id) {
    var nIds = [], nTimes = []
    for (var i = 0; i < ids.length; i++) {
        if (ids[i] === id) continue
        nIds.push(ids[i])
        nTimes.push(times[i])
    }
    return { ids: nIds, times: nTimes }
}

// History group label: app name, else desktop entry, else "Other".
function groupKey(appName, desktopEntry) {
    if (appName) return String(appName)
    if (desktopEntry) return String(desktopEntry)
    return "Other"
}

// entries: {id, app, time, critical}. Groups newest first; rows newest
// first; ties go to the higher id. byApp has no prototype, so an app named
// "constructor" or "__proto__" is an ordinary key.
function groupHistory(entries) {
    var byApp = Object.create(null), groups = []
    for (var i = 0; i < entries.length; i++) {
        var e = entries[i]
        var g = byApp[e.app]
        if (g === undefined) {
            g = { app: e.app, entries: [], newest: e.time, critical: false }
            byApp[e.app] = g
            groups.push(g)
        }
        g.entries.push(e)
        if (e.time > g.newest) g.newest = e.time
        if (e.critical) g.critical = true
    }
    function newer(a, b) { return b.time - a.time || b.id - a.id }
    groups.sort(function (a, b) { return b.newest - a.newest })
    return groups.map(function (g) {
        g.entries.sort(newer)
        return {
            app: g.app,
            ids: g.entries.map(function (e) { return e.id }),
            newest: g.newest,
            critical: g.critical
        }
    })
}

// Ids to expire so the history fits `max`, oldest first (ids are newest
// first). Protected ids (critical) are skipped. A pending id (a popup, shown
// or queued) is a barrier: the walk stops there, so in a burst nothing newer
// is evicted while an older entry still waits as a popup. Once the older
// ones retire, the next call evicts them first.
function capEvictions(ids, times, protectedIds, max, pendingIds) {
    var out = [], excess = ids.length - max
    for (var i = ids.length - 1; i >= 0 && out.length < excess; i--) {
        if (pendingIds.indexOf(ids[i]) !== -1) break
        if (protectedIds.indexOf(ids[i]) === -1) out.push(ids[i])
    }
    return out
}

// How each live popup (`order`) enters capEvictions. Only a popup with a
// countdown (an id in `remaining`) will retire, so only it is a barrier
// (`pending`). One that never retires (critical, or app timeout 0) must not
// stop the walk, or the history grows past the cap while it is on screen:
// it is only skipped (`skip`, passed as protected).
function capRoles(order, remaining) {
    var pending = [], prot = []
    for (var i = 0; i < order.length; i++)
        (remaining[order[i]] !== undefined ? pending : prot).push(order[i])
    return { pending: pending, skip: prot }
}

function relativeTime(ms) {
    if (ms < 60000) return "now"
    if (ms < 3600000) return Math.floor(ms / 60000) + " min"
    if (ms < 86400000) return Math.floor(ms / 3600000) + " h"
    return Math.floor(ms / 86400000) + " d"
}

// Unseen badge: hidden while the panel is open.
function badgeCount(unseen, historyOpen) { return historyOpen ? 0 : unseen }

function historyTransition(wasOpen, isOpen) {
    if (!wasOpen && isOpen) return "opened"
    if (wasOpen && !isOpen) return "closed"
    return ""
}
