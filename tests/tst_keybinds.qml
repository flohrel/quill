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
}
