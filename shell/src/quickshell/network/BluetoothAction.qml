import QtQuick
import QtQuick.Controls

Button {
    id: control

    required property color ink
    required property color surface
    property bool emphasis: false

    font.family: "monospace"
    font.pixelSize: 12
    leftPadding: 10
    rightPadding: 10
    topPadding: 7
    bottomPadding: 7
    implicitHeight: 34
    opacity: enabled ? 1 : 0.48

    background: Rectangle {
        radius: 5
        color: control.emphasis ? control.ink : control.hovered || control.down ? Qt.alpha(control.ink, 0.14) : Qt.alpha(control.surface, 0.64)
        border.width: 1
        border.color: Qt.alpha(control.ink, control.visualFocus ? 0.9 : 0.28)
    }

    contentItem: Text {
        text: control.text
        font: control.font
        color: control.emphasis ? control.surface : control.ink
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
    }

}
