import QtQuick
import qs.config   // qmllint disable import

// A transport glyph button for the media popup rows (#24): dimmed and
// inert when the player can't do it. Pass `glyph` as a \u{...} escape.
Text {
    id: b
    property string glyph: ""
    property bool usable: true
    property int size: 14
    signal activated()

    text: glyph
    font.family: "Symbols Nerd Font"
    font.pixelSize: size
    color: usable ? Theme.foreground : Theme.border

    MouseArea {
        anchors.fill: parent
        anchors.margins: -6
        enabled: b.usable
        cursorShape: Qt.PointingHandCursor
        onClicked: b.activated()
    }
}
