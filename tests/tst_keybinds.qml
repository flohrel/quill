import QtQuick
import QtTest
import "../services/keybinds.js" as KB

TestCase {
    name: "keybinds"

    // --- parseFile: KDL subset for niri `binds` blocks ---

    function test_parses_simple_bind() {
        var r = KB.parseFile('binds {\n    Mod+T hotkey-overlay-title="Terminal" { spawn "foot"; }\n}\n')
        compare(r.entries.length, 1)
        compare(r.entries[0].kind, "bind"); compare(r.entries[0].key, "Mod+T")
        compare(r.entries[0].title, "Terminal"); compare(r.entries[0].action, "spawn")
        compare(r.entries[0].args, ["foot"])
    }
    function test_untitled_and_null_title() {
        var r = KB.parseFile('binds {\n Mod+F { maximize-column; }\n Mod+X hotkey-overlay-title=null { close-window; }\n}')
        compare(r.entries[0].title, undefined); compare(r.entries[1].title, null)
    }
    function test_numbers_and_other_props() {
        var r = KB.parseFile('binds { Mod+1 repeat=false cooldown-ms=150 { focus-workspace 1; } }')
        compare(r.entries[0].args, ["1"]); compare(r.entries[0].title, undefined)
    }
    function test_section_header_starts_group() {
        var r = KB.parseFile('binds {\n    // ===== Workspaces: focus (Mod) =====\n    Mod+1 { focus-workspace 1; }\n    // plain comment\n}')
        compare(r.entries[0], { kind: "group", name: "Workspaces: focus (Mod)" })
        compare(r.entries.length, 2)
    }
    // Review fix: a banner rule made only of "=" is not a header.
    function test_banner_rule_is_not_a_header() {
        var r = KB.parseFile('binds {\n// ==========================\n// Windows\n// ==========================\nMod+A { close-window; }\n}')
        compare(r.entries.length, 1)
        compare(r.entries[0].kind, "bind")
    }
    // Review fix: a malformed \u{…} escape must not throw out of the parser.
    function test_bad_unicode_escape_does_not_throw() {
        var r = KB.parseFile('binds {\n Mod+A { spawn "a\\u{zz}b"; }\n Mod+B { spawn "c\\u{110000}"; }\n Mod+C { spawn "d\\u{41"; }\n}')
        compare(r.entries.filter(x => x.kind === "bind").length, 3)
    }
    function test_header_outside_binds_ignored() {
        compare(KB.parseFile('// ===== Input =====\ninput { }\nbinds { Mod+Q { close-window; } }').entries.length, 1)
    }
    function test_comments_and_escapes() {
        var r = KB.parseFile('binds { /* a /* nested */ b */ Mod+A { spawn "sh" "-c" "echo \\"hi\\""; } // tail\n }')
        compare(r.entries[0].args, ["sh", "-c", 'echo "hi"'])
    }
    function test_raw_strings() {
        var r = KB.parseFile('binds { Mod+A { spawn "sh" "-c" r#"echo "x" }"#; }\n Mod+B { close-window; } }')
        compare(r.entries.length, 2); compare(r.entries[0].args[2], 'echo "x" }')
    }
    function test_slashdash_drops_node() {
        var r = KB.parseFile('binds {\n /-Mod+A { close-window; }\n Mod+B { close-window; }\n}')
        compare(r.entries.length, 1); compare(r.entries[0].key, "Mod+B")
    }
    function test_includes_collected() {
        var r = KB.parseFile('include "binds.kdl"\ninclude optional=true "extra.kdl"\n')
        compare(r.entries, [{ kind: "include", path: "binds.kdl", optional: false },
                            { kind: "include", path: "extra.kdl", optional: true }])
    }
    function test_bad_node_skipped() {
        var r = KB.parseFile('binds {\n Mod+A = { }\n Mod+B { close-window; }\n}')
        compare(r.entries.length, 1); compare(r.errors, 1)
    }
    function test_unbalanced_braces_keep_parsed() {
        var r = KB.parseFile('binds {\n Mod+B { close-window; }\n Mod+C { spawn "x";\n')
        compare(r.entries[0].key, "Mod+B")
    }
    function test_skips_other_sections() {
        compare(KB.parseFile('layout { gaps 8; focus-ring { width 2; } }\nbinds { Mod+Q { close-window; } }').entries.length, 1)
    }

    // --- configPath / loadEntries: config location and includes ---

    function reader(files) { return function (p) { return files[p] || "" } }
    function test_config_path_precedence() {
        compare(KB.configPath({ NIRI_CONFIG: "/x/n.kdl", XDG_CONFIG_HOME: "/c", HOME: "/h" }), "/x/n.kdl")
        compare(KB.configPath({ NIRI_CONFIG: "", XDG_CONFIG_HOME: "/c", HOME: "/h" }), "/c/niri/config.kdl")
        compare(KB.configPath({ HOME: "/h" }), "/h/.config/niri/config.kdl")
    }
    function test_include_spliced_in_order() {
        var e = KB.loadEntries("/cfg/niri/config.kdl", reader({
            "/cfg/niri/config.kdl": 'binds { Mod+A { close-window; } }\ninclude "binds.kdl"\nbinds { Mod+C { close-window; } }',
            "/cfg/niri/binds.kdl": 'binds { Mod+B { close-window; } }' }))
        compare(e.filter(x => x.kind === "bind").map(x => x.key), ["Mod+A", "Mod+B", "Mod+C"])
    }
    function test_include_relative_and_absolute() {
        var e = KB.loadEntries("/cfg/niri/config.kdl", reader({
            "/cfg/niri/config.kdl": 'include "sub/a.kdl"\ninclude "/abs/b.kdl"',
            "/cfg/niri/sub/a.kdl": 'binds { Mod+A { close-window; } }',
            "/abs/b.kdl": 'binds { Mod+B { close-window; } }' }))
        compare(e.filter(x => x.kind === "bind").length, 2)
    }
    function test_include_cycle_terminates() {
        var e = KB.loadEntries("/c/a.kdl", reader({
            "/c/a.kdl": 'include "b.kdl"\nbinds { Mod+A { close-window; } }',
            "/c/b.kdl": 'include "a.kdl"\nbinds { Mod+B { close-window; } }' }))
        compare(e.filter(x => x.kind === "bind").length, 2)
    }
    function test_missing_config_is_empty() {
        compare(KB.loadEntries("/nope/config.kdl", reader({})).filter(x => x.kind === "bind").length, 0)
    }
    function test_no_include_entries_in_output() {
        var e = KB.loadEntries("/c/a.kdl", reader({ "/c/a.kdl": 'include optional=true "gone.kdl"' }))
        compare(e.filter(x => x.kind === "include").length, 0)
    }
    function test_file_start_marker_and_parent_group_resumes() {
        var e = KB.loadEntries("/c/a.kdl", reader({
            "/c/a.kdl": 'binds {\n// ===== Top =====\nMod+A { close-window; }\n}\ninclude "b.kdl"\nbinds { Mod+C { close-window; } }',
            "/c/b.kdl": 'binds { Mod+B { close-window; } }' }))
        compare(e.map(x => x.kind === "group" ? "#" + x.name : x.key),
                ["#", "#Top", "Mod+A", "#", "Mod+B", "#Top", "Mod+C"])
    }
    // Review fix: "./" and "../" spellings of an already-read file must hit
    // the cycle guard (paths are normalised).
    function test_include_cycle_with_dot_paths_terminates() {
        var reads = 0
        function guarded(files) {
            return function (p) { reads++; if (reads > 20) throw new Error("runaway: " + p); return files[p] || "" }
        }
        var e = KB.loadEntries("/c/a.kdl", guarded({ "/c/a.kdl": 'include "./a.kdl"\nbinds { Mod+A { close-window; } }' }))
        compare(reads, 1)
        compare(e.filter(x => x.kind === "bind").length, 1)
        reads = 0
        e = KB.loadEntries("/c/niri/a.kdl", guarded({
            "/c/niri/a.kdl": 'include "../niri/b.kdl"\nbinds { Mod+A { close-window; } }',
            "/c/niri/b.kdl": 'include "a.kdl"\nbinds { Mod+B { close-window; } }' }))
        compare(reads, 2)
        compare(e.filter(x => x.kind === "bind").length, 2)
    }
    function test_load_entries_counts_errors() {
        var stats = {}
        KB.loadEntries("/c/a.kdl", reader({ "/c/a.kdl": 'binds {\n Mod+A = { }\n Mod+B { close-window; }\n}' }), stats)
        compare(stats.errors, 1)
    }

    // --- formatKeys / labelFor / buildGroups ---

    function bind(key, title, action, args) { return { kind: "bind", key: key, title: title, action: action || "close-window", args: args || [] } }
    function test_format_keys() {
        compare(KB.formatKeys("Mod+Shift+Escape"), ["Super", "Shift", "Esc"])
        compare(KB.formatKeys("Shift+Ctrl+Mod+t"), ["Super", "Ctrl", "Shift", "T"])
        compare(KB.formatKeys("Mod+grave"), ["Super", "`"])
        compare(KB.formatKeys("XF86AudioRaiseVolume"), ["Vol +"])
        compare(KB.formatKeys("Mod+F13"), ["Super", "F13"])
    }
    function test_labels() {
        compare(KB.labelFor(bind("Mod+T", "Terminal", "spawn", ["foot"])), "Terminal")
        compare(KB.labelFor(bind("Mod+Shift+T", undefined, "toggle-window-floating")), "Toggle window floating")
        compare(KB.labelFor(bind("Mod+2", undefined, "focus-workspace", ["2"])), "Focus workspace 2")
        compare(KB.labelFor(bind("XF86AudioMute", undefined, "spawn", ["wpctl", "set-mute"])), "Mute output")
        compare(KB.labelFor(bind("Mod+E", undefined, "spawn", ["thunar", "--x"])), "thunar --x")
    }
    function test_groups_general_and_hidden() {
        var g = KB.buildGroups([{ kind: "group", name: "" }, bind("Mod+A", "A"),
                                { kind: "group", name: "Apps" }, bind("Mod+B", null), bind("Mod+C", "C"),
                                { kind: "group", name: "Empty" }])
        compare(g.map(x => x.name), ["General", "Apps"])
        compare(g[1].rows.map(r => r.label), ["C"])
    }
    function test_duplicate_key_later_wins() {
        var g = KB.buildGroups([{ kind: "group", name: "One" }, bind("Mod+Q", "Old"),
                                { kind: "group", name: "Two" }, bind("Super+q", "New")])
        compare(g.map(x => x.name), ["Two"]); compare(g[0].rows[0].label, "New")
    }
    function test_same_named_groups_merge() {
        var g = KB.buildGroups([{ kind: "group", name: "" }, bind("Mod+A", "A"),
                                { kind: "group", name: "Apps" }, bind("Mod+B", "B"),
                                { kind: "group", name: "" }, bind("Mod+C", "C")])
        compare(g.map(x => x.name), ["General", "Apps"])
        compare(g[0].rows.map(r => r.label), ["A", "C"])
    }
    function test_digit_run_collapses() {
        var e = [{ kind: "group", name: "Ws" }]
        for (var i = 1; i <= 9; i++) e.push(bind("Mod+" + i, undefined, "focus-workspace", [String(i)]))
        e.push(bind("Mod+Ctrl+J", "Workspace down"))
        var rows = KB.buildGroups(e)[0].rows
        compare(rows.length, 2)
        compare(rows[0].keys, ["Super", "1–9"]); compare(rows[0].label, "Focus workspace 1–9")
    }
    function test_digit_run_mixed_actions_uses_first_label() {
        var e = [{ kind: "group", name: "Ws" }, bind("Mod+1", undefined, "focus-workspace", ["1"]),
                 bind("Mod+2", undefined, "focus-workspace", ["2"]), bind("Mod+3", undefined, "spawn", ["ws-nav", "focus", "3"])]
        var rows = KB.buildGroups(e)[0].rows
        compare(rows.length, 1); compare(rows[0].label, "Focus workspace 1–3")
    }
    // Review fix: digit keys doing different things must not merge — a run
    // only collapses when every label ends in its own key's digit.
    function test_digit_run_needs_label_digit_to_match_key() {
        var e = [{ kind: "group", name: "Sizes" },
                 bind("Mod+Ctrl+1", undefined, "set-column-width", ["33%"]),
                 bind("Mod+Ctrl+2", undefined, "set-column-width", ["50%"]),
                 bind("Mod+Ctrl+3", undefined, "set-column-width", ["67%"])]
        compare(KB.buildGroups(e)[0].rows.length, 3)
    }
    function test_digit_run_breaks_where_label_digit_differs() {
        var e = [{ kind: "group", name: "Ws" },
                 bind("Mod+1", "Workspace 1"), bind("Mod+2", "Workspace 2"), bind("Mod+3", "Workspace 3"),
                 bind("Mod+4", "Music"), bind("Mod+5", "Mail")]
        compare(KB.buildGroups(e)[0].rows.map(r => r.label), ["Workspace 1–3", "Music", "Mail"])
    }
    function test_short_run_not_collapsed() {
        var e = [{ kind: "group", name: "Ws" }, bind("Mod+1", "One"), bind("Mod+2", "Two")]
        compare(KB.buildGroups(e)[0].rows.length, 2)
    }

    // --- filter, highlight, filter keys, columns ---

    function grp(name, labels) { return { name: name, rows: labels.map(l => ({ keys: ["Super", "X"], label: l })) } }
    function test_filter_matches_label_key_and_group() {
        var g = [grp("Screenshots", ["Region", "Window"]), grp("Apps", ["Yazi scratch", "Terminal"])]
        compare(KB.filterGroups(g, "YAZ").map(x => x.rows.map(r => r.label)), [["Yazi scratch"]])
        compare(KB.countRows(KB.filterGroups(g, "screen")), 2)
        compare(KB.countRows(KB.filterGroups(g, "super x")), 4)
        compare(KB.filterGroups(g, "zzz").length, 0)
        compare(KB.filterGroups(g, ""), g)
    }
    function test_highlight_escapes_and_marks() {
        compare(KB.highlight("A <b> & yazi", "YA", "#7daea3"),
                'A &lt;b&gt; &amp; <font color="#7daea3"><b>ya</b></font>zi')
        compare(KB.highlight("Terminal", "", "#fff"), "Terminal")
    }
    function test_filter_chars() {
        verify(KB.isFilterChar("a")); verify(KB.isFilterChar("é")); verify(KB.isFilterChar(" ")); verify(KB.isFilterChar("~"))
        verify(!KB.isFilterChar("")); verify(!KB.isFilterChar("\t")); verify(!KB.isFilterChar("\r")); verify(!KB.isFilterChar("ab"))
    }
    function test_column_count() {
        compare(KB.columnCount(1920), 4); compare(KB.columnCount(1366), 3)
        compare(KB.columnCount(1000), 2); compare(KB.columnCount(600), 1)
    }
    function test_balance_keeps_order_and_evens_out() {
        var g = [grp("a", new Array(10).fill("x")), grp("b", ["x"]), grp("c", ["x"]), grp("d", new Array(10).fill("x"))]
        var cols = KB.balanceColumns(g, 2)
        compare(cols.map(c => c.map(x => x.name)), [["a", "b"], ["c", "d"]])
        compare(KB.balanceColumns(g, 9).length, 4)   // never more columns than groups
        compare(KB.balanceColumns([], 4), [])
    }
}
