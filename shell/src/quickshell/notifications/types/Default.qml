import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import "../../"
import "../../reusables"
import "../"
import "../NotificationIcons.js" as NotifIcons

Notification {
    id: faceRoot

    fullSummary: model ? (model.summary || I18n.t("notifications.types.default.fallback_summary")) : ""
    fullBody: model ? (model.body || "") : ""

    readonly property var resolvedVisual: NotifIcons.resolveVisual({
        appName: model ? (model.appName || "") : "",
        displayName: model ? (model.displayName || "") : "",
        desktopId: model ? (model.desktopId || "") : "",
        icon: model ? (model.icon || "") : "",
        iconPath: model ? (model.iconPath || "") : "",
        summary: faceRoot.fullSummary,
        body: faceRoot.fullBody,
        urgency: faceRoot.urgency
    }, typeof IconPacks !== "undefined" ? IconPacks : null, typeof Quickshell !== "undefined" ? Quickshell : null)

    iconArea: [
        Item {
            anchors.fill: parent

            Image {
                id: notifIcon
                anchors.fill: parent
                source: faceRoot.resolvedVisual.imageSource
                sourceSize: Qt.size(48, 48)
                fillMode: Image.PreserveAspectFit
                smooth: !(typeof IconPacks !== "undefined" && IconPacks.pixelated)
                visible: status === Image.Ready && source.toString() !== ""
            }

            Text {
                anchors.centerIn: parent
                visible: !notifIcon.visible
                text: faceRoot.resolvedVisual.glyph
                font.family: ThemeBackend.iconFont
                font.pixelSize: s(22)
                color: NotifIcons.resolveColor(faceRoot.resolvedVisual.colorRole, ThemeBackend)
            }
        }
    ]

    headerArea: [
        Text {
            Layout.fillWidth: true
            horizontalAlignment: I18n.textAlignment
            text: model ? (model.displayName || model.appName || "System") : "System"
            font.family: ThemeBackend.fontFamily
            font.weight: Font.Bold
            font.pixelSize: s(11)
            color: faceRoot.bodyText
            elide: Text.ElideRight
        }
    ]
}
