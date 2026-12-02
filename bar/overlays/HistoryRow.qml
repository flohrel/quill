import QtQuick
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import "../../services/notifications.js" as N

// One notification in the history panel (#4). Collapsed: summary, ×N chip,
// relative time and one elided line of body. Expanded (click): the full body
// and the action buttons, plus Open when the app has a default action. The
// panel owns which row is expanded; this only reports clicks via toggled().
Rectangle {
    id: row
    required property int notifId
    property bool expanded: false
    property real now: 0
    // Set on the group's last row: rounds the hover fill's bottom corners to
    // the group border's inner radius (Qt clips rectangularly, so a square
    // fill would paint over the rounded border).
    property real bottomRadius: 0
    signal toggled()

    readonly property var notif: NotificationService.byId(notifId)
    readonly property bool critical: NotificationService.urgency(notifId) === "critical"
    readonly property int repeats: NotificationService.repeatCount(notifId)
    readonly property bool unseen: NotificationService.isUnseen(notifId)
    readonly property var actions: notif ? notif.actions : []
    readonly property bool hasDefault: actions.some(a => a.identifier === "default")
    readonly property var extraActions: actions.filter(a => a.identifier !== "default")
    readonly property int pad: 8

    width: parent ? parent.width : Config.notifications.width
    height: content.implicitHeight + pad * 2
    clip: true
    color: hover.hovered ? Theme.surfaceAlt : "transparent"
    bottomLeftRadius: bottomRadius
    bottomRightRadius: bottomRadius
    Behavior on height { NumberAnimation { duration: Config.shape.animDuration; easing.type: Easing.OutCubic } }

    HoverHandler { id: hover }

    // Click anywhere on the row except the buttons (their own MouseAreas sit above).
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: row.toggled()
    }

    Column {
        id: content
        x: row.pad
        y: row.pad
        width: row.width - row.pad * 2
        spacing: 4

        Item {   // dot + summary + ×N chip + time (or × while hovered)
            width: parent.width
            height: summary.implicitHeight

            Rectangle {
                visible: row.unseen
                width: 6; height: 6; radius: 3
                color: Theme.accent
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: summary
                anchors.left: parent.left
                anchors.leftMargin: 12
                width: parent.width - 12 - (chip.visible ? chip.implicitWidth + 6 : 0)
                       - rightSlot.width - 6
                text: row.notif ? row.notif.summary : ""
                font.bold: true
                font.pixelSize: 13
                color: row.critical ? Theme.urgent : Theme.foreground
                elide: Text.ElideRight
            }
            Text {
                id: chip
                anchors.left: summary.left
                anchors.leftMargin: Math.min(summary.implicitWidth, summary.width) + 6
                anchors.baseline: summary.baseline
                visible: row.repeats > 1
                text: "×" + row.repeats
                font.pixelSize: 12
                font.family: "monospace"
                color: Theme.foregroundDim
            }
            Item {
                id: rightSlot
                width: 36
                height: parent.height
                anchors.right: parent.right
                Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !hover.hovered
                    text: N.relativeTime(row.now - NotificationService.arrivedAt(row.notifId))
                    font.pixelSize: 11
                    color: Theme.foregroundDim
                }
                Text {   // dismiss this entry
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: hover.hovered
                    text: "×"
                    font.pixelSize: 16
                    color: dismissArea.containsMouse ? Theme.foreground : Theme.foregroundDim
                    MouseArea {
                        id: dismissArea
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: NotificationService.dismiss(row.notifId)
                    }
                }
            }
        }

        Text {
            width: parent.width
            visible: text !== ""
            text: row.notif ? row.notif.body : ""
            textFormat: Text.StyledText
            font.pixelSize: 13
            color: Theme.foregroundDim
            wrapMode: row.expanded ? Text.Wrap : Text.NoWrap
            maximumLineCount: row.expanded ? 1000 : 1
            elide: Text.ElideRight
        }

        Flow {
            width: parent.width
            spacing: 6
            visible: row.expanded && (row.hasDefault || row.extraActions.length > 0)

            Rectangle {   // Open: the app's default action
                visible: row.hasDefault
                implicitWidth: openLabel.implicitWidth + 20
                implicitHeight: openLabel.implicitHeight + 10
                width: implicitWidth
                height: implicitHeight
                radius: 8
                color: openArea.containsMouse ? Theme.border : Theme.surfaceAlt
                Text {
                    id: openLabel
                    anchors.centerIn: parent
                    text: "Open"
                    font.pixelSize: 12
                    color: Theme.foreground
                }
                MouseArea {
                    id: openArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: NotificationService.invokeAction(row.notifId, "default")
                }
            }
            Repeater {
                model: row.extraActions
                delegate: Rectangle {
                    required property var modelData
                    implicitWidth: label.implicitWidth + 20
                    implicitHeight: label.implicitHeight + 10
                    width: implicitWidth
                    height: implicitHeight
                    radius: 8
                    color: actionArea.containsMouse ? Theme.border : Theme.surfaceAlt
                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: parent.modelData.text
                        font.pixelSize: 12
                        color: Theme.foreground
                    }
                    MouseArea {
                        id: actionArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: NotificationService.invokeAction(row.notifId, parent.modelData.identifier)
                    }
                }
            }
        }
    }
}
