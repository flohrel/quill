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
            if (m) push("header", m[1])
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
                var close = text.indexOf("}", i + 3)
                out += String.fromCodePoint(parseInt(text.slice(i + 3, close), 16))
                i = close + 1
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

function resolvePath(fromFile, path) {
    if (path[0] === "/") return path
    var dir = dirname(fromFile)
    return (dir === "/" ? "" : dir) + "/" + path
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
    load(rootPath)
    if (stats) stats.errors = errors
    return out
}
