import QtQuick
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import ".."

// A collapsed player in the media popup (#24): small art with the app
// badge, title over artist, play-pause + next. Clicking the row (not a
// button) asks the popup to expand it. MediaButton is a same-directory
// component.
Item {
    id: root
    property var player
    signal expandRequested()
    implicitHeight: Config.media.rowArtSize

    Rectangle {
        anchors.fill: parent
        anchors.margins: -4
        radius: 10
        color: hover.containsMouse ? Theme.surfaceAlt : "transparent"
    }
    MouseArea {
        id: hover
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.expandRequested()
    }

    MediaArt {
        id: art
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        size: Config.media.rowArtSize
        player: root.player
    }

    Column {
        anchors.left: art.right; anchors.leftMargin: 10
        anchors.right: buttons.left; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        Text {
            width: parent.width
            text: MediaService.title(root.player)
            elide: Text.ElideRight
            font.pixelSize: 12; font.bold: true
            color: Theme.foreground
        }
        Text {
            width: parent.width
            visible: text !== ""
            text: root.player ? (root.player.trackArtist || "") : ""
            elide: Text.ElideRight
            font.pixelSize: 11
            color: Theme.foregroundDim
        }
    }

    Row {
        id: buttons
        anchors.right: parent.right; anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14
        MediaButton {
            glyph: root.player && root.player.isPlaying ? "\u{F04C}" : "\u{F04B}"   // pause / play
            usable: !!root.player && root.player.canTogglePlaying
            onActivated: MediaService.playPause(root.player)
        }
        MediaButton {
            glyph: "\u{F051}"   // step forward
            usable: !!root.player && root.player.canGoNext
            onActivated: MediaService.next(root.player)
        }
    }
}
