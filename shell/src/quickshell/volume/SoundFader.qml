import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import "../"

Rectangle {
    id: strip

    required property string label
    required property string accessibleLabel
    required property var node
    required property color ink
    required property color base
    property string detail: ""
    property bool master: false
    readonly property real level: node && node.audio ? Math.round(node.audio.volume * 100) : 0
    readonly property bool muted: !!(node && node.audio && node.audio.muted)
    readonly property bool adjustable: !!(node && node.audio)
    readonly property color dim: Qt.alpha(ink, 0.66)

    signal levelAdjusted(real volume)
    signal muteToggled()

    function s(value) {
        return Scaler.s(value);
    }

    color: Qt.alpha(Qt.tint(base, Qt.alpha(ink, 0.06)), 0.40)
    radius: strip.s(6)
    border.color: Qt.alpha(ink, 0.19)
    clip: true

    Rectangle {
        visible: strip.master
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: strip.s(2)
        anchors.rightMargin: strip.s(2)
        height: strip.s(3)
        radius: strip.s(2)
        color: strip.ink
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: strip.s(10)
        spacing: strip.s(5)

        Item {
            id: trackLabel

            Layout.fillWidth: true
            Layout.preferredHeight: strip.s(17)
            Controls.ToolTip.visible: trackHover.hovered && (title.truncated || strip.detail !== "")
            Controls.ToolTip.delay: 450
            Controls.ToolTip.text: strip.detail !== "" ? strip.accessibleLabel + "\n" + strip.detail : strip.accessibleLabel

            Text {
                id: title

                anchors.fill: parent
                text: strip.label
                color: strip.ink
                font.family: "monospace"
                font.pixelSize: strip.s(12)
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }

            HoverHandler {
                id: trackHover
            }

        }

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: strip.adjustable ? strip.level + "%" : "—"
            color: strip.muted ? strip.dim : strip.ink
            font.family: "monospace"
            font.pixelSize: strip.s(14)
        }

        Item {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillHeight: true
            Layout.minimumHeight: strip.s(78)
            Layout.preferredWidth: strip.s(70)

            ColumnLayout {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.topMargin: strip.s(6)
                anchors.bottomMargin: strip.s(6)
                spacing: strip.s(0)

                Text {
                    text: "HI -"
                    color: strip.dim
                    font.family: "monospace"
                    font.pixelSize: strip.s(9)
                }

                Item {
                    Layout.fillHeight: true
                }

                Text {
                    text: "   -"
                    color: strip.dim
                    font.family: "monospace"
                    font.pixelSize: strip.s(9)
                }

                Item {
                    Layout.fillHeight: true
                }

                Text {
                    text: "LO -"
                    color: strip.dim
                    font.family: "monospace"
                    font.pixelSize: strip.s(9)
                }

            }

            Controls.Slider {
                id: fader

                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.leftMargin: strip.s(21)
                width: strip.s(30)
                orientation: Qt.Vertical
                padding: strip.s(6)
                from: 0
                to: 100
                stepSize: 1
                snapMode: Controls.Slider.SnapAlways
                live: true
                enabled: strip.adjustable
                value: strip.level
                Accessible.name: strip.accessibleLabel
                onMoved: strip.levelAdjusted(value)

                background: Rectangle {
                    x: (fader.width - width) / 2
                    y: fader.topPadding + strip.s(5)
                    width: strip.s(5)
                    height: Math.max(0, fader.availableHeight - strip.s(10))
                    radius: width / 2
                    color: Qt.alpha(strip.ink, strip.adjustable ? 0.28 : 0.13)
                }

                handle: Rectangle {
                    width: strip.s(25)
                    height: strip.s(13)
                    x: (fader.width - width) / 2
                    y: fader.topPadding + fader.visualPosition * (fader.availableHeight - height)
                    radius: strip.s(2)
                    color: Qt.tint(strip.base, Qt.alpha(strip.ink, strip.adjustable ? (strip.muted ? 0.58 : 0.86) : 0.34))
                    border.width: 1
                    border.color: fader.visualFocus ? strip.ink : Qt.alpha(strip.ink, 0.42)
                    opacity: fader.enabled ? 1 : 0.52

                    Column {
                        anchors.centerIn: parent
                        spacing: strip.s(2)

                        Repeater {
                            model: 3

                            Rectangle {
                                width: strip.s(16)
                                height: strip.s(1)
                                color: Qt.alpha(strip.base, 0.32)
                            }

                        }

                    }

                }

            }

        }

        Controls.Button {
            id: muteButton

            Layout.alignment: Qt.AlignHCenter
            enabled: strip.adjustable
            checkable: true
            checked: strip.muted
            text: strip.muted ? "Unmute" : "Mute"
            font.family: "monospace"
            font.pixelSize: strip.s(11)
            leftPadding: strip.s(9)
            rightPadding: strip.s(9)
            topPadding: strip.s(5)
            bottomPadding: strip.s(5)
            Accessible.name: (strip.muted ? "Unmute " : "Mute ") + strip.accessibleLabel
            onClicked: strip.muteToggled()

            background: Rectangle {
                radius: strip.s(5)
                color: strip.muted ? strip.ink : muteButton.hovered ? Qt.alpha(strip.ink, 0.09) : "transparent"
                border.color: Qt.alpha(strip.ink, muteButton.visualFocus ? 0.85 : 0.24)
            }

            contentItem: Text {
                text: muteButton.text
                font: muteButton.font
                color: strip.muted ? strip.base : muteButton.enabled ? strip.ink : strip.dim
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }

        }

    }

}
