.pragma library

// Keybind cheatsheet (#15): read niri's `binds { … }` blocks and turn them
// into grouped, labelled rows. Pure JS so tests/tst_keybinds.qml runs it
// without Quickshell. Only the KDL needed for binds is understood; a bind
// the reader can't make sense of is skipped, never fatal.

// --- Tokenizer --------------------------------------------------------------

var HEADER_RE = /^\/\/\s*=+\s*(.+?)\s*=+\s*$/
var BARE_STOP = " \t\r\n{}();=\"\\"

function tokenize(text) {
    var toks = []
    var i = 0, n = text.length
    function push(t, v) { toks.push({ t: t, v: v }) }
    while (i < n) {
        var c = text[i]
        if (c === " " || c === "\t" || c === "\r" || c === "﻿") { i++; continue }
        if (c === "\n") { push("nl"); i++; continue }
        if (c === "\\") {                         // line continuation
            i++
            while (i < n && text[i] !== "\n") i++
            i++
            continue
        }
        if (c === "/" && text[i + 1] === "/") {
            var end = text.indexOf("\n", i)
            if (end < 0) end = n
            var m = HEADER_RE.exec(text.slice(i, end).replace(/\s+$/, ""))
            if (m && /[^=\s]/.test(m[1])) push("header", m[1])   // "// =====" rules aren't headers
            i = end
            continue
        }
        if (c === "/" && text[i + 1] === "*") {
            var depth = 1
            i += 2
            while (i < n && depth > 0) {
                if (text[i] === "/" && text[i + 1] === "*") { depth++; i += 2 }
                else if (text[i] === "*" && text[i + 1] === "/") { depth--; i += 2 }
                else i++
            }
            continue
        }
        if (c === "/" && text[i + 1] === "-") { push("slashdash"); i += 2; continue }
        if (c === "{") { push("lbrace"); i++; continue }
        if (c === "}") { push("rbrace"); i++; continue }
        if (c === ";") { push("semi"); i++; continue }
        if (c === "=") { push("eq"); i++; continue }
        if (c === "\"") {
            var s = readString(text, i + 1)
            push("string", s.value)
            i = s.next
            continue
        }
        // Raw strings: r"…", r#"…"#, #"…"# (any number of #).
        var rm = /^r?(#*)"/.exec(text.slice(i, i + 64))
        if (rm && (rm[0][0] === "r" || rm[1].length > 0)) {
            var close = "\"" + rm[1]
            var start = i + rm[0].length
            var stop = text.indexOf(close, start)
            if (stop < 0) stop = n
            push("string", text.slice(start, stop))
            i = stop + close.length
            continue
        }
        var j = i
        while (j < n && BARE_STOP.indexOf(text[j]) < 0) j++
        if (j === i) j = i + 1                    // lone '(' or ')': consume
        var word = text.slice(i, j)
        if (word === "null" || word === "#null") push("null", null)
        else if (word === "true" || word === "#true") push("bool", true)
        else if (word === "false" || word === "#false") push("bool", false)
        else push("ident", word)
        i = j
    }
    return toks
}

var ESCAPES = { "n": "\n", "t": "\t", "r": "\r", "\"": "\"", "\\": "\\", "/": "/", "b": "\b", "f": "\f" }

function readString(text, i) {
    var out = ""
    var n = text.length
    while (i < n && text[i] !== "\"") {
        if (text[i] === "\\" && i + 1 < n) {
            var e = text[i + 1]
            if (e === "u" && text[i + 2] === "{") {
                // \u{hex}; malformed (bad hex, out of range, unclosed) → dropped
                var m = /^\\u\{([0-9a-fA-F]{1,6})\}/.exec(text.slice(i, i + 10))
                var cp = m ? parseInt(m[1], 16) : -1
                if (cp >= 0 && cp <= 0x10FFFF) out += String.fromCodePoint(cp)
                i += m ? m[0].length : 2
                continue
            }
            out += (e in ESCAPES) ? ESCAPES[e] : e
            i += 2
            continue
        }
        out += text[i]
        i++
    }
    return { value: out, next: i + 1 }
}

// --- Node reader ------------------------------------------------------------

function isValue(tok) {
    return tok && (tok.t === "string" || tok.t === "ident" || tok.t === "null" || tok.t === "bool")
}

// Skip one node (with its children) starting at i. Returns the index after
// it; stops before a `}` that closes the parent. `.eof` is set when the
// input ended inside an unclosed block.
function skipNode(toks, i) {
    var depth = 0
    while (i < toks.length) {
        var t = toks[i].t
        if (t === "lbrace") depth++
        else if (t === "rbrace") {
            if (depth === 0) return { next: i, eof: false }
            depth--
            if (depth === 0) return { next: i + 1, eof: false }
        } else if ((t === "nl" || t === "semi") && depth === 0) {
            return { next: i + 1, eof: false }
        }
        i++
    }
    return { next: i, eof: depth > 0 }
}

// Read the action block `{ action args…; }` starting at the `{` at i.
// Returns { next, action, args, eof } (action "" when none was found).
function readActionBlock(toks, i) {
    var action = "", args = []
    i++                                           // past `{`
    while (i < toks.length) {
        var tok = toks[i]
        if (tok.t === "rbrace") return { next: i + 1, action: action, args: args, eof: false }
        if (tok.t === "nl" || tok.t === "semi" || tok.t === "header") { i++; continue }
        if (tok.t === "slashdash") {
            var sk = skipNode(toks, i + 1)
            if (sk.eof) return { eof: true }
            i = sk.next
            continue
        }
        if (action === "" && tok.t === "ident") {
            action = tok.v
            i++
            while (i < toks.length) {
                var a = toks[i]
                if (a.t === "slashdash") { i += 2; continue }
                if (a.t === "ident" && toks[i + 1] && toks[i + 1].t === "eq") { i += 3; continue }
                if (!isValue(a)) break
                args.push(a.t === "string" || a.t === "ident" ? a.v : String(a.v))
                i++
            }
            if (i < toks.length && toks[i].t === "lbrace") {
                var inner = skipNode(toks, i)
                if (inner.eof) return { eof: true }
                i = inner.next
            }
            continue
        }
        var other = skipNode(toks, i)             // further actions: ignore
        if (other.eof) return { eof: true }
        i = other.next
    }
    return { eof: true }
}

// Read one bind node at i. Returns { next, entry|null, error, eof }.
function readBind(toks, i) {
    var start = i
    var key = toks[i].t === "ident" || toks[i].t === "string" ? toks[i].v : null
    var title
    i++
    function fail() {
        var sk = skipNode(toks, start)
        return { next: sk.next, entry: null, error: true, eof: sk.eof }
    }
    if (key === null) return fail()
    while (i < toks.length && toks[i].t !== "lbrace") {
        var tok = toks[i]
        if (tok.t === "ident" && toks[i + 1] && toks[i + 1].t === "eq" && isValue(toks[i + 2])) {
            if (tok.v === "hotkey-overlay-title")
                title = toks[i + 2].t === "null" ? null : String(toks[i + 2].v)
            i += 3
            continue
        }
        return fail()
    }
    if (i >= toks.length) return { next: i, entry: null, error: true, eof: true }
    var blk = readActionBlock(toks, i)
    if (blk.eof) return { next: toks.length, entry: null, error: false, eof: true }
    if (blk.action === "") return { next: blk.next, entry: null, error: true, eof: false }
    return {
        next: blk.next, error: false, eof: false,
        entry: { kind: "bind", key: key, title: title, action: blk.action, args: blk.args }
    }
}

// Parse one niri config file. Entries come in file order: binds, section
// headers inside `binds` (`// ===== Name =====` → group), and top-level
// `include` lines.
function parseFile(text) {
    var toks = tokenize(text || "")
    var entries = []
    var errors = 0
    var i = 0
    while (i < toks.length) {
        var tok = toks[i]
        if (tok.t === "nl" || tok.t === "semi" || tok.t === "header") { i++; continue }
        if (tok.t === "rbrace") { i++; continue }  // stray `}`: ignore
        if (tok.t === "slashdash") {
            var sd = skipNode(toks, i + 1)
            if (sd.eof) break
            i = sd.next
            continue
        }
        if (tok.t === "ident" && tok.v === "include") {
            var path = null, optional = false
            i++
            while (i < toks.length && toks[i].t !== "nl" && toks[i].t !== "semi") {
                if (toks[i].t === "ident" && toks[i + 1] && toks[i + 1].t === "eq") {
                    if (toks[i].v === "optional") optional = toks[i + 2] && toks[i + 2].v === true
                    i += 3
                    continue
                }
                if (toks[i].t === "string") path = toks[i].v
                i++
            }
            if (path !== null) entries.push({ kind: "include", path: path, optional: optional })
            continue
        }
        if (tok.t === "ident" && tok.v === "binds") {
            while (i < toks.length && toks[i].t !== "lbrace") i++
            i++
            var closed = false
            while (i < toks.length) {
                var b = toks[i]
                if (b.t === "rbrace") { i++; closed = true; break }
                if (b.t === "nl" || b.t === "semi") { i++; continue }
                if (b.t === "header") { entries.push({ kind: "group", name: b.v }); i++; continue }
                if (b.t === "slashdash") {
                    var skip = skipNode(toks, i + 1)
                    if (skip.eof) { i = toks.length; break }
                    i = skip.next
                    continue
                }
                var r = readBind(toks, i)
                if (r.eof) { i = toks.length; break }
                if (r.error) errors++
                if (r.entry) entries.push(r.entry)
                i = r.next
            }
            if (!closed) break
            continue
        }
        var other = skipNode(toks, i)
        if (other.eof) break
        i = other.next
    }
    return { entries: entries, errors: errors }
}

// --- Config location and includes -------------------------------------------

function configPath(env) {
    if (env.NIRI_CONFIG) return env.NIRI_CONFIG
    if (env.XDG_CONFIG_HOME) return env.XDG_CONFIG_HOME + "/niri/config.kdl"
    return env.HOME + "/.config/niri/config.kdl"
}

function dirname(path) {
    var k = path.lastIndexOf("/")
    return k <= 0 ? (k === 0 ? "/" : ".") : path.slice(0, k)
}

// Collapse "", "." and ".." segments so every spelling of a file maps to
// one key in the include cycle guard.
function normalizePath(path) {
    var out = []
    path.split("/").forEach(function (seg) {
        if (seg === "" || seg === ".") return
        if (seg === "..") out.pop()
        else out.push(seg)
    })
    return "/" + out.join("/")
}

function resolvePath(fromFile, path) {
    if (path[0] === "/") return normalizePath(path)
    return normalizePath(dirname(fromFile) + "/" + path)
}

// Read the config at rootPath and every file it includes, splicing each
// included file's entries where its `include` line was. readFile(path)
// returns the file's text ("" when missing). Each file starts with a
// {kind:"group", name:""} marker (no header yet); after an include, the
// including file's current group resumes. `errors` sums parse errors.
function loadEntries(rootPath, readFile, stats) {
    var seen = {}
    var out = []
    var errors = 0
    function load(path) {
        if (seen[path]) return
        seen[path] = true
        var parsed = parseFile(readFile(path) || "")
        errors += parsed.errors
        var current = ""
        out.push({ kind: "group", name: "" })
        for (var k = 0; k < parsed.entries.length; k++) {
            var e = parsed.entries[k]
            if (e.kind === "include") {
                load(resolvePath(path, e.path))
                out.push({ kind: "group", name: current })
                continue
            }
            if (e.kind === "group") current = e.name
            out.push(e)
        }
    }
    load(normalizePath(rootPath))
    if (stats) stats.errors = errors
    return out
}

// --- Rows: keys, labels, groups ----------------------------------------------

var MOD_NAMES = { Mod: "Super", Super: "Super", Win: "Super", Ctrl: "Ctrl", Control: "Ctrl",
                  Alt: "Alt", Shift: "Shift", ISO_Level3_Shift: "ISO_Level3_Shift",
                  ISO_Level5_Shift: "ISO_Level5_Shift" }
var MOD_RANK = { Super: 0, Ctrl: 1, Alt: 2, Shift: 3 }

var KEY_NAMES = {
    Escape: "Esc", Print: "PrtSc", grave: "`", Comma: ",", Period: ".", Minus: "-", Equal: "=",
    Slash: "/", Return: "Enter", space: "Space", Space: "Space",
    XF86AudioRaiseVolume: "Vol +", XF86AudioLowerVolume: "Vol −", XF86AudioMute: "Mute",
    XF86AudioMicMute: "Mic mute", XF86MonBrightnessUp: "Bright +", XF86MonBrightnessDown: "Bright −",
    XF86WLAN: "WLAN", XF86AudioPlay: "Play", XF86AudioNext: "Next", XF86AudioPrev: "Prev"
}

var KEY_LABELS = {
    XF86AudioRaiseVolume: "Volume up", XF86AudioLowerVolume: "Volume down", XF86AudioMute: "Mute output",
    XF86AudioMicMute: "Mute microphone", XF86MonBrightnessUp: "Brightness up",
    XF86MonBrightnessDown: "Brightness down", XF86WLAN: "Airplane mode",
    XF86AudioPlay: "Play / pause", XF86AudioNext: "Next track", XF86AudioPrev: "Previous track"
}

function keyPart(key) {
    var parts = key.split("+")
    return parts[parts.length - 1]
}

// "Shift+Ctrl+Mod+t" → ["Super", "Ctrl", "Shift", "T"]
function formatKeys(key) {
    var parts = key.split("+")
    var last = parts.pop()
    var mods = parts.map(function (p) { return MOD_NAMES[p] || p })
    mods.sort(function (a, b) {
        var ra = a in MOD_RANK ? MOD_RANK[a] : 4
        var rb = b in MOD_RANK ? MOD_RANK[b] : 4
        return ra - rb
    })
    var name = KEY_NAMES[last] || (last.length === 1 ? last.toUpperCase() : last)
    return mods.concat([name])
}

function labelFor(bind) {
    if (typeof bind.title === "string") return bind.title
    var k = keyPart(bind.key)
    if (KEY_LABELS[k]) return KEY_LABELS[k]
    if (bind.action === "spawn") return bind.args.join(" ")
    var words = bind.action.replace(/-/g, " ")
    var text = words.charAt(0).toUpperCase() + words.slice(1)
    return bind.args.length ? text + " " + bind.args.join(" ") : text
}

// Collapse runs (≥ 3) of adjacent rows with the same modifiers on
// consecutive digit keys into one "1–9" row. A row only joins a run when its
// label ends in its own key's digit ("Focus workspace 4" on Mod+4): that is
// what says the binds are one action counted by the key, so binds that do
// different things on digit keys stay separate.
function collapseDigits(rows) {
    var out = []
    var i = 0
    function digitOf(row) {
        var last = row.keys[row.keys.length - 1]
        if (!/^[1-9]$/.test(last)) return -1
        var m = /(\d+)$/.exec(row.label)
        return m && Number(m[1]) === Number(last) ? Number(last) : -1
    }
    function modsOf(row) { return row.keys.slice(0, -1).join("+") }
    while (i < rows.length) {
        var d = digitOf(rows[i])
        var j = i + 1
        if (d > 0) {
            while (j < rows.length && digitOf(rows[j]) === d + (j - i) && modsOf(rows[j]) === modsOf(rows[i])) j++
        }
        if (d > 0 && j - i >= 3) {
            var range = d + "–" + (d + j - i - 1)
            var first = rows[i]
            out.push({
                keys: first.keys.slice(0, -1).concat([range]),
                label: /\d+$/.test(first.label) ? first.label.replace(/\d+$/, range) : first.label
            })
            i = j
        } else {
            out.push(rows[i])
            i++
        }
    }
    return out
}

// Entries (from loadEntries) → [{ name, rows: [{ keys, label }] }].
function buildGroups(entries) {
    var flat = []
    var current = "General"
    for (var k = 0; k < entries.length; k++) {
        var e = entries[k]
        if (e.kind === "group") { current = e.name || "General"; continue }
        if (e.kind !== "bind") continue
        var keys = formatKeys(e.key)
        flat.push({ group: current, norm: keys.join("+"), bind: e, keys: keys })
    }
    // A key bound twice: the later definition wins.
    var lastIndex = {}
    flat.forEach(function (f, idx) { lastIndex[f.norm] = idx })
    var groups = []
    var byName = {}
    flat.forEach(function (f, idx) {
        if (lastIndex[f.norm] !== idx || f.bind.title === null) return
        if (!byName[f.group]) {
            byName[f.group] = { name: f.group, rows: [] }
            groups.push(byName[f.group])
        }
        byName[f.group].rows.push({ keys: f.keys, label: labelFor(f.bind) })
    })
    return groups.map(function (g) { return { name: g.name, rows: collapseDigits(g.rows) } })
}

// --- Filter and layout --------------------------------------------------------

// Case-insensitive substring over label, keys and group name; a group-name
// hit keeps the whole group; groups left empty drop out.
function filterGroups(groups, query) {
    if (!query) return groups
    var q = query.toLocaleLowerCase()
    var out = []
    groups.forEach(function (g) {
        if (g.name.toLocaleLowerCase().indexOf(q) >= 0) { out.push(g); return }
        var rows = g.rows.filter(function (r) {
            return r.label.toLocaleLowerCase().indexOf(q) >= 0
                || r.keys.join(" ").toLocaleLowerCase().indexOf(q) >= 0
        })
        if (rows.length) out.push({ name: g.name, rows: rows })
    })
    return out
}

function countRows(groups) {
    return groups.reduce(function (n, g) { return n + g.rows.length }, 0)
}

function escapeHtml(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
}

// StyledText with the first case-insensitive match of query emphasised.
function highlight(text, query, color) {
    var at = query ? text.toLocaleLowerCase().indexOf(query.toLocaleLowerCase()) : -1
    if (at < 0) return escapeHtml(text)
    var end = at + query.length
    return escapeHtml(text.slice(0, at))
        + "<font color=\"" + color + "\"><b>" + escapeHtml(text.slice(at, end)) + "</b></font>"
        + escapeHtml(text.slice(end))
}

// One printable character (a plain space counts; tabs, newlines and
// control characters don't).
function isFilterChar(text) {
    if (!text || Array.from(text).length !== 1) return false
    if (text === " ") return true
    return !/[\u0000-\u001f\u007f-\u009f]/.test(text) && !/\s/.test(text)
}

function columnCount(width) {
    return width >= 1600 ? 4 : width >= 1200 ? 3 : width >= 800 ? 2 : 1
}

// Split groups (in order) into at most n contiguous columns, minimising the
// tallest one. Height of a group = rows + 2 (heading + padding).
function balanceColumns(groups, n) {
    var k = Math.min(n, groups.length)
    if (k === 0) return []
    var h = groups.map(function (g) { return g.rows.length + 2 })
    var prefix = [0]
    h.forEach(function (x, i) { prefix.push(prefix[i] + x) })
    function sum(a, b) { return prefix[b] - prefix[a] }        // groups [a, b)
    var len = groups.length
    // best[j][i]: minimal tallest column putting the first i groups in j columns
    var best = [], cut = []
    for (var j = 0; j <= k; j++) { best.push([]); cut.push([]) }
    for (var i = 0; i <= len; i++) best[1][i] = sum(0, i)
    for (j = 2; j <= k; j++) {
        for (i = j; i <= len; i++) {
            best[j][i] = Infinity
            for (var s = j - 1; s < i; s++) {
                var cost = Math.max(best[j - 1][s], sum(s, i))
                if (cost < best[j][i]) { best[j][i] = cost; cut[j][i] = s }
            }
        }
    }
    var cols = []
    var end = len
    for (j = k; j >= 2; j--) {
        var start = cut[j][end]
        cols.unshift(groups.slice(start, end))
        end = start
    }
    cols.unshift(groups.slice(0, end))
    return cols
}
