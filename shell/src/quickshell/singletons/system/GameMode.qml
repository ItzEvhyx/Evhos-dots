pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../../"

Scope {
    id: root

    property bool active: false
    property bool busy: false
    property string _queuedAction: ""

    readonly property string statePath: Caching.cacheDir + "/gamemode/state.json"
    readonly property string scriptPath: Caching.evhosDir + "/scripts/system/game_mode.sh"

    function _run(action) {
        if (busy) {
            _queuedAction = action;
            return;
        }
        busy = true;
        runner.command = ["bash", root.scriptPath, action];
        runner.running = true;
    }

    function enable() {
        if (active && !busy) return;
        active = true;
        _run("on");
    }

    function disable() {
        if (!active && !busy) return;
        active = false;
        _run("off");
    }

    function toggle() {
        if (active) disable();
        else enable();
    }

    function sync() {
        stateFile.reload();
    }

    FileView {
        id: stateFile
        path: root.statePath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            if (root.busy) return;
            try {
                let data = JSON.parse(text());
                root.active = Boolean(data && data.active);
            } catch (e) {}
        }
        onLoadFailed: {
            if (!root.busy) root.active = false;
        }
    }

    Process {
        id: runner
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                let out = this.text.trim();
                if (out === "on") root.active = true;
                else if (out === "off") root.active = false;
            }
        }
        onExited: (code, status) => {
            root.busy = false;
            stateFile.reload();
            if (root._queuedAction !== "") {
                let next = root._queuedAction;
                root._queuedAction = "";
                root._run(next);
            }
        }
    }

    IpcHandler {
        target: "gamemode"
        function enable(): void { root.enable(); }
        function disable(): void { root.disable(); }
        function toggle(): void { root.toggle(); }
    }
}
