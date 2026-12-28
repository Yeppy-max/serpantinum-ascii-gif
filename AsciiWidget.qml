import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell.Widgets
import qs.sdk

Widget {
    id: root

    property string widgetId: ""

    // Settings of this widget, in the editor
    property int columns: 80
    property string charset: "detailed"
    property string tint: "original"
    property bool showCard: true
    property bool invertTones: false
    property int startAt: 0
    property int seconds: 10

    readonly property var host: plugin ? plugin.main : null
    // The others, in the panel of the plugin
    readonly property var look: host && !previewMode ? host.look(widgetId) : ({ fill: false, corner: 0, glow: 0, speed: 100, plays: "always", every: 0, typed: false, color: "#ffffff", characters: "" })

    readonly property string file: host && !previewMode && widgetId !== "" ? host.fileOf(widgetId) : ""
    readonly property var result: host && file !== "" ? host.results[widgetId] : undefined
    readonly property bool busy: result ? result.busy : false
    readonly property string error: result ? result.error : ""
    readonly property string gif: result && error === "" ? result.gif : ""

    // "blend" and "rainbow" lie over the characters, all others are one colour
    readonly property bool tinted: tint !== "original"
    readonly property bool blended: tint === "blend" || tint === "rainbow"
    readonly property color tintColor: !plugin || !tinted ? "white" : tint === "own" ? look.color : blended ? plugin.theme.mauve : plugin.theme[tint]
    readonly property var blend: !plugin ? ["white"] : tint === "rainbow"
        ? [plugin.theme.red, plugin.theme.peach, plugin.theme.green, plugin.theme.teal, plugin.theme.blue, plugin.theme.mauve]
        : [plugin.theme.mauve, plugin.theme.blue]

    // On the card of a light theme the dark parts of the picture have to be the full ones
    readonly property bool lightCard: showCard && plugin ? plugin.theme.surface0.hslLightness > 0.5 : false

    readonly property string characters: charset !== "own" || !plugin ? "" : look.characters !== "" ? look.characters : plugin.setting("characters", "")

    // A tinted GIF is made in white and coloured here, so it follows the theme without a new conversion.
    readonly property var options: [
        "--columns", String(columns),
        "--set", charset === "own" ? "classic" : charset,
        "--characters=" + characters,
        "--start", String(startAt),
        "--seconds", String(seconds)
    ].concat(invertTones ? ["--invert"] : [], lightCard ? ["--light"] : [])
    readonly property var request: [file, options, tinted, plugin ? plugin.permissions.has("exec") : false]

    // Stopped by hand, until the next click
    property bool stopped: false
    readonly property bool music: plugin && plugin.media ? plugin.media.playing : true
    readonly property bool moving: !stopped && (look.plays === "hover" ? hover.hovered : look.plays === "music" ? music : look.plays !== "never")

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

    Timer {
        interval: Math.max(1, root.look.every) * 60000
        repeat: true
        running: root.look.every > 0 && root.file !== "" && root.visible && !root.editing && !root.stopped
        onTriggered: root.host.turn(root.widgetId, false, false)
    }

    // The saved GIF has one colour for all characters, so a blend is saved in its first one
    function save() {
        const color = tinted ? hex(blended ? blend[0] : tintColor) : "original";
        const background = showCard ? hex(plugin.theme.surface0) : "none";
        host.save(file, options.concat(["--color", color, "--background", background, "--speed", String(look.speed / 100)]));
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
        id: card
        anchors.fill: parent
        visible: root.showCard || root.gif === ""

        // Its corners go around those of the picture
        Binding {
            target: card
            property: "radius"
            value: frame.round + frame.anchors.margins
            when: root.look.corner > 0
        }
    }

    Item {
        id: frame

        anchors.fill: parent
        anchors.margins: root.showCard && root.plugin && !root.look.fill ? root.plugin.s(10) : 0
        visible: root.gif !== ""

        // How much of it has been written, from the top
        property real written: 1
        readonly property real edge: Math.ceil(written * height)
        readonly property real round: root.plugin ? Math.min(root.plugin.s(root.look.corner), height / 2, width / 2) : 0

        NumberAnimation {
            id: writing
            target: frame
            property: "written"
            from: 0
            to: 1
            duration: 900
        }

        // Light around the characters: the same picture once more, blurred, behind it
        MultiEffect {
            anchors.fill: parent
            source: cut
            visible: root.look.glow > 0
            opacity: Math.min(1, root.look.glow * 1.4)
            blurEnabled: true
            blur: 1
            blurMax: 40
            blurMultiplier: 0.4 + root.look.glow
            brightness: 0.25 * root.look.glow
            autoPaddingEnabled: true
        }

        ClippingRectangle {
            id: cut

            width: parent.width
            height: frame.edge
            color: "transparent"
            radius: frame.round

            Item {
                width: frame.width
                height: frame.height

                AnimatedImage {
                    id: picture
                    anchors.fill: parent
                    source: root.gif !== "" ? "file://" + root.gif.split("/").map(encodeURIComponent).join("/") : ""
                    fillMode: root.look.fill ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    playing: root.visible
                    paused: !root.moving
                    speed: root.look.speed / 100
                    cache: false
                    mipmap: true
                    visible: !root.tinted
                    layer.enabled: root.blended
                    onStatusChanged: if (status === Image.Ready && root.look.typed && !root.editing) writing.restart()
                }

                MultiEffect {
                    anchors.fill: parent
                    source: picture
                    visible: root.tinted && !root.blended
                    colorization: 1
                    colorizationColor: root.tintColor
                }

                // The colours run from corner to corner, and only the characters let them through
                Item {
                    id: colours
                    anchors.fill: parent
                    visible: false
                    layer.enabled: root.blended

                    Rectangle {
                        readonly property real side: Math.hypot(parent.width, parent.height)
                        anchors.centerIn: parent
                        width: side
                        height: side
                        rotation: -Math.atan2(parent.width, parent.height) * 180 / Math.PI
                        gradient: Gradient {
                            GradientStop { position: 0.08; color: root.blend[0] }
                            GradientStop { position: 0.26; color: root.blend[Math.min(1, root.blend.length - 2)] }
                            GradientStop { position: 0.44; color: root.blend.length > 2 ? root.blend[2] : Qt.tint(root.blend[0], Qt.alpha(root.blend[root.blend.length - 1], 0.4)) }
                            GradientStop { position: 0.6; color: root.blend.length > 2 ? root.blend[3] : Qt.tint(root.blend[0], Qt.alpha(root.blend[root.blend.length - 1], 0.6)) }
                            GradientStop { position: 0.76; color: root.blend.length > 2 ? root.blend[4] : root.blend[root.blend.length - 1] }
                            GradientStop { position: 0.92; color: root.blend[root.blend.length - 1] }
                        }
                    }
                }

                MultiEffect {
                    anchors.fill: parent
                    source: colours
                    visible: root.blended
                    maskEnabled: true
                    maskSource: picture
                    maskThresholdMin: 0.4
                    maskSpreadAtMin: 0.4
                }
            }
        }

        // The line that is being written
        Rectangle {
            y: frame.edge
            width: parent.width
            height: root.plugin ? root.plugin.s(3) : 3
            color: root.tinted ? root.tintColor : root.plugin ? root.plugin.theme.text : "white"
            visible: writing.running && frame.edge < frame.height
        }
    }

    // No file yet, or something went wrong
    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - 20
        spacing: 6
        visible: root.gif === "" && !root.busy
        // On a narrow widget the buttons lie over the text
        opacity: buttons.visible && root.width < 260 ? 0.15 : 1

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

    // A click chooses the first file, and later stops the GIF and lets it go on
    MouseArea {
        anchors.fill: parent
        enabled: !root.busy && !root.previewMode && !root.editing
        cursorShape: root.gif === "" ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (root.gif === "") root.host.pick(root.widgetId);
            else root.stopped = !root.stopped;
        }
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

    // Two rows on a narrow widget. They stay when a file cannot be shown, so that you can go on to another.
    Grid {
        id: buttons

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 8
        spacing: 6
        columns: root.width < 260 ? 3 : 6
        layoutDirection: Qt.RightToLeft
        visible: hover.hovered && root.file !== ""

        component Tool: PluginIconButton {
            accentColor: root.plugin ? root.plugin.theme.surface1 : "transparent"
        }

        Tool {
            icon: "󰏘"
            onClicked: {
                const middle = root.mapToItem(null, root.width / 2, 0).x;
                const all = root.Window.window ? root.Window.window.width : 0;
                root.host.style(root.widgetId, middle > all / 2);
            }
        }

        Tool {
            icon: "󰆓"
            enabled: root.gif !== ""
            opacity: enabled ? 1 : 0.4
            onClicked: root.save()
        }

        Tool {
            icon: "󰈔"
            onClicked: root.host.pick(root.widgetId)
        }

        Tool {
            icon: "󰒭"
            onClicked: root.host.turn(root.widgetId, false, true)
        }

        Tool {
            icon: root.stopped ? "󰐊" : "󰏤"
            onClicked: root.stopped = !root.stopped
        }

        Tool {
            icon: "󰒮"
            onClicked: root.host.turn(root.widgetId, true, true)
        }
    }
}
