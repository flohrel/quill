import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import "../../services/keybinds.js" as KB

// Keybind cheatsheet (#15): every niri bind on one screen, grouped by the
// `// ===== Section =====` comments of the niri config, as cards in
// balanced columns. Typing filters (no visible field until something is
// typed); Backspace edits; Esc clears the filter, then closes. Window shell
// and backdrop follow PowerOverlay.
PanelWindow {
    id: overlay
    property var controller
    property var barScreen
    property string query: ""
    screen: barScreen

    visible: controller && controller.active === "keybinds"
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    // Exclusive: the sheet is summoned from a key bind and must take typing
    // and Esc at once, without a click into it first.
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    readonly property var mods: ["Super", "Ctrl", "Alt", "Shift"]
    readonly property string accent: String(Theme.accent)
    readonly property var shown: KB.filterGroups(KeybindService.groups, overlay.query)
    readonly property int total: KB.countRows(KeybindService.groups)
    readonly property int colCount: KB.columnCount(overlay.width - 180)
    readonly property var columns: KB.balanceColumns(overlay.shown, overlay.colCount)

    onVisibleChanged: {
        if (visible) {
            overlay.query = ""
            Wallpaper.refresh()
        }
    }

    // --- Backdrop: opaque base + pre-blurred wallpaper + dim (see PowerOverlay) ---
    Rectangle { anchors.fill: parent; color: Theme.background }
    Image {
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        source: Wallpaper.blurredPath ? "file://" + Wallpaper.blurredPath : ""
        opacity: overlay.visible && status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Config.shape.animDuration } }
    }
    Rectangle {                      // dim; also the click-outside catcher
        anchors.fill: parent
        color: Theme.background
        opacity: overlay.visible ? Config.power.dimOpacity : 0
        Behavior on opacity { NumberAnimation { duration: Config.shape.animDuration } }
        MouseArea { anchors.fill: parent; onClicked: overlay.controller.close() }
    }

    // --- Keyboard: type to filter, Backspace, Esc ---
    Item {
        anchors.fill: parent
        focus: overlay.visible
        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Escape) {
                if (overlay.query !== "") overlay.query = ""
                else overlay.controller.close()
                event.accepted = true
            } else if (event.key === Qt.Key_Backspace) {
                overlay.query = overlay.query.slice(0, -1)
                event.accepted = true
            } else if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                       && KB.isFilterChar(event.text)) {
                overlay.query += event.text
                event.accepted = true
            }
        }
    }

    // --- Sheet ---
    Item {
        id: sheet
        anchors { fill: parent; topMargin: 70; bottomMargin: 60; leftMargin: 90; rightMargin: 90 }
        opacity: overlay.visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Config.shape.animDuration } }

        Row {
            id: header
            anchors { top: parent.top; left: parent.left }
            height: 34
            spacing: 18

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Keybinds"
                color: Theme.foreground
                font.pixelSize: 22
                font.weight: Font.DemiBold
            }
            Rectangle {
                id: chip
                anchors.verticalCenter: parent.verticalCenter
                visible: overlay.query !== ""
                width: chipRow.implicitWidth + 24
                height: 30
                radius: 10
                color: Theme.surfaceAlt
                border.width: 1
                border.color: Theme.accent
                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 2
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: overlay.query
                        color: Theme.foreground
                        font.pixelSize: 17
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 2
                        height: 18
                        color: Theme.accent
                        SequentialAnimation on opacity {
                            running: chip.visible
                            loops: Animation.Infinite
                            PropertyAction { value: 1 }
                            PauseAnimation { duration: 500 }
                            PropertyAction { value: 0 }
                            PauseAnimation { duration: 500 }
                        }
                    }
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: overlay.query !== ""
                      ? KB.countRows(overlay.shown) + " of " + overlay.total
                      : overlay.total + " binds"
                color: Theme.foregroundDim
                font.pixelSize: 15
            }
        }

        Flickable {
            id: flick
            anchors {
                top: header.bottom; topMargin: 22
                bottom: footer.top; bottomMargin: 8
                left: parent.left; right: parent.right
            }
            clip: true
            contentWidth: width
            contentHeight: cols.height
            boundsBehavior: Flickable.StopAtBounds
            // Only grab presses when there is something to scroll; otherwise
            // clicks fall through to the dim, so empty space closes the sheet.
            interactive: contentHeight > height

            // While scrollable the Flickable takes presses: empty space
            // inside it still closes (cards swallow their own clicks).
            MouseArea {
                width: flick.contentWidth
                height: Math.max(flick.contentHeight, flick.height)
                onClicked: overlay.controller.close()
            }

            Row {
                id: cols
                spacing: 20
                readonly property real colWidth:
                    (flick.width - spacing * (overlay.colCount - 1)) / overlay.colCount

                Repeater {
                    model: overlay.columns
                    delegate: Column {
                        id: column
                        required property var modelData
                        width: cols.colWidth
                        spacing: 20

                        Repeater {
                            model: column.modelData
                            delegate: Rectangle {
                                id: card
                                required property var modelData
                                width: column.width
                                height: cardBody.implicitHeight + 24
                                color: Theme.surface
                                border.width: 1
                                border.color: Theme.border
                                radius: Config.workspaceChips.radius

                                // Clicking a card is not "outside": swallow it.
                                MouseArea { anchors.fill: parent }

                                Column {
                                    id: cardBody
                                    x: 16
                                    y: 14
                                    width: card.width - 32

                                    Text {
                                        width: parent.width
                                        bottomPadding: 8
                                        textFormat: Text.StyledText
                                        text: KB.highlight(card.modelData.name.toUpperCase(), overlay.query, overlay.accent)
                                        color: Theme.warning
                                        elide: Text.ElideRight
                                        font.pixelSize: 13
                                        font.bold: true
                                        font.letterSpacing: 1.2
                                    }

                                    Repeater {
                                        model: card.modelData.rows
                                        delegate: Item {
                                            id: bindRow
                                            required property var modelData
                                            width: cardBody.width
                                            height: 28

                                            Text {
                                                anchors {
                                                    left: parent.left
                                                    right: keycaps.left; rightMargin: 12
                                                    verticalCenter: parent.verticalCenter
                                                }
                                                textFormat: Text.StyledText
                                                text: KB.highlight(bindRow.modelData.label, overlay.query, overlay.accent)
                                                color: Theme.foreground
                                                elide: Text.ElideRight
                                                font.pixelSize: 15
                                            }
                                            Row {
                                                id: keycaps
                                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                                spacing: 4
                                                Repeater {
                                                    model: bindRow.modelData.keys
                                                    delegate: Rectangle {
                                                        id: cap
                                                        required property string modelData
                                                        width: Math.max(24, capText.implicitWidth + 14)
                                                        height: 22
                                                        radius: 6
                                                        color: Theme.surfaceAlt
                                                        border.width: 1
                                                        border.color: Theme.border
                                                        Text {
                                                            id: capText
                                                            anchors.centerIn: parent
                                                            text: cap.modelData
                                                            color: overlay.mods.indexOf(cap.modelData) >= 0
                                                                   ? Theme.accent : Theme.foreground
                                                            font.family: "monospace"
                                                            font.pixelSize: 13
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Text {
            anchors.centerIn: flick
            visible: overlay.shown.length === 0
            text: overlay.total === 0 ? "No binds found in the niri config." : "No bind matches."
            color: Theme.foregroundDim
            font.pixelSize: 18
        }

        Text {
            id: footer
            anchors { bottom: parent.bottom; left: parent.left }
            text: "type to filter · Esc clear / close"
            color: Theme.foregroundDim
            font.pixelSize: 14
        }
    }
}
