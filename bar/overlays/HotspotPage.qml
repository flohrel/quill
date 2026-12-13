import QtQuick
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import "../../services/hotspot.js" as Hot

// Hotspot submenu (level 1 of NetworkPopup, #8): a switch, one line of
// context, and while it runs a QR code to join it plus name and password.
// Binds only to HotspotService, which holds the password just while a popup
// shows this page (NetworkPopup says when).
Item {
    id: page
    property var popup
    property bool showPassword: false
    readonly property bool sharing: HotspotService.on && WiredService.anyConnected

    implicitHeight: col.implicitHeight
    onVisibleChanged: showPassword = false

    Column {
        id: col
        width: parent.width
        spacing: Config.wifi.sectionGap

        BackHeader { onBack: page.popup.back() }

        Item {
            width: parent.width; height: 24
            Text {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                text: "Hotspot"; color: Theme.foreground; font.pixelSize: 15
            }
            ToggleSwitch {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                enabled: HotspotService.canToggle
                opacity: enabled ? 1 : 0.5
                checked: Hot.switchOn(HotspotService.phase)
                onToggled: HotspotService.toggle()
            }
        }

        Text {
            width: parent.width; wrapMode: Text.WordWrap
            text: Hot.pageLine(HotspotService.phase, WiredService.anyConnected, NetworkService.connected,
                               HotspotService.stoppedForCable)
            font.pixelSize: 11
            color: HotspotService.phase === "failed" ? Theme.error
                 : HotspotService.on && !page.sharing ? Theme.warning : Theme.foregroundDim
        }

        QrCode {
            id: code
            anchors.horizontalCenter: parent.horizontalCenter
            matrix: page.sharing ? HotspotService.qr : []
            moduleSize: Config.hotspot.qrModuleSize
            light: Config.hotspot.qrLight
            dark: Config.hotspot.qrDark
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: code.visible
            text: "Scan to join"; font.pixelSize: 11; color: Theme.foregroundDim
        }

        Column {
            width: parent.width
            visible: page.sharing

            Item {
                width: parent.width; height: 22
                Text {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    text: "Network"; font.pixelSize: 12; color: Theme.foregroundDim
                }
                Text {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    text: Config.hotspot.name; font.pixelSize: 12; color: Theme.foreground
                }
            }
            Item {
                width: parent.width; height: 22
                Text {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    text: "Password"; font.pixelSize: 12; color: Theme.foregroundDim
                }
                Text {
                    anchors.right: eye.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: HotspotService.password === "" ? "—"
                        : page.showPassword ? HotspotService.password : "•".repeat(12)
                    textFormat: Text.PlainText
                    font.pixelSize: 12; color: Theme.foreground
                }
                Text {
                    id: eye
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    text: page.showPassword ? "\u{F06D1}" : "\u{F06D0}"   // nf-md-eye_off / eye
                    font.family: "Symbols Nerd Font"; font.pixelSize: 14
                    color: Theme.foregroundDim
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -4
                        cursorShape: Qt.PointingHandCursor
                        onClicked: page.showPassword = !page.showPassword
                    }
                }
            }
        }
    }
}
