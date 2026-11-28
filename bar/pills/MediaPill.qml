import QtQuick
import qs.config      // qmllint disable import
import qs.services    // qmllint disable import
import ".."
import "../../services/media.js" as Md

// Now-playing pill right of the clock (#24): art · title · artist ·
// play/pause · next, for MediaService.current. Art or text toggles the
// media popup; the buttons act directly. `room` is the free space up to the
// right-hand pills (Bar.qml): too little and the pill hides.
Rectangle {
    id: pill
    property var controller
    property real room: 0
    readonly property var player: MediaService.current
    readonly property bool open: !!controller && controller.active === "media"

    width: Md.pillWidth(room, Config.media.pillMaxWidth, Config.media.pillMinWidth)
    implicitWidth: width
    implicitHeight: Config.shape.barHeight
    visible: MediaService.hasPlayer && width > 0
    radius: Config.shape.pillRadius
    color: Theme.surface

    MediaArt {
        id: art
        anchors.left: parent.left
        anchors.leftMargin: 7
        anchors.verticalCenter: parent.verticalCenter
        size: Config.media.pillArtSize
        badge: false
        player: pill.player
    }

    // Title first, then " · artist" in what's left; the title elides last.
    Item {
        id: label
        anchors.left: art.right; anchors.leftMargin: 8
        anchors.right: buttons.left; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        height: titleText.implicitHeight
        clip: true
        Text {
            id: titleText
            width: Math.min(implicitWidth, label.width)
            text: MediaService.title(pill.player)
            elide: Text.ElideRight
            font.pixelSize: 12
            color: pill.open ? Theme.accent : Theme.foreground
        }
        Text {
            anchors.left: titleText.right
            width: label.width - titleText.width
            visible: text !== "" && width > 30
            text: pill.player && pill.player.trackArtist ? " · " + pill.player.trackArtist : ""
            elide: Text.ElideRight
            font.pixelSize: 12
            color: pill.open ? Theme.accent : Theme.foregroundDim
        }
    }

    MouseArea {   // art + text: toggle the popup
        anchors.left: parent.left
        anchors.right: buttons.left
        anchors.top: parent.top; anchors.bottom: parent.bottom
        cursorShape: Qt.PointingHandCursor
        onClicked: if (pill.controller) pill.controller.toggle("media")
    }

    Row {
        id: buttons
        anchors.right: parent.right
        anchors.rightMargin: Config.shape.pillPaddingH
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12
        Text {
            readonly property bool usable: !!pill.player && pill.player.canTogglePlaying
            text: pill.player && pill.player.isPlaying ? "\u{F04C}" : "\u{F04B}"   // pause / play
            font.family: "Symbols Nerd Font"; font.pixelSize: 14
            color: usable ? Theme.foreground : Theme.border
            MouseArea {
                anchors.fill: parent; anchors.margins: -6
                enabled: parent.usable
                cursorShape: Qt.PointingHandCursor
                onClicked: MediaService.playPause(pill.player)
            }
        }
        Text {
            readonly property bool usable: !!pill.player && pill.player.canGoNext
            text: "\u{F051}"   // step forward
            font.family: "Symbols Nerd Font"; font.pixelSize: 14
            color: usable ? Theme.foreground : Theme.border
            MouseArea {
                anchors.fill: parent; anchors.margins: -6
                enabled: parent.usable
                cursorShape: Qt.PointingHandCursor
                onClicked: MediaService.next(pill.player)
            }
        }
    }
}
