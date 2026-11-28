import QtQuick
import QtTest
import "../services/media.js" as Md

// Pure media logic (#24): player ordering, the "current" player rule, the
// popup's expansion fallback, labels and the pill width.
TestCase {
    name: "media"

    readonly property int debounce: 2000

    function rec(key, playing) { return { key: key, playing: playing } }
    function at(state, t, records) { Md.observe(state, records, t, debounce) }
    function cur(state, records) { return Md.currentKey(state, records) }

    function test_proxy_filter() {
        verify(Md.isProxy("org.mpris.MediaPlayer2.playerctld"))
        verify(!Md.isProxy("org.mpris.MediaPlayer2.spotify"))
        verify(!Md.isProxy("org.mpris.MediaPlayer2.playerctldx"))
    }

    function test_first_seen_order_stable() {
        var s = Md.newState(0)
        var r1 = [rec("a", false), rec("b", false)]
        at(s, 5000, r1)
        compare(Md.orderedKeys(s, r1), ["a", "b"])
        var r2 = [rec("b", true), rec("a", false)]
        at(s, 6000, r2)
        compare(Md.orderedKeys(s, r2), ["a", "b"])
    }

    function test_most_recent_start_wins() {
        var s = Md.newState(0)
        at(s, 5000, [rec("a", false), rec("b", false)])
        var r = [rec("a", true), rec("b", false)]
        at(s, 6000, r)
        compare(cur(s, r), "a")
        r = [rec("a", true), rec("b", true)]
        at(s, 7000, r)
        compare(cur(s, r), "b")
    }

    function test_paused_keeps_last_playing() {
        var s = Md.newState(0)
        at(s, 5000, [rec("a", false), rec("b", false)])
        at(s, 6000, [rec("a", true), rec("b", false)])
        at(s, 7000, [rec("a", true), rec("b", true)])
        var r = [rec("a", true), rec("b", false)]
        at(s, 8000, r)
        compare(cur(s, r), "a")
        r = [rec("a", false), rec("b", false)]
        at(s, 9000, r)
        compare(cur(s, r), "a")
    }

    function test_nothing_ever_played() {
        var s = Md.newState(0)
        var r = [rec("a", false), rec("b", false)]
        at(s, 5000, r)
        compare(cur(s, r), "a")
    }

    function test_startup_seed_first_seen_wins() {
        var s = Md.newState(0)
        var r = [rec("a", true), rec("b", true)]
        at(s, 100, r)
        compare(cur(s, r), "a")
    }

    function test_late_player_already_playing_wins() {
        var s = Md.newState(0)
        at(s, 100, [rec("a", true)])
        var r = [rec("a", true), rec("c", true)]
        at(s, 5000, r)
        compare(cur(s, r), "c")
    }

    function test_bounce_does_not_steal() {
        var s = Md.newState(0)
        at(s, 5000, [rec("a", true)])
        var r = [rec("a", true), rec("b", true)]
        at(s, 6000, r)
        compare(cur(s, r), "b")
        at(s, 7000, [rec("a", false), rec("b", true)])
        at(s, 7500, r)
        compare(cur(s, r), "b")
        at(s, 10000, [rec("a", false), rec("b", true)])
        at(s, 13000, r)
        compare(cur(s, r), "a")
    }

    function test_current_disappears() {
        var s = Md.newState(0)
        at(s, 5000, [rec("a", true)])
        var r = [rec("a", true), rec("b", true)]
        at(s, 6000, r)
        compare(cur(s, r), "b")
        r = [rec("a", true)]
        at(s, 7000, r)
        compare(cur(s, r), "a")
        at(s, 8000, [])
        compare(cur(s, []), "")
    }

    function test_expanded_fallback() {
        compare(Md.expandedKey("b", "a", ["a", "b"]), "b")
        compare(Md.expandedKey("b", "a", ["a"]), "a")
        compare(Md.expandedKey("", "a", ["a"]), "a")
    }

    function test_display_title_fallbacks() {
        compare(Md.displayTitle("Song", "Spotify"), "Song")
        compare(Md.displayTitle("  ", "Firefox"), "Firefox")
        compare(Md.displayTitle("", ""), "Unknown")
    }

    function test_time_labels() {
        compare(Md.formatTime(0), "0:00")
        compare(Md.formatTime(147), "2:27")
        compare(Md.formatTime(3725), "1:02:05")
        compare(Md.elapsedLabel(147, 166), "2:27")
        compare(Md.remainingLabel(147, 166), "−0:19")
    }

    function test_time_labels_edge_cases() {
        compare(Md.formatTime(NaN), "0:00")
        compare(Md.formatTime(-3), "0:00")
        compare(Md.elapsedLabel(12, 0), "LIVE")
        compare(Md.elapsedLabel(12, NaN), "LIVE")
        compare(Md.remainingLabel(12, 0), "")
        compare(Md.elapsedLabel(200, 166), "2:46")
        compare(Md.remainingLabel(200, 166), "−0:00")
    }

    function test_seek_fraction_clamps() {
        compare(Md.seekFraction(83, 166), 0.5)
        compare(Md.seekFraction(200, 166), 1)
        compare(Md.seekFraction(-1, 166), 0)
        compare(Md.seekFraction(10, 0), 0)
    }

    function test_pill_width() {
        compare(Md.pillWidth(500, 300, 140), 300)
        compare(Md.pillWidth(200, 300, 140), 200)
        compare(Md.pillWidth(100, 300, 140), 0)
    }
}
