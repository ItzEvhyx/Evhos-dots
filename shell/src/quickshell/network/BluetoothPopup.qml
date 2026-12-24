import "../"
import QtQuick
import Quickshell.Io

RadioRadarPanel {
    id: root

    property string backendPath: Caching.qsDir + "/network/evhos-bluetooth"

    onCommand: (action, path, accepted, value) => {
        backend.write(JSON.stringify({
            "action": action,
            "path": path,
            "accept": accepted,
            "value": value
        }) + "\n");
    }
    onVisibleChanged: {
        if (!visible) {
            root.ready = false;
        }
    }

    Process {
        id: backend

        command: [root.backendPath]
        stdinEnabled: true
        running: root.visible
        onExited: (code, status) => {
            root.ready = false;
            if (root.visible)
                root.errorText = "Bluetooth service unavailable";

        }

        stdout: SplitParser {
            onRead: (line) => {
                try {
                    root.receive(JSON.parse(line));
                } catch (error) {
                    console.warn("Bluetooth backend reply:", error);
                }
            }
        }

        stderr: SplitParser {
            onRead: (line) => {
                return console.warn("Bluetooth backend:", line);
            }
        }

    }

}
