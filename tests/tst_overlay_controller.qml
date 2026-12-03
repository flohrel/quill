import QtQuick
import QtTest
import "../bar" as Bar

TestCase {
    name: "overlay_controller"
    Bar.OverlayController { id: c }

    function init() { c.close() }

    function test_default_is_closed() {
        compare(c.active, "")
        verify(!c.isOpen)
    }
    function test_open_sets_active() {
        c.open("calendar")
        compare(c.active, "calendar")
        verify(c.isOpen)
    }
    function test_open_replaces_active() {
        c.open("calendar")
        c.open("power")
        compare(c.active, "power")
    }
    function test_toggle_opens_then_closes() {
        c.toggle("calendar"); compare(c.active, "calendar")
        c.toggle("calendar"); compare(c.active, "")
    }
    function test_toggle_switches_between_surfaces() {
        c.open("calendar")
        c.toggle("power")
        compare(c.active, "power")
    }
    function test_close_clears() {
        c.open("controlcenter")
        c.close()
        compare(c.active, "")
    }
    // The media popup (#24) sits under the center pill: it must not push the
    // notification stack down like a right-column panel.
    function test_media_is_not_a_right_panel() {
        c.open("controlcenter")
        c.rightPanelBottom = 120
        c.toggle("media")
        compare(c.active, "media")
        compare(c.rightPanelBottom, 0)
        compare(c.rightPanels.indexOf("media"), -1)
    }
    // The history panel (#4) is a right-column overlay: the notification
    // stack must sit below it.
    function test_history_is_a_right_panel() {
        verify(c.rightPanels.indexOf("history") !== -1)
        // Switching from another right panel keeps its offset (a non-right
        // panel would reset it to 0, as media does above).
        c.open("controlcenter")
        c.rightPanelBottom = 120
        c.open("history")
        compare(c.active, "history")
        compare(c.rightPanelBottom, 120)
        c.close()
        c.open("history")
        c.rightPanelBottom = 120
        c.toggle("history")
        compare(c.rightPanelBottom, 0)
    }
    // The keybind cheatsheet (#15) is full-screen, not a right-column panel.
    function test_keybinds_is_not_a_right_panel() {
        c.open("controlcenter")
        c.rightPanelBottom = 120
        c.open("keybinds")
        compare(c.active, "keybinds")
        compare(c.rightPanelBottom, 0)
        compare(c.rightPanels.indexOf("keybinds"), -1)
    }
}
