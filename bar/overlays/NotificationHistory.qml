import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import "../notifications"
import "../../services/mixer.js" as M

// Notification history panel (#4): a right-column overlay, grouped by app,
// compact rows that expand on click. Same window contract as the other
// right-column popups: fullscreen catcher, exclusive focus while visible,
// Esc / outside click close, writes rightPanelBottom, input mask with the
// notification stack punched out.
PanelWindow {
    id: popup
    property var controller
    property var barScreen
    screen: barScreen

    // Only one row is expanded in the whole panel; -1 = none.
    property int expandedId: -1
    // Coarse clock for the relative-time labels; ticks only while visible.
    property real now: Date.now()

    visible: controller && controller.active === "history"
    onVisibleChanged: {
        if (!visible) expandedId = -1
        if (barScreen) NotificationService.setHistoryOpen(barScreen.name, visible)
    }
    Component.onDestruction: if (barScreen) NotificationService.setHistoryOpen(barScreen.name, false)

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    // Input region excludes the bar band so the pills stay clickable while
    // this popup is open. Blank-band clicks are handled by Bar.qml.
    mask: Region {
        id: passRegion
        y: Config.shape.edgeGap + Config.shape.barHeight
        width: popup.width
        height: popup.height - passRegion.y
        NotificationHole { controller: popup.controller; windowWidth: popup.width }
    }

    MouseArea { anchors.fill: parent; onClicked: popup.controller.close() }
    Item { anchors.fill: parent; focus: popup.visible; Keys.onEscapePressed: popup.controller.close() }

    // historyGroups is a fresh array on every arrival or update (a progress
    // notification: every second). Driving the Repeaters with it would
    // recreate every group and row each time (hover reset, expand animation
    // snapping, lost clicks). Instead the group and row Repeaters run on
    // ListModels of keys, diffed in place (M.syncListModel, as in MixerPage):
    // a delegate lives as long as its app / id does, and only its content
    // bindings follow historyGroups. Keys go through JSON (no separator can
    // collide with an app name) and app keys get an "a:" prefix (syncOps
    // looks keys up in a plain object: "constructor" must not match).
    readonly property string groupSig:
        JSON.stringify(NotificationService.historyGroups.map(g => "a:" + g.app))
    ListModel { id: groupModel }
    function syncGroups() { M.syncListModel(groupModel, "gkey", JSON.parse(groupSig)) }
    onGroupSigChanged: syncGroups()
    Component.onCompleted: syncGroups()

    Timer {
        interval: 30000
        repeat: true
        running: popup.visible
        triggeredOnStart: true
        onTriggered: popup.now = Date.now()
    }

    // An expanded row that left history (acted on, dismissed, app closed it)
    // must not leave a stale id behind: it would re-expand if the id recurs.
    Connections {
        target: NotificationService
        function onHistoryGroupsChanged() {
            if (popup.expandedId === -1) return
            var g = NotificationService.historyGroups
            for (var i = 0; i < g.length; i++)
                if (g[i].ids.indexOf(popup.expandedId) !== -1) return
            popup.expandedId = -1
        }
        // A repeat (#65) replaces the entry under a new id: the row being
        // read stays expanded.
        function onTakenOver(oldId, newId) {
            if (popup.expandedId === oldId) popup.expandedId = newId
        }
    }

    // Push the notification stack below this panel while open (#14).
    Binding {
        target: popup.controller
        property: "rightPanelBottom"
        value: panel.y + panel.height
        when: popup.visible && popup.controller !== undefined && popup.controller !== null
        restoreMode: Binding.RestoreNone
    }

    Rectangle {
        id: panel
        readonly property int pad: 12
        readonly property int gap: 8
        readonly property real maxHeight: popup.barScreen ? popup.barScreen.height * 0.7 : 600
        readonly property bool empty: NotificationService.historyCount === 0
        readonly property real listHeight: empty
            ? emptyLabel.implicitHeight + 16
            : Math.min(groupsColumn.implicitHeight, maxHeight - pad * 2 - header.height - gap)

        width: Config.notifications.width + 24
        height: pad * 2 + header.height + gap + listHeight
        anchors.right: parent.right
        anchors.rightMargin: Config.shape.edgeGap
        y: Config.shape.edgeGap + Config.shape.barHeight + Config.shape.overlayMargin
        radius: Config.shape.overlayRadius
        color: Theme.surface
        clip: true

        MouseArea { anchors.fill: parent }   // swallow clicks on the panel

        Item {
            id: header
            x: panel.pad
            y: panel.pad
            width: panel.width - panel.pad * 2
            height: 28

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Notifications"
                    font.pixelSize: 15
                    color: Theme.foreground
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: NotificationService.historyCount
                    font.pixelSize: 13
                    color: Theme.foregroundDim
                }
            }
            Rectangle {
                visible: !panel.empty
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: clearLabel.implicitWidth + 20
                implicitHeight: clearLabel.implicitHeight + 10
                width: implicitWidth
                height: implicitHeight
                radius: 8
                color: clearArea.containsMouse ? Theme.border : Theme.surfaceAlt
                Text {
                    id: clearLabel
                    anchors.centerIn: parent
                    text: "Clear all"
                    font.pixelSize: 12
                    color: Theme.foreground
                }
                MouseArea {
                    id: clearArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: NotificationService.clearAll()
                }
            }
        }

        Text {
            id: emptyLabel
            visible: panel.empty
            x: panel.pad
            y: panel.pad + header.height + panel.gap + 8
            width: panel.width - panel.pad * 2
            horizontalAlignment: Text.AlignHCenter
            text: "No notifications"
            font.pixelSize: 13
            color: Theme.foregroundDim
        }

        Flickable {
            visible: !panel.empty
            x: panel.pad
            y: panel.pad + header.height + panel.gap
            width: panel.width - panel.pad * 2
            height: panel.listHeight
            contentWidth: width
            contentHeight: groupsColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: groupsColumn
                width: parent.width
                spacing: 8

                Repeater {
                    model: groupModel
                    delegate: Rectangle {
                        id: block
                        required property string gkey
                        readonly property string app: gkey.slice(2)
                        // This app's current group (null for the instant
                        // between it leaving historyGroups and its row going).
                        readonly property var group: {
                            var g = NotificationService.historyGroups
                            for (var i = 0; i < g.length; i++)
                                if (g[i].app === block.app) return g[i]
                            return null
                        }
                        readonly property var ids: group ? group.ids : []
                        readonly property string idSig: JSON.stringify(ids)
                        ListModel { id: rowModel }
                        function syncRows() { M.syncListModel(rowModel, "nid", JSON.parse(block.idSig)) }
                        onIdSigChanged: syncRows()
                        Component.onCompleted: syncRows()

                        readonly property var newestNotif: ids.length > 0 ? NotificationService.byId(ids[0]) : null   // ids are newest first; `newest` is a time
                        readonly property string iconSource: {
                            var n = newestNotif
                            if (!n) return ""
                            if (n.image) return n.image
                            var a = n.appIcon || ""
                            if (a === "") return ""
                            if (a.indexOf("/") === 0) return "file://" + a
                            if (a.indexOf("file:") === 0 || a.indexOf("image:") === 0) return a
                            return Quickshell.iconPath(a, true)
                        }
                        width: groupsColumn.width
                        height: blockColumn.implicitHeight + 2
                        radius: Config.shape.overlayRadius
                        color: "transparent"
                        // Qt clips rectangularly, even with a radius: the
                        // header and the last row round their own corners to
                        // innerRadius, and the border is drawn on top of them.
                        readonly property real innerRadius: radius - 1
                        clip: true

                        Column {
                            id: blockColumn
                            x: 1
                            y: 1
                            width: block.width - 2

                            Rectangle {   // group header
                                width: parent.width
                                height: 32
                                color: Theme.surfaceAlt
                                topLeftRadius: block.innerRadius
                                topRightRadius: block.innerRadius

                                IconImage {
                                    id: groupIcon
                                    visible: block.iconSource !== ""
                                    source: block.iconSource
                                    implicitSize: 18
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    anchors.left: groupIcon.visible ? groupIcon.right : parent.left
                                    anchors.leftMargin: 8
                                    anchors.right: groupCount.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: block.app
                                    font.pixelSize: 12
                                    font.bold: true
                                    color: Theme.foreground
                                    elide: Text.ElideRight
                                }
                                Text {
                                    id: groupCount
                                    anchors.right: groupClose.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: block.ids.length
                                    font.pixelSize: 11
                                    color: Theme.foregroundDim
                                }
                                Text {   // dismiss the whole group
                                    id: groupClose
                                    anchors.right: parent.right
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "×"
                                    font.pixelSize: 16
                                    color: groupCloseArea.containsMouse ? Theme.foreground : Theme.foregroundDim
                                    MouseArea {
                                        id: groupCloseArea
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: NotificationService.dismissGroup(block.app)
                                    }
                                }
                            }

                            // Keyed by id: an in-place update (time bump,
                            // new body) moves or keeps the row, never
                            // recreates it.
                            Repeater {
                                model: rowModel
                                delegate: HistoryRow {
                                    id: hrow
                                    required property int nid
                                    required property int index
                                    notifId: nid
                                    bottomRadius: index === rowModel.count - 1 ? block.innerRadius : 0
                                    now: popup.now
                                    expanded: popup.expandedId === hrow.nid
                                    onToggled: popup.expandedId = (popup.expandedId === hrow.nid) ? -1 : hrow.nid
                                }
                            }
                        }

                        Rectangle {   // the group border, above the header and rows
                            anchors.fill: parent
                            radius: block.radius
                            color: "transparent"
                            border.width: 1
                            border.color: block.group && block.group.critical ? Theme.urgent : Theme.border
                        }
                    }
                }
            }
        }

        opacity: popup.visible ? 1 : 0
        transform: Translate { y: popup.visible ? 0 : -6 }
        Behavior on opacity { NumberAnimation { duration: Config.shape.animDuration } }
    }
}
