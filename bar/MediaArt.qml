import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config   // qmllint disable import

// A media player's artwork (#24), shared by the pill and the popup rows:
// album art (rounded), else the player's app icon, else a music-note glyph.
// With `badge`, the app icon sits in a small disc on the art's corner.
Item {
    id: root
    property var player
    property int size: 24
    property bool badge: true
    width: size
    height: size

    // desktopEntry → its icon, else an icon theme name. heuristicLookup isn't
    // reactive and entries load async: reading the entry count re-runs this.
    readonly property string appIcon: {
        void DesktopEntries.applications.values.length
        if (!root.player) return ""
        const names = [root.player.desktopEntry, root.player.identity].filter(n => !!n)
        for (let i = 0; i < names.length; i++) {
            const e = DesktopEntries.heuristicLookup(names[i])
            const q = e && e.icon ? Quickshell.iconPath(e.icon, true) : ""
            if (q) return q
        }
        for (let j = 0; j < names.length; j++) {
            const p = Quickshell.iconPath(names[j].toLowerCase(), true)
            if (p) return p
        }
        return ""
    }
    readonly property bool hasArt: art.status === Image.Ready

    ClippingRectangle {
        anchors.fill: parent
        radius: Math.round(root.size / 5)
        color: Theme.surfaceAlt
        visible: root.hasArt
        Image {
            id: art
            anchors.fill: parent
            source: root.player ? (root.player.trackArtUrl || "") : ""
            sourceSize.width: root.size * 2
            sourceSize.height: root.size * 2
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
        }
    }

    // No art: the app icon at full size, else a music note.
    Image {
        id: fallbackIcon
        anchors.fill: parent
        visible: !root.hasArt && status === Image.Ready
        source: root.hasArt ? "" : root.appIcon
        sourceSize.width: root.size
        sourceSize.height: root.size
    }
    Text {
        anchors.centerIn: parent
        visible: !root.hasArt && !fallbackIcon.visible
        text: "\u{F0387}"   // nf-md-music_note
        font.family: "Symbols Nerd Font"
        font.pixelSize: Math.round(root.size * 0.7)
        color: Theme.foregroundDim
    }

    // App badge on the art's bottom-right corner.
    Rectangle {
        readonly property int d: Math.max(14, Math.round(root.size * 0.23))
        visible: root.badge && root.hasArt && root.appIcon !== ""
        width: d; height: d; radius: d / 2
        anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.rightMargin: -3; anchors.bottomMargin: -3
        color: Theme.background
        border.width: 2; border.color: Theme.surface
        Image {
            anchors.centerIn: parent
            width: parent.d - 6; height: width
            source: parent.visible ? root.appIcon : ""
            sourceSize.width: width; sourceSize.height: height
        }
    }
}
