import QtQuick
import QtQuick.Shapes
import "../"

Item {
    id: mascot

    required property real expansion
    implicitWidth: Scaler.s(76)
    height: width * 56 / 76
    readonly property color eyeColor: "#fff8ff"
    readonly property var expressions: [
        { openness: 1, smile: false, duration: 2400 },
        { openness: 0.14, smile: false, duration: 120 },
        { openness: 1, smile: false, duration: 1700 },
        { openness: 0.42, smile: false, duration: 640 },
        { openness: 1, smile: false, duration: 1900 },
        { openness: 0, smile: true, duration: 1150 },
        { openness: 1, smile: false, duration: 950 },
        { openness: 0.14, smile: false, duration: 125 }
    ]
    property int expressionIndex: 0
    readonly property var expression: expressions[expressionIndex]

    Timer {
        interval: mascot.expression.duration
        repeat: true
        running: mascot.visible
        onTriggered: mascot.expressionIndex = (mascot.expressionIndex + 1) % mascot.expressions.length
    }

    Shape {
        anchors.fill: parent
        opacity: Math.max(0, (mascot.expansion - 0.35) / 0.65)
        visible: opacity > 0
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            id: headOutline
            readonly property real edge: Math.round(Scaler.s(1))
            fillColor: NachtCalendar.accent
            strokeColor: NachtCalendar.accent
            strokeWidth: 2 * edge
            capStyle: ShapePath.RoundCap
            startX: edge
            startY: mascot.height

            PathLine { x: headOutline.edge; y: mascot.height * 0.62 }
            PathCubic {
                x: mascot.width / 2; y: headOutline.edge
                control1X: headOutline.edge; control1Y: mascot.height * 0.24
                control2X: mascot.width * 0.20; control2Y: headOutline.edge
            }
            PathCubic {
                x: mascot.width - headOutline.edge; y: mascot.height * 0.62
                control1X: mascot.width * 0.80; control1Y: headOutline.edge
                control2X: mascot.width - headOutline.edge; control2Y: mascot.height * 0.24
            }
            PathLine { x: mascot.width - headOutline.edge; y: mascot.height }
        }
    }

    Row {
        id: eyes
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -Scaler.s(2) * mascot.expansion
        spacing: Scaler.s(4)
        scale: 1 + 0.68 * mascot.expansion

        Repeater {
            model: 2
            delegate: Item {
                width: Scaler.s(8)
                height: Scaler.s(12)

                Rectangle {
                    anchors.centerIn: parent
                    width: Scaler.s(5.5)
                    height: Scaler.s(10.5) * mascot.expression.openness
                    radius: width / 2
                    color: mascot.eyeColor
                    opacity: mascot.expression.smile ? 0 : 1
                    Behavior on height { NumberAnimation { duration: 100; easing.type: Easing.InOutSine } }
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                }

                Shape {
                    anchors.fill: parent
                    opacity: mascot.expression.smile ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: mascot.eyeColor
                        strokeWidth: Scaler.s(1.8)
                        capStyle: ShapePath.RoundCap
                        startX: Scaler.s(1)
                        startY: Scaler.s(8)
                        PathQuad {
                            x: Scaler.s(7); y: Scaler.s(8)
                            controlX: Scaler.s(4); controlY: Scaler.s(2)
                        }
                    }
                }
            }
        }
    }
}
