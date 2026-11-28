import QtQuick
import qs.config   // qmllint disable import

// Round mute toggle for the mixer (#72): a dedicated, visibly clickable
// button instead of "click the app icon". Muted = red glyph on a red tint;
// hovering a muted button deepens the tint instead of dropping it (#7).
Rectangle {
    id: root
    property bool muted: false
    property int size: 28
    signal toggled()

    width: size; height: size
    radius: size / 2
    color: muted ? Qt.rgba(Theme.urgent.r, Theme.urgent.g, Theme.urgent.b, mouse.containsMouse ? 0.3 : 0.15)
         : mouse.containsMouse ? Theme.border
         : Theme.surface

    Text {
        anchors.centerIn: parent
        text: root.muted ? "\u{EEE8}" : "\u{EFCF}"   // muted / sound on
        font.family: "Symbols Nerd Font"
        font.pixelSize: Math.round(root.size * 0.5)
        color: root.muted ? Theme.urgent : Theme.foreground
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }
}
