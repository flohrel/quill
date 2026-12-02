pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import "notifications.js" as N

// quill's notification daemon (#14). Owns org.freedesktop.Notifications while
// quill runs. If another daemon already holds the name, quill leaves it alone
// and logs once; any D-Bus-activatable daemon remains the fallback while qs
// is down.
//
// How Quickshell 0.3.2 works (read from its source, #14 review): the D-Bus
// server is a process-wide singleton that registers the name once and
// re-registers by itself (QDBusServiceWatcher) whenever the current owner
// leaves. The QML NotificationServer is only a listener attached to it on
// reload. So the listener must ALWAYS exist while enabled (otherwise quill
// holds the name and drops everything, e.g. after a hot reload), and reclaim
// is just: probe the owner, retry briefly while the name is free, give up
// (with a warning) if another daemon holds it.
// Config.notifications.enabled=false turns quill's daemon off entirely.
//
// History (#4) is a second view of the same live notifications, not a copy.
// A notification is a popup (card + countdown), history-only ("retired": open,
// no card) or gone (closed, _forget ran). A popup's timeout RETIRES it: the
// card leaves but the notification stays open on D-Bus, so its actions still
// work from the history panel. Only transient ones (OSDs) are expire()d on
// timeout, and they never enter the history. Every open non-transient id is
// listed in the history (historyIds/historyTimes, newest first), popups
// included; the cap (Config.notifications.historyMax) expires the oldest
// history-only ones.
Singleton {
    id: root

    // State that must survive a hot reload (#15 review I3, #4). On a reload the
    // server re-emits live notifications into the new generation's singleton;
    // without this, dnd fell back to false and history-only ones re-popped.
    // Quickshell 0.3.2 (src/core/persistentprops.cpp, reload.cpp, generation.cpp):
    // the old values are copied in during the generation's reload phase, which
    // runs before NotificationServer re-emits (PostReloadHook, after the old
    // generation is destroyed). A Singleton is a Scope (ReloadPropagator) and
    // matches its direct children to the old generation's BY INDEX, not by
    // reloadableId, so keep this the FIRST child object. Survives reloads only:
    // a full qs restart starts fresh (DND and history stay session-only).
    // Plain lists (parallel arrays), not JS maps, so no JS value crosses engines.
    PersistentProperties {
        id: persist
        reloadableId: "notificationsDnd"
        property bool dnd: false
        // History-only ids: a re-emitted one comes back without a card.
        property list<int> retiredIds: []
        // Every open non-transient id, newest first, with its arrival time (ms).
        property list<int> historyIds: []
        property list<real> historyTimes: []
        // Arrived since the panel was last opened (bell badge, row dots).
        property list<int> unseenIds: []
    }

    // Live popup ids, newest first (N.pushId / N.removeId).
    property var order: []
    // True while another daemon shows notifications instead of quill: the
    // daemon is disabled in Config, or reclaim gave up.
    readonly property bool fallbackActive: !Config.notifications.enabled || root._gaveUp
    property bool _gaveUp: false
    // DND toggle and the bell are shown only while quill is (or may be) the daemon.
    readonly property bool dndAvailable: N.dndAvailable(Config.notifications.enabled, root._gaveUp)
    readonly property bool serverUp: serverLoader.status === Loader.Ready && serverLoader.item !== null

    // Same ids as `order`, as a ListModel ({ nid }) so popup Repeaters keep
    // their card delegates when the list changes.
    property ListModel popupModel: ListModel {}

    // Countdown state lives here, not per card (spec: one shared stack and
    // timers), so every output's copy of a card shows the same countdown.
    // id -> remaining ms; ids that never expire are absent.
    property var remaining: ({})
    property var _hovered: ({})

    signal replaced(int id)
    // A repeat (#65) took over `oldId` under `newId`; views holding per-id
    // state (the history panel's expanded row) re-point it.
    signal takenOver(int oldId, int newId)

    property var _byId: ({})
    property var _timeouts: ({})

    // Duplicate collapse (#65): id -> N.dupKey, and id -> copies folded into
    // its card (absent = 1). An exact repeat of a live notification takes
    // over the older one (which is expire()d), re-topped, with ×N.
    property var _keys: ({})
    property var count: ({})
    function repeatCount(id) { return root.count[id] || 1 }
    function _keyOf(n) { return N.dupKey(n.appName, n.summary, n.body, N.urgencyName(n.urgency)) }
    function _setKey(id, key) { var k = Object.assign({}, root._keys); k[id] = key; root._keys = k }

    // A persisted list<…> as a plain JS array (the N helpers concat/filter).
    function _plain(a) { var r = []; for (var i = 0; i < a.length; i++) r.push(a[i]); return r }

    // Do-not-disturb (#15), session-only. While on, non-critical notifications
    // don't pop: they go straight to the history (unseen, on the bell badge).
    // Turning it off does not replay them; the badge is the cue.
    property alias dnd: persist.dnd
    function setDnd(on) { root.dnd = on }
    function toggleDnd() { root.setDnd(!root.dnd) }

    // History-only ids as an id -> true map (lookups).
    readonly property var _retired: {
        var h = {}, a = persist.retiredIds
        for (var i = 0; i < a.length; i++) h[a[i]] = true
        return h
    }
    function _isRetired(id) { return root._retired[id] === true }
    function _unretire(id) {
        if (!root._isRetired(id)) return
        persist.retiredIds = root._plain(persist.retiredIds).filter(function (x) { return x !== id })
    }
    // Popup (or new arrival) -> history-only: the card leaves, the notification
    // stays open (never expire()d here).
    function _retire(id) {
        root.order = N.removeId(root.order, id)
        for (var i = 0; i < root.popupModel.count; i++) {
            if (root.popupModel.get(i).nid === id) { root.popupModel.remove(i); break }
        }
        var t = Object.assign({}, root._timeouts); delete t[id]; root._timeouts = t
        var r = Object.assign({}, root.remaining); delete r[id]; root.remaining = r
        // A hovered card that retires must not leave its id paused.
        root.setHovered(id, false)
        if (!root._isRetired(id)) {
            var a = root._plain(persist.retiredIds); a.push(id); persist.retiredIds = a
        }
    }

    // Transient notifications held back (DND) on a timer: id -> true. Not
    // persisted: a reload re-emits them and they are held again.
    property var _transientHeld: ({})

    // ---- history (#4)
    // Screens whose history panel is open (name -> true). Two screens act as
    // one panel: side effects run on the transitions of historyOpen.
    property var _historyScreens: ({})
    readonly property bool historyOpen: Object.keys(root._historyScreens).length > 0

    readonly property var unseen: root._plain(persist.unseenIds).filter(function (id) {
        return root._byId[id] !== undefined
    })
    readonly property int badge: N.badgeCount(root.unseen.length, root.historyOpen)

    // Open history entries only (a persisted id whose notification closed
    // during a reload is skipped).
    readonly property var historyGroups: {
        var ids = persist.historyIds, times = persist.historyTimes, e = []
        for (var i = 0; i < ids.length; i++) {
            var n = root._byId[ids[i]]
            if (!n) continue
            e.push({ id: ids[i], app: N.groupKey(n.appName, n.desktopEntry),
                     time: times[i], critical: root.urgency(ids[i]) === "critical" })
        }
        return N.groupHistory(e)
    }
    readonly property int historyCount: {
        var ids = persist.historyIds, c = 0
        for (var i = 0; i < ids.length; i++) if (root._byId[ids[i]] !== undefined) c++
        return c
    }

    signal historyToggleRequested(string screenName)

    function arrivedAt(id) {
        var i = root._plain(persist.historyIds).indexOf(id)
        return i === -1 ? 0 : persist.historyTimes[i]
    }
    function isUnseen(id) { return root._plain(persist.unseenIds).indexOf(id) !== -1 }

    function _bump(id) {
        var h = N.bumpEntry(root._plain(persist.historyIds), root._plain(persist.historyTimes), id, Date.now())
        persist.historyIds = h.ids
        persist.historyTimes = h.times
    }
    function _markUnseen(id) { persist.unseenIds = N.pushId(root._plain(persist.unseenIds), id) }

    // Expire the oldest history-only entries over Config.notifications.historyMax.
    // Popups and critical ones are never evicted. The oldest go first, and a
    // pending popup (shown or queued in `order`, with a countdown) holds the
    // line: nothing newer than it is evicted, so in a burst the newest (which
    // time out first) are never closed ahead of older queued ones. A popup
    // that never retires is only skipped, not a barrier (N.capRoles). Runs
    // after a recorded arrival and after popups retire (timeout, panel open).
    // Never call it from inside a loop over `order`: an eviction closes a
    // notification (_forget).
    function _enforceCap() {
        var ids = root._plain(persist.historyIds)
        var roles = N.capRoles(root.order, root.remaining)
        var prot = roles.skip.slice()
        for (var i = 0; i < ids.length; i++)
            if (root.urgency(ids[i]) === "critical") prot.push(ids[i])
        var out = N.capEvictions(ids, root._plain(persist.historyTimes), prot,
                                 Config.notifications.historyMax, roles.pending)
        for (var j = 0; j < out.length; j++) {
            if (root.byId(out[j])) root.expire(out[j])
            else root._forget(out[j])   // stale persisted id: just drop it
        }
    }

    // Each history panel registers its screen on show and removes it on hide.
    function setHistoryOpen(screenName, on) {
        var was = root.historyOpen
        var s = Object.assign({}, root._historyScreens)
        if (on) s[screenName] = true; else delete s[screenName]
        root._historyScreens = s
        var tr = N.historyTransition(was, Object.keys(s).length > 0)
        if (tr === "opened") {
            // The list shows them already; a card under the panel would only
            // repeat it. Transient ones (OSDs) stay up.
            var ids = root.order.slice()
            for (var i = 0; i < ids.length; i++) {
                var n = root.byId(ids[i])
                if (n && !n.transient) root._retire(ids[i])
            }
            // Retired popups are no longer protected from the cap.
            root._enforceCap()
        } else if (tr === "closed") {
            persist.unseenIds = []
        }
    }

    // Same target rule as PowerMenuService: the focused output, else the first.
    // Nothing to show while quill isn't the daemon (the bell is hidden then).
    function toggleHistory() {
        if (!root.dndAvailable) return
        root.historyToggleRequested(N.popupScreen(NiriService.focusedOutput,
                                                  Quickshell.screens.map(s => s.name)))
    }

    IpcHandler {
        target: "notifications"
        function toggleDnd(): void { root.toggleDnd() }
        function toggleHistory(): void { root.toggleHistory() }
    }
    property int _attempts: 0

    function byId(id) { return root._byId[id] || null }
    function timeoutMs(id) { var t = root._timeouts[id]; return t === undefined ? 0 : t }
    function urgency(id) { var n = byId(id); return n ? N.urgencyName(n.urgency) : "normal" }

    function dismiss(id) { var n = byId(id); if (n) n.dismiss() }
    function expire(id) { var n = byId(id); if (n) n.expire() }
    function activate(id) {
        var n = byId(id)
        if (!n) return
        var acts = n.actions
        for (var i = 0; i < acts.length; i++) {
            if (acts[i].identifier === "default") { acts[i].invoke(); return }
        }
        n.dismiss()
    }

    // A history row's button. A non-resident notification closes on use; if
    // Quickshell didn't close it by itself, dismiss it (spec: builder to verify).
    function invokeAction(id, identifier) {
        var n = byId(id)
        if (!n) return
        var resident = n.resident
        var acts = n.actions
        for (var i = 0; i < acts.length; i++) {
            if (acts[i].identifier !== identifier) continue
            acts[i].invoke()
            if (!resident && root.byId(id)) n.dismiss()
            return
        }
    }
    function dismissGroup(app) {
        var g = root.historyGroups
        for (var i = 0; i < g.length; i++) {
            if (g[i].app !== app) continue
            var ids = g[i].ids.slice()
            for (var j = 0; j < ids.length; j++) root.dismiss(ids[j])
            return
        }
    }
    // A persisted id whose notification closed during a reload window has no
    // object to dismiss: drop it from every persisted list instead.
    function clearAll() {
        var ids = root._plain(persist.historyIds)
        for (var i = 0; i < ids.length; i++) {
            if (root.byId(ids[i])) root.dismiss(ids[i])
            else root._forget(ids[i])
        }
    }

    // A card reports hover so the shared countdown pauses for that id.
    function setHovered(id, on) {
        var h = Object.assign({}, root._hovered)
        if (on) h[id] = true; else delete h[id]
        root._hovered = h
    }

    function _timeoutFor(n) {
        return N.resolveTimeoutMs(N.urgencyName(n.urgency), N.appTimeoutMs(n.expireTimeout))
    }

    // (Re)start an id's countdown from its full resolved timeout.
    function _arm(id, ms) {
        var t = Object.assign({}, root._timeouts); t[id] = ms; root._timeouts = t
        var r = Object.assign({}, root.remaining)
        if (ms > 0) r[id] = ms; else delete r[id]
        root.remaining = r
    }

    function _pushPopup(id) {
        root.order = N.pushId(root.order, id)
        root.popupModel.insert(0, { nid: id })
    }
    function _holdTransient(id, urg, n) {
        // Held ones have no card, so they always expire (N.heldTimeoutMs).
        _arm(id, N.heldTimeoutMs(urg, _timeoutFor(n)))
        var h = Object.assign({}, root._transientHeld); h[id] = true; root._transientHeld = h
    }

    function _onNotification(n) {
        n.tracked = true
        var id = n.id
        // Re-emitted on a reload generation switch (keepOnReload): same object.
        if (root._byId[id] !== undefined) return

        var m = Object.assign({}, root._byId)
        m[id] = n
        root._byId = m
        var urg = N.urgencyName(n.urgency)
        var transient = n.transient === true
        // Known = re-emitted after a hot reload: restore it, never collapse it.
        var known = root._plain(persist.historyIds).indexOf(id) !== -1
        var pops = N.popGate(urg, root.dnd, root.historyOpen, transient)
        var plan = N.arrivalPlan(known, root._isRetired(id), pops, transient)
        var key = _keyOf(n)
        var old = known ? -1 : N.findDuplicate(root._keys, key, id)
        _setKey(id, key)
        if (old !== -1) {
            // Takeover (#65). All state moves to the new id BEFORE the old
            // copy is expired: its `closed` may fire synchronously, and its
            // _forget only touches entries still keyed by `old`.
            var collapse = N.planCollapse(root._isRetired(old), pops)
            var c = Object.assign({}, root.count); c[id] = N.foldCount(root.count[old]); root.count = c
            if (collapse.pop) {
                _arm(id, _timeoutFor(n))
                root.order = N.pushId(N.removeId(root.order, old), id)
                // Re-point the old card's row at the new id (and move it to
                // the top) instead of remove + insert (#70): the card survives,
                // so the bump is a counter tick + countdown refill, not a
                // destroy/fade-in flicker.
                var nids = []
                for (var i = 0; i < root.popupModel.count; i++) nids.push(root.popupModel.get(i).nid)
                N.takeoverOps(nids, old, id).forEach(function (o) {
                    if (o.op === "set") root.popupModel.setProperty(o.index, "nid", o.nid)
                    else if (o.op === "move") root.popupModel.move(o.from, o.to, 1)
                    else root.popupModel.insert(o.index, { nid: o.nid })
                })
                // Same card, same MouseArea: if it's hovered, keep the new id
                // paused too. Its exit will clear the flag under the new id
                // (the card's notifId is already the new one), so no freeze.
                if (root._hovered[old]) root.setHovered(id, true)
            } else if (transient) {
                // A held transient keeps its timer: it never enters the history.
                _holdTransient(id, urg, n)
            } else {
                root._retire(id)
            }
            if (collapse.unretireOld) root._unretire(old)
        } else if (plan.state === "popup") {
            _arm(id, _timeoutFor(n))
            _pushPopup(id)
        } else if (plan.state === "retired") {
            root._retire(id)
        } else {
            _holdTransient(id, urg, n)
        }
        if (plan.record) root._bump(id)
        if (plan.unseen) root._markUnseen(id)
        // Takeover: once the new id is in the history, before the old copy
        // closes (a view's cleanup on the old id's removal then sees the new).
        if (old !== -1) root.takenOver(old, id)
        // Quickshell never re-emits `notification` for a replaces_id: it updates
        // this object in place. Any changed field restarts the countdown (an OSD
        // that only changes a hint value must not expire mid-adjustment).
        var refresh = function () { root._refresh(n) }
        n.summaryChanged.connect(root, refresh)
        n.bodyChanged.connect(root, refresh)
        n.hintsChanged.connect(root, refresh)
        n.urgencyChanged.connect(root, refresh)
        n.expireTimeoutChanged.connect(root, refresh)
        n.appIconChanged.connect(root, refresh)
        n.imageChanged.connect(root, refresh)
        n.actionsChanged.connect(root, refresh)
        n.closed.connect(root, function () { root._forget(id) })
        if (old !== -1) { var o = root.byId(old); if (o) o.expire() }
        // Last: an eviction closes notifications (possibly this one, if every
        // other entry is protected), and `closed` must already be connected.
        if (plan.record) root._enforceCap()
    }

    // An in-place update (replaces_id) is news: a history-only entry re-pops
    // if the gate allows, and either way it moves to the top, unseen again.
    function _refresh(n) {
        var id = n.id
        if (root._byId[id] === undefined) return
        _setKey(id, _keyOf(n))   // an in-place update is not a repeat: no collapse
        var urg = N.urgencyName(n.urgency)
        var transient = n.transient === true
        var ms = _timeoutFor(n)
        var retired = root._isRetired(id)
        var held = root._transientHeld[id] === true
        // A held one is transient by definition (it was held as such), so
        // the panel doesn't gate it: same rule as a transient arrival.
        var act = N.refreshAction(retired, held,
                                  N.popGate(urg, root.dnd, root.historyOpen, held || transient))
        if (act === "promote") {
            if (retired) {
                root._unretire(id)
            } else {
                var th = Object.assign({}, root._transientHeld); delete th[id]; root._transientHeld = th
            }
            _arm(id, ms)
            _pushPopup(id)
        } else if (act === "rearmHeld") {
            _arm(id, N.heldTimeoutMs(urg, ms))
        } else if (act === "rearm") {
            _arm(id, ms)   // a popup: restart its countdown
        }
        // "stay": history-only, no timer.
        if (!transient) {
            root._bump(id)
            root._markUnseen(id)
        }
        root.replaced(id)
    }

    function _forget(id) {
        root.order = N.removeId(root.order, id)
        for (var i = 0; i < root.popupModel.count; i++) {
            if (root.popupModel.get(i).nid === id) { root.popupModel.remove(i); break }
        }
        var m = Object.assign({}, root._byId); delete m[id]; root._byId = m
        var t = Object.assign({}, root._timeouts); delete t[id]; root._timeouts = t
        var r = Object.assign({}, root.remaining); delete r[id]; root.remaining = r
        var k = Object.assign({}, root._keys); delete k[id]; root._keys = k
        var c = Object.assign({}, root.count); delete c[id]; root.count = c
        var h = N.dropEntry(root._plain(persist.historyIds), root._plain(persist.historyTimes), id)
        persist.historyIds = h.ids
        persist.historyTimes = h.times
        persist.unseenIds = N.removeId(root._plain(persist.unseenIds), id)
        root._unretire(id)
        var th = Object.assign({}, root._transientHeld); delete th[id]; root._transientHeld = th
        root.setHovered(id, false)
    }

    // One shared ticker over the visible, non-hovered cards and the held
    // transient ones (N.tick). Timeout retires a card (N.timeoutOutcome).
    Timer {
        id: ticker
        interval: 100
        repeat: true
        running: Object.keys(root.remaining).length > 0
        onTriggered: {
            var res = N.tick(root.remaining,
                N.tickingIds(root.order, Config.notifications.maxVisible, root._transientHeld),
                root._hovered, interval)
            root.remaining = res.remaining
            var retired = false
            for (var i = 0; i < res.expired.length; i++) {
                var id = res.expired[i]
                var n = root.byId(id)
                if (!n) continue
                if (N.timeoutOutcome(n.transient === true) === "expire") root.expire(id)
                else { root._retire(id); retired = true }
            }
            // A burst can exceed the cap while its queued popups are all
            // protected; re-check once they retire (after the loop: evictions
            // close notifications and mutate `order`).
            if (retired) root._enforceCap()
        }
    }

    // The listener. Never torn down while enabled (see header).
    Loader {
        id: serverLoader
        active: Config.notifications.enabled
        sourceComponent: Component {
            NotificationServer {
                keepOnReload: true
                bodySupported: true
                bodyMarkupSupported: true
                actionsSupported: true
                imageSupported: true
                // Notifications stay open in the history until acted on (#4).
                persistenceSupported: true
                inlineReplySupported: false
                onNotification: n => root._onNotification(n)
            }
        }
        onLoaded: probe.running = true
    }

    // ---- reclaim: probe the name owner, decide via N.reclaimAction
    Process {
        id: probe
        command: ["busctl", "--user", "--auto-start=no", "status", "org.freedesktop.Notifications"]
        stdout: StdioCollector { onStreamFinished: root._onProbe(this.text) }
    }

    Timer {
        id: retry
        interval: Config.notifications.reclaimIntervalMs
        onTriggered: probe.running = true
    }

    // While another daemon owns the name, re-check now and then: if it exits,
    // Quickshell re-registers the name and quill becomes the daemon again.
    Timer {
        interval: 30000
        repeat: true
        running: root._gaveUp
        onTriggered: probe.running = true
    }

    function _onProbe(out) {
        var owner = N.ownerFromBusctl(out)
        var act = N.reclaimAction(owner, root._attempts, Config.notifications.reclaimMaxAttempts)
        if (act === "retry") {
            root._attempts++
            retry.restart()
        } else if (act === "done") {
            console.info("notifications: quill owns org.freedesktop.Notifications")
            root._gaveUp = false
        } else if (act === "unknown") {
            // No owner seen (busctl missing, or our process under another
            // name): assume quill's server holds the name; don't hide DND.
            console.info("notifications: could not determine the org.freedesktop.Notifications owner")
        } else if (!root._gaveUp) {
            root._gaveUp = true
            console.warn("notifications: another daemon owns org.freedesktop.Notifications ("
                         + owner + "); quill is not taking over")
        }
    }
}
