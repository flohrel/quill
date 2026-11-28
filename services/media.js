.pragma library

// Pure media logic (#24) behind MediaService, the media pill and its popup.
//
// "Current" player = the one you'd say is playing now:
//   1. the playing player that most recently *started* playing;
//   2. else the one that stopped playing last (shown paused, resumable);
//   3. else the first-seen player.
// Browsers bounce isPlaying (true → false → true) on track changes, so a
// resume only counts as a new start after `debounceMs` of not playing —
// otherwise a tab's next video would steal the pill from the music.
// Players already playing when quill starts carry no transition: those seen
// within STARTUP_GRACE_MS are seeded below every real start (first-seen
// wins); a player that appears already playing later counts as a start.

var STARTUP_GRACE_MS = 1500
var PROXY = "org.mpris.MediaPlayer2.playerctld"

function isProxy(dbusName) {
    return dbusName === PROXY || (typeof dbusName === "string" && dbusName.indexOf(PROXY + ".") === 0)
}

// Mutated in place by observe(); never reassign the object a view binds to.
// players[key] = { order, startSeq, playing, stoppedAt }
function newState(now) { return { bornAt: now, seq: 0, starts: 0, players: {} } }

// records: [{ key, playing }] for every live (non-proxy) player.
function observe(state, records, now, debounceMs) {
    var live = {}
    for (var i = 0; i < records.length; i++) {
        var r = records[i]
        live[r.key] = true
        var p = state.players[r.key]
        if (!p) {
            var start = -1
            if (r.playing) start = (now - state.bornAt <= STARTUP_GRACE_MS) ? 0 : ++state.starts
            state.players[r.key] = { order: state.seq++, startSeq: start, playing: r.playing, stoppedAt: 0 }
            continue
        }
        if (r.playing && !p.playing) {
            if (p.startSeq < 0 || now - p.stoppedAt >= debounceMs) p.startSeq = ++state.starts
        } else if (!r.playing && p.playing) {
            p.stoppedAt = now
        }
        p.playing = r.playing
    }
    for (var k in state.players) if (!live[k]) delete state.players[k]
}

function _known(state, records) {
    return records.filter(function (r) { return r.key in state.players })
}

function orderedKeys(state, records) {
    return _known(state, records)
        .map(function (r) { return r.key })
        .sort(function (a, b) { return state.players[a].order - state.players[b].order })
}

// Best key by `score` (higher wins), ties to the lower first-seen order.
function _best(state, keys, score) {
    var best = "", bs = 0, bo = 0
    keys.forEach(function (k) {
        var p = state.players[k], s = score(p)
        if (best === "" || s > bs || (s === bs && p.order < bo)) { best = k; bs = s; bo = p.order }
    })
    return best
}

function currentKey(state, records) {
    var known = _known(state, records)
    var playing = known.filter(function (r) { return r.playing }).map(function (r) { return r.key })
    if (playing.length) return _best(state, playing, function (p) { return p.startSeq })
    var all = known.map(function (r) { return r.key })
    var stopped = all.filter(function (k) { return state.players[k].stoppedAt > 0 })
    if (stopped.length) return _best(state, stopped, function (p) { return p.stoppedAt })
    return _best(state, all, function () { return 0 })
}

// The popup's expanded row: the user's pick while it's still live, else current.
function expandedKey(userKey, currentKey, liveKeys) {
    return (userKey !== "" && liveKeys.indexOf(userKey) !== -1) ? userKey : currentKey
}

function displayTitle(title, identity) {
    var t = (title || "").trim()
    if (t !== "") return t
    var id = (identity || "").trim()
    return id !== "" ? id : "Unknown"
}

function hasLength(length) { return isFinite(length) && length > 0 }

function _pad2(n) { return (n < 10 ? "0" : "") + n }

function formatTime(seconds) {
    if (!isFinite(seconds) || seconds < 0) seconds = 0
    var s = Math.floor(seconds), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60)
    return h > 0 ? h + ":" + _pad2(m) + ":" + _pad2(s % 60) : m + ":" + _pad2(s % 60)
}

function elapsedLabel(position, length) {
    return hasLength(length) ? formatTime(Math.min(position, length)) : "LIVE"
}

function remainingLabel(position, length) {
    return hasLength(length) ? "−" + formatTime(Math.max(0, length - position)) : ""
}

function seekFraction(position, length) {
    if (!hasLength(length) || !isFinite(position)) return 0
    return Math.max(0, Math.min(1, position / length))
}

// 0 = no room: the pill hides rather than overlap its neighbours.
function pillWidth(room, maxWidth, minWidth) {
    return room < minWidth ? 0 : Math.min(room, maxWidth)
}
