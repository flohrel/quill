pragma Singleton
import Quickshell
import QtQuick
import Quickshell.Services.Mpris
import qs.config   // qmllint disable import
import "media.js" as Md

// Every MPRIS player for the media pill and its popup (#24). The only
// importer of Quickshell.Services.Mpris: views bind to `players` /
// `current` and call the guarded actions below. Which player is "current"
// and the row order are decided in pure services/media.js.
Singleton {
    id: root

    // Mutated in place by Md.observe — never reassign (binding loop).
    readonly property var _state: Md.newState(Date.now())
    property int _rev: 0

    readonly property var _live: Mpris.players.values.filter(p => !Md.isProxy(p.dbusName))
    readonly property var _records: _live.map(p => ({ key: p.dbusName, playing: p.isPlaying }))

    function _observe() {
        // Built here, not read from the `_records` binding: a handler can run
        // before that binding re-evaluates, and a stale `playing` would miss
        // a start.
        const records = _live.map(p => ({ key: p.dbusName, playing: p.isPlaying }))
        Md.observe(_state, records, Date.now(), Config.media.restartDebounceMs)
        _rev++
    }
    on_LiveChanged: _observe()
    Component.onCompleted: _observe()

    // One watcher per player: a start or pause re-runs the current rule.
    Instantiator {
        model: Mpris.players
        delegate: Connections {
            required property var modelData
            target: modelData
            function onIsPlayingChanged() { root._observe() }
        }
    }

    function _byKey(k) { return root._live.find(p => p.dbusName === k) || null }

    // First-seen order, proxies removed.
    readonly property var players: {
        void root._rev
        return Md.orderedKeys(root._state, root._records).map(k => root._byKey(k)).filter(p => p !== null)
    }
    readonly property var current: {
        void root._rev
        return root._byKey(Md.currentKey(root._state, root._records))
    }
    readonly property bool hasPlayer: current !== null

    function key(p) { return p ? p.dbusName : "" }
    function title(p) { return p ? Md.displayTitle(p.trackTitle, p.identity) : "" }

    function playPause(p) { if (p && p.canTogglePlaying) p.togglePlaying() }
    function next(p)      { if (p && p.canGoNext) p.next() }
    function previous(p)  { if (p && p.canGoPrevious) p.previous() }
    function seekTo(p, seconds) { if (p && p.canSeek) p.position = seconds }
}
