pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import "../notifications"
import "../../services/media.js" as Md
import "../../services/mixer.js" as M

// Media popup (#24) under the media pill: every MPRIS player as a row in
// first-seen order, one expanded (MediaExpanded), the rest compact
// (MediaCompact); clicking a compact row expands it. Window, mask, Esc and
// click-outside follow CalendarOverlay. It's not a right-column panel, so
// it doesn't push the notification stack.
PanelWindow {
    id: overlay
    property var controller
    property var barScreen
    property real anchorX: 0   // the media pill's left edge, bar-window coordinates
    screen: barScreen

    visible: !!controller && controller.active === "media"
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    // Input region excludes the bar band so the pills stay clickable while
    // this overlay is open (popup-to-popup switching).
    mask: Region {
        id: passRegion
        y: Config.shape.edgeGap + Config.shape.barHeight
        width: overlay.width
        height: overlay.height - passRegion.y
        NotificationHole { controller: overlay.controller; windowWidth: overlay.width }
    }

    // Which row is expanded. Pinned to the current player on open, so a
    // player starting elsewhere doesn't make the expansion jump while you
    // look; a compact-row click replaces it; if it vanishes, Md.expandedKey
    // falls back to the current player.
    property string userKey: ""
    onVisibleChanged: if (visible) {
        userKey = MediaService.key(MediaService.current)
        Qt.callLater(list.showExpanded)
    }

    readonly property var keys: MediaService.players.map(p => MediaService.key(p))
    readonly property string keySig: keys.join("\n")
    readonly property string shownKey: Md.expandedKey(userKey, MediaService.key(MediaService.current), keys)
    function playerFor(k) { return MediaService.players.find(p => MediaService.key(p) === k) || null }

    // Rows are diffed in place (M.syncListModel), keyed by player.
    ListModel { id: keyModel }
    function syncKeys() { M.syncListModel(keyModel, "pkey", keySig === "" ? [] : keySig.split("\n")) }
    onKeySigChanged: syncKeys()
    Component.onCompleted: syncKeys()

    readonly property int rowGap: 20   // separator band between rows

    MouseArea { anchors.fill: parent; onClicked: overlay.controller.close() }
    Item { anchors.fill: parent; focus: overlay.visible; Keys.onEscapePressed: overlay.controller.close() }

    Rectangle {
        id: panel
        width: Config.media.popupWidth
        height: list.height + Config.shape.overlayPadding * 2
        x: Math.max(Config.shape.edgeGap,
                    Math.min(overlay.anchorX, overlay.width - width - Config.shape.edgeGap))
        y: Config.shape.edgeGap + Config.shape.barHeight + Config.shape.overlayMargin
        radius: Config.shape.overlayRadius
        color: Theme.surface

        MouseArea { anchors.fill: parent }   // swallow clicks on the panel

        ListView {
            id: list
            anchors.left: parent.left; anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Config.shape.overlayPadding
            readonly property real cap: Config.media.artSize
                + (Config.media.maxVisibleRows - 1) * (Config.media.rowArtSize + overlay.rowGap + 1)
            height: Math.min(contentHeight, cap)
            interactive: contentHeight > cap
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: keyModel

            function showExpanded() {
                const i = overlay.keys.indexOf(overlay.shownKey)
                if (i >= 0) positionViewAtIndex(i, ListView.Contain)
            }

            delegate: Column {
                id: entry
                required property string pkey
                required property int index
                width: list.width

                Item {   // separator above every row but the first
                    visible: entry.index > 0
                    width: parent.width
                    height: overlay.rowGap + 1
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width; height: 1
                        color: Theme.surfaceAlt
                    }
                }
                Loader {
                    width: parent.width
                    sourceComponent: entry.pkey === overlay.shownKey ? expandedComp : compactComp
                    Component {
                        id: expandedComp
                        MediaExpanded {
                            player: overlay.playerFor(entry.pkey)
                            live: overlay.visible
                        }
                    }
                    Component {
                        id: compactComp
                        MediaCompact {
                            player: overlay.playerFor(entry.pkey)
                            onExpandRequested: overlay.userKey = entry.pkey
                        }
                    }
                }
            }
        }

        opacity: overlay.visible ? 1 : 0
        transform: Translate { y: overlay.visible ? 0 : -6 }
        Behavior on opacity { NumberAnimation { duration: Config.shape.animDuration } }
    }
}
