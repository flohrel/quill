import QtQuick
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import ".."
import "../../services/media.js" as Md

// The expanded player in the media popup (#24): large art with the app
// badge, title, artist – album, prev / play-pause / next, a seek bar and
// elapsed / remaining time (LIVE when the track has no length).
// MediaButton and ControlSlider are same-directory components.
Item {
    id: root
    property var player
    // True only while the popup window is shown. A hidden PanelWindow
    // doesn't reliably hide its items, so `visible` alone can't gate the poll.
    property bool live: false
    readonly property real len: player ? player.length : 0
    readonly property real pos: player ? player.position : 0
    readonly property bool seekable: !!player && player.canSeek && Md.hasLength(len)
    implicitHeight: Config.media.artSize

    // MPRIS doesn't push position while playing; re-read it once a second,
    // only while the popup is open.
    Timer {
        interval: 1000; repeat: true
        running: root.live && !!root.player && root.player.isPlaying
        onTriggered: root.player.positionChanged()
    }

    MediaArt {
        id: art
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        size: Config.media.artSize
        player: root.player
    }

    Column {
        anchors.left: art.right; anchors.leftMargin: 12
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Text {
            width: parent.width
            text: MediaService.title(root.player)
            elide: Text.ElideRight
            font.pixelSize: 13; font.bold: true
            color: Theme.foreground
        }
        Text {
            width: parent.width
            text: {
                const p = root.player
                if (!p) return ""
                return [p.trackArtist, p.trackAlbum].filter(s => !!s).join(" – ")
            }
            elide: Text.ElideRight
            font.pixelSize: 11
            color: Theme.foregroundDim
        }
        Item {   // prev · play/pause · next, spread across the column
            width: parent.width
            height: 26
            MediaButton {
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                glyph: "\u{F048}"   // step backward
                size: 15
                usable: !!root.player && root.player.canGoPrevious
                onActivated: MediaService.previous(root.player)
            }
            MediaButton {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                glyph: root.player && root.player.isPlaying ? "\u{F04C}" : "\u{F04B}"   // pause / play
                size: 17
                usable: !!root.player && root.player.canTogglePlaying
                onActivated: MediaService.playPause(root.player)
            }
            MediaButton {
                anchors.right: parent.right; anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                glyph: "\u{F051}"   // step forward
                size: 15
                usable: !!root.player && root.player.canGoNext
                onActivated: MediaService.next(root.player)
            }
        }
        ControlSlider {
            width: parent.width
            implicitHeight: 14
            glyph: ""
            enabled: root.seekable
            fillColor: root.seekable ? Theme.accent : Theme.border
            knob: root.seekable
            value: Md.seekFraction(root.pos, root.len)
            onMoved: (v) => MediaService.seekTo(root.player, v * root.len)
        }
        Item {
            width: parent.width
            height: elapsed.implicitHeight
            Text {
                id: elapsed
                anchors.left: parent.left
                text: Md.elapsedLabel(root.pos, root.len)
                font.pixelSize: 10; font.family: "monospace"
                color: Theme.foregroundDim
            }
            Text {
                anchors.right: parent.right
                text: Md.remainingLabel(root.pos, root.len)
                font.pixelSize: 10; font.family: "monospace"
                color: Theme.foregroundDim
            }
        }
    }
}
