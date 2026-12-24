import QtQuick
import Quickshell
import "."

Scope {
    id: runnerRoot

    property string targetFile: Quickshell.env("EVHOS_TARGET_FILE") || ""

    Loader {
        id: targetLoader
        active: runnerRoot.targetFile !== ""
        source: runnerRoot.targetFile.startsWith("file://")
            ? runnerRoot.targetFile
            : ("file://" + runnerRoot.targetFile)
    }

    Connections {
        target: targetLoader.item
        ignoreUnknownSignals: true
        function onFinished() { Qt.quit(); }
        function onClosed() { Qt.quit(); }
    }
}
