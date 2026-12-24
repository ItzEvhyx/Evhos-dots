import QtQuick
import QtQuick.Layouts
import "../"
import "../reusables"

FillButton {
    id: card

    required property string label
    required property string glyph
    required property string info
    required property color ink
    required property color surface

    buttonText: ""
    buttonIcon: ""
    horizontalPadding: 10
    cornerRadius: 11
    fillDuration: 600
    accentColor: card.ink
    baseColor: card.surface
    hoverColor: Qt.tint(card.surface, Qt.alpha(card.ink, 0.12))
    bgOpacity: 0.92
    textColor: card.ink
    filledTextColor: card.surface
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: "Hold to connect to " + card.label + ", " + card.info
    Accessible.onPressAction: card.beginCharge()

    component RadioLabel: Item {
        required property color textInk

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: card.horizontalPadding
            anchors.rightMargin: card.horizontalPadding
            spacing: 8

            Text {
                text: card.glyph
                font.family: ThemeBackend.iconFont
                font.pixelSize: 15
                color: textInk
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    Layout.fillWidth: true
                    text: card.label
                    elide: Text.ElideRight
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: textInk
                }
                Text {
                    text: card.info
                    font.family: "monospace"
                    font.pixelSize: 10
                    color: Qt.alpha(textInk, 0.76)
                }
            }
        }
    }

    RadioLabel {
        anchors.fill: parent
        textInk: card.ink
    }

    Item {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: card.width * card.fillLevel
        visible: width > 0
        clip: true

        RadioLabel {
            width: card.width
            height: card.height
            textInk: card.surface
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: card.effectiveRadius
        color: "transparent"
        border.color: Qt.alpha(card.ink, card.activeFocus ? 0.85 : 0.36)
    }
}
