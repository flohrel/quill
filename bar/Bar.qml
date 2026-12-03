import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.config     // qmllint disable import
import qs.services   // qmllint disable import
import "pills"
import "overlays"
import "notifications"

// Per-output bar: transparent window, three floating pills, one overlay
// coordinator, three overlay surfaces. Exclusive zone reserves the pill strip.
PanelWindow {
    id: bar
    required property var modelData
    screen: modelData

    anchors { top: true; left: true; right: true }
    implicitHeight: Config.shape.edgeGap + Config.shape.barHeight
    exclusiveZone: Config.shape.edgeGap + Config.shape.barHeight
    color: "transparent"

    OverlayController { id: overlay }

    // Volume layers (#22) must run from launch, not from the first time a
    // volume view opens: new streams start at their app's level, outside
    // changes are read back, and the `audio` IPC target is live. A singleton
    // starts on first reference, so reference it here.
    readonly property bool _volumeLayersLive: VolumeService.masterLevel >= 0

    // `qs ipc call power toggle`: the power overlay on the targeted output.
    // Referencing the singleton here also starts it, so the IPC target is live
    // from launch.
    Connections {
        target: PowerMenuService
        function onToggleRequested(screenName) {
            if (screenName === bar.modelData.name) overlay.toggle("power")
        }
    }

    // `qs ipc call cheatsheet toggle`: the keybind cheatsheet (#15) on the
    // targeted output.
    Connections {
        target: KeybindService
        function onToggleRequested(screenName) {
            if (screenName === bar.modelData.name) overlay.toggle("keybinds")
        }
    }

    // `qs ipc call notifications toggleHistory`: the history panel (#4) on
    // the targeted output.
    Connections {
        target: NotificationService
        function onHistoryToggleRequested(screenName) {
            if (screenName === bar.modelData.name) overlay.toggle("history")
        }
    }

    // Caffeine: while CaffeineService.active, hold an idle inhibitor on this
    // always-visible bar surface. niri then reports the seat inhibited and stops
    // its ext-idle-notify-v1 stream, so swayidle's dim/lock/power-off timeouts
    // pause. One inhibitor per output (harmless): any visible bar inhibits the seat.
    IdleInhibitor {
        window: bar
        enabled: CaffeineService.active
    }

    // While an overlay is open its catcher masks out the bar band, so clicks
    // on blank bar space land on this window — keep them dismissing.
    MouseArea {
        anchors.fill: parent
        enabled: overlay.isOpen
        onClicked: overlay.close()
    }

    // Pill strip, floating below the top edge.
    Item {
        id: strip
        anchors {
            top: parent.top; left: parent.left; right: parent.right
            topMargin: Config.shape.edgeGap
            leftMargin: Config.shape.edgeGap
            rightMargin: Config.shape.edgeGap
        }
        height: Config.shape.barHeight

        WorkspacesPill {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            screen: bar.modelData
        }
        ClockPill {
            id: clock
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            controller: overlay
        }
        // Now-playing pill (#24), right of the clock. Its room runs up to the
        // leftmost visible right-hand pill; list every right-hand pill here.
        readonly property var rightPills: [tray, controls]
        readonly property real rightEdge: rightPills
            .filter(p => p.visible && p.width > 0)
            .reduce((m, p) => Math.min(m, p.x), width)
        Loader {
            id: mediaLoader
            active: Config.modules.media
            anchors.left: clock.right
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: MediaPill {
                controller: overlay
                room: strip.rightEdge - (clock.x + clock.width) - 16
            }
        }
        ControlsPill {
            id: controls
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            controller: overlay
        }
        TrayPill {
            id: tray
            anchors.right: controls.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            controller: overlay
        }
    }

    // Overlay surfaces (each its own fullscreen catcher window).
    CalendarOverlay      { controller: overlay; barScreen: bar.modelData }
    ControlCenterOverlay { controller: overlay; barScreen: bar.modelData }
    PowerOverlay         { controller: overlay; barScreen: bar.modelData }
    KeybindOverlay       { controller: overlay; barScreen: bar.modelData }
    NetworkPopup         { controller: overlay; barScreen: bar.modelData }
    BluetoothPopup       { controller: overlay; barScreen: bar.modelData }
    BatteryPopup         { controller: overlay; barScreen: bar.modelData }
    NotificationHistory  { controller: overlay; barScreen: bar.modelData }
    // Media popup (#24), only when the media pill exists.
    LazyLoader {
        active: Config.modules.media
        MediaPopup { controller: overlay; barScreen: bar.modelData; anchorX: strip.x + mediaLoader.x }
    }
    // Outside-click dismissal for the tray context menu (which is a popup of
    // the bar itself, not a fullscreen window like the surfaces above).
    TrayCatcher          { controller: overlay; barScreen: bar.modelData }
    // Notification popups (#14): only the focused output's bar shows the stack.
    NotificationPopups   { controller: overlay; barScreen: bar.modelData }
}
