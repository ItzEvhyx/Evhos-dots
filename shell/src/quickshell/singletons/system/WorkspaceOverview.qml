pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../../"
import "../../overview/OverviewLogic.js" as Logic

Item {
    id: root
    property bool active: false
    property bool preparing: false
    property bool switching: false
    property bool reordering: false
    property bool overlayVisible: false
    property int pendingWorkspace: 0
    property int switchAttempts: 0
    property var screen: null
    property string frozenBackground: ""
    property int revision: 0
    property string errorText: ""
    property string switchOutput: ""
    property string switchErrorText: ""
    property string reorderOutput: ""
    property string reorderErrorText: ""
    property var frozenIds: []
    signal reorderCompleted()
    readonly property var liveIds: Logic.workspaceIds(Hyprland.workspaces.values, Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1)
    readonly property var ids: root.reordering && root.frozenIds.length > 0 ? root.frozenIds : root.liveIds
    readonly property int focusedId: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1

    function workspace(id) {
        let list = Hyprland.workspaces.values;
        for (let workspace of list) if (workspace.id === id) return workspace;
        return null;
    }

    function show() {
        if (root.active || root.preparing || root.switching || PrivacyMode.active) return;
        cleanupTimer.stop();
        let name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "";
        root.screen = Quickshell.screens.find(screen => screen.name === name) || Quickshell.screens[0] || null;
        if (!root.screen) return;
        root.errorText = "";
        root.frozenBackground = "";
        root.preparing = false;
        Hyprland.refreshWorkspaces();
        Hyprland.refreshToplevels();
        LauncherController.hide();
        PanelActions.requested("close", "", "");
        // Show the blurred wallpaper immediately; workspace previews stay live.
        root.active = true;
    }

    function hide() {
        root.active = false;
        root.preparing = false;
        cleanupTimer.restart();
    }
    function toggle() { if (root.active || root.preparing) root.hide(); else root.show(); }

    function jump(id) {
        let target = Number(id);
        if (root.switching || root.reordering || !Number.isInteger(target) || target <= 0) return;
        root.switching = true;
        root.errorText = "";
        root.switchOutput = "";
        root.switchErrorText = "";
        root.pendingWorkspace = target;
        root.switchAttempts = 0;
        // Execute through the native Lua API and check the resulting focus.
        // Skip focusing an already active workspace to avoid back-and-forth binds.
        let code = "local target = " + String(target) + "; "
            + "for _, layer in ipairs(hl.get_layers({namespace = 'evhos-workspace-overview'})) do "
            + "assert(not layer.mapped, 'OVERVIEW_WAIT_FOR_UNMAP') end; "
            + "local special = hl.get_active_special_workspace(); "
            + "if special then local name = special.name:gsub('^special:', ''); hl.dispatch(hl.dsp.workspace.toggle_special(name)) end; "
            + "local current = hl.get_active_workspace(); "
            + "if not current or current.id ~= target then hl.dispatch(hl.dsp.focus({ workspace = tostring(target) })) end; "
            + "local active = hl.get_active_workspace(); "
            + "assert(active and active.id == target, 'Selected workspace did not become active')";
        switchProcess.command = ["hyprctl", "eval", code];
        // Release the exclusive keyboard layer before changing workspace.
        root.hide();
        root.windowVisibilityChanged(root.overlayVisible);
    }

    function reorder(fromId, toId, slotIds) {
        if (root.switching || root.reordering) return;
        let slots = [];
        for (let i = 0; i < slotIds.length; i++) {
            let n = Number(slotIds[i]);
            if (Number.isInteger(n) && n > 0 && slots.indexOf(n) < 0) slots.push(n);
        }
        let fromIdx = slots.indexOf(Number(fromId));
        let toIdx = slots.indexOf(Number(toId));
        if (fromIdx < 0 || toIdx < 0 || fromIdx === toIdx) return;

        let orderedOld = slots.slice();
        let moved = orderedOld.splice(fromIdx, 1)[0];
        orderedOld.splice(toIdx, 0, moved);

        let pairs = [];
        for (let i = 0; i < slots.length; i++) {
            if (orderedOld[i] !== slots[i]) {
                pairs.push({ oldId: orderedOld[i], newId: slots[i], tempId: 90001 + i });
            }
        }
        if (pairs.length === 0) return;

        root.frozenIds = root.liveIds.slice();
        root.reordering = true;
        root.errorText = "";
        root.reorderOutput = "";
        root.reorderErrorText = "";
        reorderRefreshTimer.stop();
        reorderSettleTimer.stop();

        let mapEntries = pairs.map(p => "[" + p.oldId + "] = { dest = " + p.newId + ", temp = " + p.tempId + " }").join(", ");
        let code = "local plan = { " + mapEntries + " }; "
            + "local wasAnim = hl.get_config('animations.enabled'); "
            + "if wasAnim then hl.config({ animations = { enabled = false } }) end; "
            + "local activeWs = hl.get_active_workspace(); "
            + "local activeId = activeWs and activeWs.id or nil; "
            + "local staged = {}; "
            + "for oldId, _ in pairs(plan) do "
            + "  local wins = hl.get_workspace_windows(oldId) or {}; "
            + "  local addrs = {}; "
            + "  for _, w in ipairs(wins) do if w and w.address then table.insert(addrs, w.address) end end; "
            + "  staged[oldId] = addrs; "
            + "end; "
            + "for oldId, addrs in pairs(staged) do "
            + "  local temp = tostring(plan[oldId].temp); "
            + "  for _, addr in ipairs(addrs) do "
            + "    hl.dispatch(hl.dsp.window.move({ workspace = temp, silent = true, window = 'address:' .. addr })); "
            + "  end; "
            + "end; "
            + "for oldId, addrs in pairs(staged) do "
            + "  local dest = tostring(plan[oldId].dest); "
            + "  for _, addr in ipairs(addrs) do "
            + "    hl.dispatch(hl.dsp.window.move({ workspace = dest, silent = true, window = 'address:' .. addr })); "
            + "  end; "
            + "end; "
            + "if activeId then "
            + "  local targetFocus = (plan[activeId] and plan[activeId].dest) or activeId; "
            + "  local cur = hl.get_active_workspace(); "
            + "  if not cur or cur.id ~= targetFocus then "
            + "    hl.dispatch(hl.dsp.focus({ workspace = tostring(targetFocus) })); "
            + "  end; "
            + "end; "
            + "if wasAnim then "
            + "  hl.timer(function() hl.config({ animations = { enabled = true } }) end, { timeout = 80, type = 'oneshot' }); "
            + "end";

        reorderProcess.command = ["hyprctl", "eval", code];
        reorderProcess.running = true;
    }

    function windowVisibilityChanged(visible) {
        root.overlayVisible = visible;
        if (!visible && root.switching && root.pendingWorkspace > 0 && !switchProcess.running)
            switchAfterClose.restart();
    }

    Timer {
        id: switchAfterClose
        interval: 16
        onTriggered: {
            if (root.active || root.overlayVisible || !root.switching || root.pendingWorkspace <= 0) return;
            root.switchOutput = "";
            root.switchErrorText = "";
            switchProcess.running = true;
        }
    }

    Timer {
        id: reorderRefreshTimer
        interval: 130
        onTriggered: {
            root.reorderCompleted();
            reorderSettleTimer.restart();
        }
    }

    Timer {
        id: reorderSettleTimer
        interval: 60
        onTriggered: {
            root.reordering = false;
            root.frozenIds = [];
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
        }
    }

    IpcHandler {
        target: "workspaceOverview"
        function toggle(): void { root.toggle(); }
        function show(): void { root.show(); }
        function hide(): void { root.hide(); }
        // Avoid the CLI's reserved `show` subcommand in gesture invocations.
        function openOverview(): void { root.show(); }
        function closeOverview(): void { root.hide(); }
        function switchVersion(): string { return "4"; }
    }

    Process {
        id: switchProcess
        objectName: "overview-switch-process"
        stdout: StdioCollector { onStreamFinished: root.switchOutput = text }
        stderr: StdioCollector { onStreamFinished: root.switchErrorText = text }
        onExited: code => {
            let message = root.switchErrorText.trim() || root.switchOutput.trim() || "Could not switch workspace.";
            if (message.indexOf("OVERVIEW_WAIT_FOR_UNMAP") >= 0 && root.switchAttempts < 8) {
                root.switchAttempts++;
                switchAfterClose.restart();
                return;
            }
            root.pendingWorkspace = 0;
            root.switching = false;
            if (code !== 0 || root.switchOutput.trim() !== "ok") {
                root.show();
                root.errorText = message;
                console.warn("Workspace overview switch: " + root.errorText);
            }
        }
    }

    Process {
        id: reorderProcess
        objectName: "overview-reorder-process"
        stdout: StdioCollector { onStreamFinished: root.reorderOutput = text }
        stderr: StdioCollector { onStreamFinished: root.reorderErrorText = text }
        onExited: code => {
            if (code !== 0 || root.reorderOutput.trim() !== "ok") {
                root.errorText = root.reorderErrorText.trim() || root.reorderOutput.trim() || "Could not rearrange workspaces.";
                console.warn("Workspace overview reorder: " + root.errorText);
            }
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
            reorderRefreshTimer.restart();
        }
    }

    Timer {
        id: cleanupTimer
        interval: 320
        onTriggered: {
            if (root.active || root.preparing) return;
            root.frozenBackground = "";
        }
    }
    Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged() { if ((root.active || root.preparing) && !root.switching && !root.reordering) root.hide(); }
        function onRawEvent(event) {
            if (root.active && !reorderProcess.running && event && ["openwindow","closewindow","movewindow","movewindowv2","workspace","workspacev2"].indexOf(event.name) >= 0) {
                Hyprland.refreshWorkspaces();
                Hyprland.refreshToplevels();
            }
        }
    }
    Connections {
        target: PrivacyMode
        function onActiveChanged() { if (PrivacyMode.active) root.hide(); }
    }
}
