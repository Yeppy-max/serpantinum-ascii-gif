import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import qs.sdk

Widget {
    id: root

    property string widgetId: ""

    // Settings of this widget
    property int columns: 80
    property string charset: "detailed"
    property string tint: "original"
    property bool showCard: true
    property bool invertTones: false
    property int startAt: 0
    property int seconds: 10

    readonly property var host: plugin ? plugin.main : null
    readonly property string file: host && !previewMode && widgetId !== "" ? host.fileOf(widgetId) : ""
    readonly property var result: host && file !== "" ? host.results[widgetId] : undefined
    readonly property bool busy: result ? result.busy : false
    readonly property string error: result ? result.error : ""
    readonly property string gif: result && error === "" ? result.gif : ""
    readonly property bool tinted: tint !== "original"
    readonly property color tintColor: tinted && plugin ? plugin.theme[tint] : "white"

    // On the card of a light theme the dark parts of the picture have to be the full ones
    readonly property bool lightCard: showCard && plugin ? plugin.theme.surface0.hslLightness > 0.5 : false

    // A tinted GIF is made in white and coloured here, so it follows the theme without a new conversion.
    readonly property var options: [
        "--columns", String(columns),
        "--set", charset === "own" ? "classic" : charset,
        "--characters=" + (charset === "own" && plugin ? plugin.setting("characters", "") : ""),
        "--start", String(startAt),
        "--seconds", String(seconds)
    ].concat(invertTones ? ["--invert"] : [], lightCard ? ["--light"] : [])
    readonly property var request: [file, options, tinted, plugin ? plugin.permissions.has("exec") : false]

    minWidth: 120
    minHeight: 70
    maxHeight: 2000

    onRequestChanged: settle.restart()

    // Waits until a number stops changing before converting again
    Timer {
        id: settle
        interval: 400
        onTriggered: {
            if (root.file !== "") root.host.convert(root.widgetId, root.file, root.options.concat(["--color", root.tinted ? "#ffffff" : "original"]));
        }
    }

    function save() {
        const color = tinted ? hex(tintColor) : "original";
        const background = showCard ? hex(plugin.theme.surface0) : "none";
        host.save(file, options.concat(["--color", color, "--background", background]));
    }

    function hex(color) {
        const two = part => Math.round(part * 255).toString(16).padStart(2, "0");
        return "#" + two(color.r) + two(color.g) + two(color.b);
    }

    HoverHandler {
        id: hover
        enabled: !root.previewMode && !root.editing
    }

    PluginCard {
        anchors.fill: parent
        visible: root.showCard || root.gif === ""
    }

    AnimatedImage {
        id: picture
        anchors.fill: parent
        anchors.margins: root.showCard && root.plugin ? root.plugin.s(10) : 0
        source: root.gif !== "" ? "file://" + root.gif.split("/").map(encodeURIComponent).join("/") : ""
        fillMode: Image.PreserveAspectFit
        playing: root.visible
        cache: false
        mipmap: true
        visible: !root.tinted
    }

    MultiEffect {
        anchors.fill: picture
        source: picture
        visible: root.tinted && root.gif !== ""
        colorization: 1
        colorizationColor: root.tintColor
    }

    // No file yet, or something went wrong
    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - 20
        spacing: 6
        visible: root.gif === "" && !root.busy

        PluginIcon {
            Layout.alignment: Qt.AlignHCenter
            text: root.error !== "" ? "󰀦" : "󰵸"
            font.pixelSize: Math.min(44, root.height * 0.25)
        }

        PluginText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 4
            elide: Text.ElideRight
            text: !root.plugin ? "" : root.error !== "" ? root.plugin.t("err_" + root.error) : root.plugin.t("choose")
        }

        PluginText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            visible: root.height > 130 && root.error === ""
            opacity: 0.7
            text: root.plugin ? root.plugin.t("choose_hint") : ""
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.gif === "" && !root.busy && !root.previewMode && !root.editing
        cursorShape: Qt.PointingHandCursor
        onClicked: root.host.pick(root.widgetId)
    }

    // Converting: a line of characters that fills up
    PluginCard {
        anchors.centerIn: parent
        width: progress.implicitWidth + 24
        height: progress.implicitHeight + 16
        visible: root.busy && root.width > width
        baseColor: root.plugin ? root.plugin.theme.surface1 : "transparent"

        PluginText {
            id: progress

            property int step: 0

            anchors.centerIn: parent
            text: (root.plugin ? root.plugin.t("converting") : "") + " " + ".:-=+*#%@".charAt(step)

            Timer {
                interval: 150
                repeat: true
                running: root.busy && root.visible
                onTriggered: progress.step = (progress.step + 1) % 9
            }
        }
    }

    Row {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 8
        spacing: 6
        visible: hover.hovered && root.gif !== ""

        PluginIconButton {
            icon: "󰈔"
            accentColor: root.plugin ? root.plugin.theme.surface1 : "transparent"
            onClicked: root.host.pick(root.widgetId)
        }

        PluginIconButton {
            icon: "󰆓"
            accentColor: root.plugin ? root.plugin.theme.surface1 : "transparent"
            onClicked: root.save()
        }
    }
}
