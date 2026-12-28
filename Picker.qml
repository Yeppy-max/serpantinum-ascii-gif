import QtQuick
import Quickshell.Wayland
import qs.sdk
import qs.reusables

// The shell's own file picker, over the whole screen. Escape or a click beside it closes it.
PluginWindow {
    id: root

    layer: "overlay"
    exclusiveZone: -1
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(root.plugin.theme.crust, 0.45)

        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }

    FilePicker {
        id: picker

        rootObj: root
        titleText: root.plugin.t("picker_title")
        nameFilters: ["*.gif", "*.mp4", "*.webm", "*.mkv", "*.mov", "*.avi", "*.m4v"]
        onFileSelected: path => root.plugin.main.picked(path)
        onClosed: root.close()
    }

    Component.onCompleted: Qt.callLater(() => picker.openWithOptionalPath(root.plugin.main.fileOf(root.plugin.main.pickingFor)))
}
