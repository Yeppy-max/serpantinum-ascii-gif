import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import qs.sdk
import qs.reusables

// The look of one widget. It stands on the other half of the screen, so that you see what changes.
// A click beside it or Escape closes it.
PluginWindow {
    id: root

    readonly property var host: plugin.main
    readonly property string widgetId: host.stylingFor
    readonly property var look: host.look(widgetId)
    // The colour picker counts itself in here while it is open
    property int openModalCount: 0

    function set(key, value) {
        host.setLook(widgetId, key, value);
    }

    layer: "overlay"
    exclusiveZone: -1
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    function leave() {
        characters.keep();
        root.close();
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.leave()
    }

    Item {
        focus: true
        Keys.onEscapePressed: root.leave()
    }

    PluginCard {
        id: card

        readonly property real side: root.plugin.s(60)

        width: Math.min(root.plugin.s(600), root.width - 2 * root.plugin.s(16))
        height: Math.min(content.implicitHeight + root.plugin.s(32), root.height - root.plugin.s(80))
        x: root.host.stylingLeft ? side : root.width - width - side
        anchors.verticalCenter: parent.verticalCenter
        baseColor: root.plugin.theme.base

        MouseArea { anchors.fill: parent }

        Flickable {
            anchors.fill: parent
            anchors.margins: root.plugin.s(16)
            contentHeight: content.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ColumnLayout {
                id: content
                width: parent.width
                spacing: root.plugin.s(12)

                PluginText {
                    text: root.plugin.t("style")
                    font.bold: true
                    font.pixelSize: root.plugin.s(16)
                }

                SettingsBlob {
                    Row_ {
                        title: root.plugin.t("fill")
                        description: root.plugin.t("fill_desc")

                        PluginSwitch {
                            checked: root.look.fill
                            onToggled: on => root.set("fill", on)
                        }
                    }

                    Row_ {
                        title: root.plugin.t("corner")

                        Amount {
                            key: "corner"
                            to: 80
                            stepSize: 2
                        }
                    }

                    Row_ {
                        title: root.plugin.t("glow")
                        description: root.plugin.t("glow_desc")

                        Amount {
                            key: "glow"
                            to: 1
                            stepSize: 0.05
                        }
                    }

                    Row_ {
                        title: root.plugin.t("own_color")
                        description: root.plugin.t("own_color_desc")

                        Rectangle {
                            id: swatch
                            width: root.plugin.s(56)
                            height: root.plugin.s(30)
                            radius: root.plugin.theme.borderRadius / 2
                            color: root.look.color

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    picker.title = root.plugin.t("own_color");
                                    picker.openWith(swatch.color);
                                }
                            }
                        }
                    }

                    Row_ {
                        title: root.plugin.t("own_here")
                        description: root.plugin.t("own_here_desc")

                        PluginInput {
                            id: characters

                            width: root.plugin.s(160)
                            text: root.look.characters
                            placeholderText: root.plugin.setting("characters", "") || ".:-=+*#%@"

                            // The widget follows as soon as the typing pauses
                            function keep() {
                                typing.stop();
                                if (text !== root.look.characters) root.set("characters", text);
                            }
                            onTextEdited: typing.restart()
                            onAccepted: keep()
                            onCleared: keep()
                            onHasFocusChanged: if (!hasFocus) keep()

                            Timer {
                                id: typing
                                interval: 700
                                onTriggered: characters.keep()
                            }
                        }
                    }
                }

                SettingsBlob {
                    Row_ {
                        title: root.plugin.t("plays")

                        PluginDropdown {
                            id: plays
                            options: ["always", "hover", "music", "never"].map(name => root.plugin.t("plays_" + name))
                            values: ["always", "hover", "music", "never"]
                            onValueChanged: index => root.set("plays", values[index])

                            Binding {
                                target: plays
                                property: "currentIndex"
                                value: Math.max(0, plays.values.indexOf(root.look.plays))
                            }
                        }
                    }

                    Row_ {
                        title: root.plugin.t("speed")

                        Amount {
                            key: "speed"
                            from: 25
                            to: 300
                            stepSize: 25
                        }
                    }

                    Row_ {
                        title: root.plugin.t("every")
                        description: root.plugin.t("every_desc")

                        PluginNumber {
                            id: every
                            from: 0
                            to: 240
                            stepSize: 5
                            suffix: " min"
                            onTriggered: root.set("every", value)

                            Binding {
                                target: every
                                property: "value"
                                value: root.look.every
                            }
                        }
                    }

                    Row_ {
                        title: root.plugin.t("typed")
                        description: root.plugin.t("typed_desc")

                        PluginSwitch {
                            checked: root.look.typed
                            onToggled: on => root.set("typed", on)
                        }
                    }
                }

                PluginText {
                    Layout.fillWidth: true
                    visible: root.look.plays === "music" && !root.plugin.permissions.has("media")
                    wrapMode: Text.WordWrap
                    text: root.plugin.t("no_media")
                }
            }
        }
    }

    ColorPickerPopup {
        id: picker
        rootObj: root
        focus: true
        onOpened: forceActiveFocus()
        onColorSelected: color => root.set("color", String(color).slice(0, 7))
    }

    component Row_: SettingsRow {
        searchable: false
    }

    // A slider that keeps its value here. While it is dragged, the widget follows.
    component Amount: PluginSlider {
        id: amount

        property string key: ""

        width: root.plugin.s(160)
        from: 0
        Binding {
            target: amount
            property: "value"
            value: root.look[amount.key]
            when: !amount.isDragging
        }
        property real wish: from
        function keep() {
            root.set(key, Math.round(wish * 100) / 100);
        }
        onMoved: to => {
            wish = to;
            if (!isDragging) keep();
        }
        onDragFinished: keep()
    }
}
