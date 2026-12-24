import QtQuick
import QtQuick.Controls
import Quickshell
import "../"
import "OverviewLogic.js" as Logic

FocusScope {
    id: root
    property bool active: false
    property real entryProgress: 1
    property real verticalOffset: (1 - entryProgress) * 22
    property bool capturePreviews: active
    property var workspaceIds: []
    property int currentWorkspace: 1
    property var workspaceLookup: function(id) { return null; }
    property var fallbackMonitor: null
    property string errorText: ""
    property bool switching: false
    property bool reordering: false
    property real uiScale: 1
    property int selectedIndex: 0
    property int selectedWorkspaceId: 1
    property int dragFromIndex: -1
    property int dragHoverIndex: -1
    property real dragPressX: 0
    property real dragPressY: 0
    property real dragOffsetX: 0
    property real dragOffsetY: 0
    property bool isSettling: false
    property bool isCommitting: false
    property bool snapReset: false
    property bool freezeCards: false
    property int pendingFromId: -1
    property int pendingToId: -1
    property int pendingToIndex: -1
    property var pendingSlots: []
    readonly property bool isDragging: dragFromIndex >= 0
    readonly property bool isActivelyDragging: isDragging && !isSettling && !isCommitting
    // local active wallpaper previews v1
    property var wallpaperSources: ({})
    function registerWallpaperSource(name, item) {
        let sources = Object.assign({}, wallpaperSources);
        sources[name] = item;
        wallpaperSources = sources;
    }
    function unregisterWallpaperSource(name, item) {
        if (wallpaperSources[name] !== item) return;
        let sources = Object.assign({}, wallpaperSources);
        delete sources[name];
        wallpaperSources = sources;
    }
    Repeater {
        model: ScriptModel { values: root.capturePreviews ? Quickshell.screens.map(screen => screen) : [] }
        delegate: WorkspaceWallpaperSource {
            id: sharedWallpaper
            required property var modelData
            monitorName: modelData ? modelData.name : ""
            playbackActive: root.capturePreviews
            width: 960 * Math.min(1, modelData.width / Math.max(1, modelData.height))
            height: 960 * Math.min(1, modelData.height / Math.max(1, modelData.width))
            visible: false
            Component.onCompleted: {
                registrationName = monitorName;
                root.registerWallpaperSource(registrationName, sharedWallpaper);
            }
            Component.onDestruction: root.unregisterWallpaperSource(registrationName, sharedWallpaper)
        }
    }
    signal accepted(int workspaceId)
    signal reorderRequested(int fromId, int toId, var slotIds)
    signal canceled()
    readonly property var metrics: Logic.layout(width, height, workspaceIds.length, uiScale)
    function s(value) { return value * uiScale; }
    function isExistingWorkspace(id) {
        if (id === root.currentWorkspace) return true;
        let ws = root.workspaceLookup(id);
        if (!ws) return false;
        let wins = ws.toplevels && ws.toplevels.values ? ws.toplevels.values.length : 0;
        let count = ws.lastIpcObject ? Number(ws.lastIpcObject.windows || 0) : 0;
        return wins > 0 || count > 0 || ws.active;
    }
    readonly property var reorderableIds: {
        let out = [];
        for (let i = 0; i < workspaceIds.length; i++) {
            if (isExistingWorkspace(workspaceIds[i])) out.push(workspaceIds[i]);
        }
        return out;
    }
    function cellShiftFor(index) {
        if (!root.isDragging || index === root.dragFromIndex) return { x: 0, y: 0 };
        let from = root.dragFromIndex;
        let to = root.dragHoverIndex;
        let visualIdx = index;
        if (from < to && index > from && index <= to) visualIdx = index - 1;
        else if (from > to && index >= to && index < from) visualIdx = index + 1;
        if (visualIdx === index) return { x: 0, y: 0 };
        let cols = Math.max(1, root.metrics.columns);
        let origCol = index % cols, origRow = Math.floor(index / cols);
        let newCol = visualIdx % cols, newRow = Math.floor(visualIdx / cols);
        return {
            x: (newCol - origCol) * grid.cellWidth,
            y: (newRow - origRow) * grid.cellHeight
        };
    }
    Timer {
        id: settleCommitTimer
        interval: 165
        repeat: false
        onTriggered: {
            if (!root.isSettling) return;
            root.freezeCards = true;
            freezeDispatchTimer.restart();
        }
    }
    Timer {
        id: freezeDispatchTimer
        interval: 35
        repeat: false
        onTriggered: {
            if (!root.isSettling) return;
            root.isCommitting = true;
            commitFallbackTimer.restart();
            root.reorderRequested(root.pendingFromId, root.pendingToId, root.pendingSlots);
        }
    }
    Timer {
        id: commitFallbackTimer
        interval: 550
        repeat: false
        onTriggered: root.completeReorderVisuals()
    }
    Timer {
        id: snapResetReleaseTimer
        interval: 50
        repeat: false
        onTriggered: root.snapReset = false
    }
    function completeReorderVisuals() {
        if (!root.isDragging && !root.isSettling && !root.isCommitting && !root.freezeCards) return;
        settleCommitTimer.stop();
        freezeDispatchTimer.stop();
        commitFallbackTimer.stop();
        snapResetReleaseTimer.stop();
        let fromIdx = root.dragFromIndex;
        let toIdx = root.pendingToIndex;
        let newSel = root.selectedIndex;
        if (fromIdx >= 0 && toIdx >= 0 && fromIdx !== toIdx) {
            if (newSel === fromIdx) newSel = toIdx;
            else if (fromIdx < toIdx && newSel > fromIdx && newSel <= toIdx) newSel = newSel - 1;
            else if (fromIdx > toIdx && newSel >= toIdx && newSel < fromIdx) newSel = newSel + 1;
        }
        root.snapReset = true;
        root.freezeCards = false;
        root.isSettling = false;
        root.isCommitting = false;
        root.dragFromIndex = -1;
        root.dragHoverIndex = -1;
        root.dragOffsetX = 0;
        root.dragOffsetY = 0;
        root.pendingFromId = -1;
        root.pendingToId = -1;
        root.pendingToIndex = -1;
        root.pendingSlots = [];
        if (newSel >= 0 && newSel < root.workspaceIds.length) {
            root.selectedIndex = newSel;
        }
        snapResetReleaseTimer.restart();
    }
    function beginDrag(index, pressX, pressY) {
        if (root.switching || root.reordering || root.isSettling || root.isCommitting || root.reorderableIds.length < 2) return;
        if (index < 0 || index >= root.workspaceIds.length || !root.isExistingWorkspace(root.workspaceIds[index])) return;
        settleCommitTimer.stop();
        freezeDispatchTimer.stop();
        commitFallbackTimer.stop();
        root.snapReset = false;
        root.freezeCards = false;
        root.isSettling = false;
        root.isCommitting = false;
        root.dragFromIndex = index;
        root.dragHoverIndex = index;
        root.dragPressX = pressX;
        root.dragPressY = pressY;
        root.dragOffsetX = 0;
        root.dragOffsetY = 0;
    }
    function updateDrag(dx, dy) {
        if (!root.isActivelyDragging) return;
        root.dragOffsetX = dx;
        root.dragOffsetY = dy;
        let pt = root.mapToItem(grid.contentItem, root.dragPressX + dx, root.dragPressY + dy);
        let cols = Math.max(1, root.metrics.columns);
        let bestIdx = root.dragFromIndex;
        let bestDist = 1e12;
        for (let i = 0; i < root.workspaceIds.length; i++) {
            if (!root.isExistingWorkspace(root.workspaceIds[i])) continue;
            let cx = (i % cols) * grid.cellWidth + root.metrics.cardWidth / 2;
            let cy = Math.floor(i / cols) * grid.cellHeight + root.metrics.cardHeight / 2;
            let d = Math.hypot(pt.x - cx, pt.y - cy);
            if (d < bestDist) {
                bestDist = d;
                bestIdx = i;
            }
        }
        root.dragHoverIndex = bestIdx;
    }
    function cancelDrag() {
        settleCommitTimer.stop();
        freezeDispatchTimer.stop();
        commitFallbackTimer.stop();
        root.freezeCards = false;
        root.isSettling = false;
        root.isCommitting = false;
        root.dragFromIndex = -1;
        root.dragHoverIndex = -1;
        root.dragOffsetX = 0;
        root.dragOffsetY = 0;
        root.pendingFromId = -1;
        root.pendingToId = -1;
        root.pendingToIndex = -1;
        root.pendingSlots = [];
    }
    function finishDrag(canceled) {
        if (!root.isActivelyDragging) return;
        let fromIdx = root.dragFromIndex;
        let toIdx = root.dragHoverIndex;
        if (canceled || fromIdx < 0 || toIdx < 0 || fromIdx === toIdx
                || fromIdx >= root.workspaceIds.length || toIdx >= root.workspaceIds.length) {
            root.cancelDrag();
            return;
        }
        let fromId = root.workspaceIds[fromIdx];
        let toId = root.workspaceIds[toIdx];
        if (fromId === toId) {
            root.cancelDrag();
            return;
        }
        // Smoothly glide the dragged card from its release offset straight into the
        // target slot center while siblings stay parked in their new slots, then
        // commit the Hyprland reorder with an instantaneous zero-bounce handoff.
        let cols = Math.max(1, root.metrics.columns);
        let fromCol = fromIdx % cols, fromRow = Math.floor(fromIdx / cols);
        let toCol = toIdx % cols, toRow = Math.floor(toIdx / cols);
        root.pendingFromId = fromId;
        root.pendingToId = toId;
        root.pendingToIndex = toIdx;
        root.pendingSlots = root.reorderableIds.slice();
        root.isSettling = true;
        root.dragOffsetX = (toCol - fromCol) * grid.cellWidth;
        root.dragOffsetY = (toRow - fromRow) * grid.cellHeight;
        settleCommitTimer.restart();
    }
    function choose(index) {
        if (!switching && !reordering && !isSettling && !isCommitting && index >= 0 && index < workspaceIds.length) accepted(workspaceIds[index]);
    }
    function navigate(direction) {
        selectedIndex = Logic.moveIndex(selectedIndex, direction, metrics.columns, workspaceIds.length);
    }
    onActiveChanged: {
        if (active) {
            cancelDrag();
            selectedIndex = Math.max(0, workspaceIds.indexOf(currentWorkspace));
            Qt.callLater(() => forceActiveFocus());
        } else {
            cancelDrag();
        }
    }
    onWorkspaceIdsChanged: {
        if (isActivelyDragging) cancelDrag();
        let previous = workspaceIds.indexOf(selectedWorkspaceId);
        selectedIndex = previous >= 0 ? previous : Math.max(0, Math.min(selectedIndex,workspaceIds.length-1));
    }
    onSelectedIndexChanged: {
        if (selectedIndex >= 0 && selectedIndex < workspaceIds.length) selectedWorkspaceId = workspaceIds[selectedIndex];
        grid.positionViewAtIndex(selectedIndex, GridView.Contain);
    }
    Keys.priority: Keys.BeforeItem
    Keys.onPressed: event => {
        event.accepted = true;
        if (event.key === Qt.Key_Escape) {
            if (root.isActivelyDragging) root.cancelDrag();
            else if (!root.isSettling && !root.isCommitting) canceled();
        }
        else if (root.isDragging) return;
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) choose(selectedIndex);
        else if (event.key === Qt.Key_Left) navigate("left");
        else if (event.key === Qt.Key_Right) navigate("right");
        else if (event.key === Qt.Key_Up) navigate("up");
        else if (event.key === Qt.Key_Down) navigate("down");
        else if (event.key === Qt.Key_Home) navigate("home");
        else if (event.key === Qt.Key_End) navigate("end");
    }

    // Hyprland blurs the live desktop behind this translucent pane.
    // The cards and controls are painted above it and remain sharp.
    Rectangle {
        objectName: "overview-live-backdrop"
        anchors.fill: parent
        color: Qt.alpha(ThemeBackend.base, 0.78)
    }
    MouseArea { anchors.fill: parent; onClicked: root.canceled() }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.s(36)
        text: "Workspaces"
        font.family: ThemeBackend.fontFamily
        font.pixelSize: root.s(23)
        font.weight: Font.Medium
        color: ThemeBackend.text
    }
    Rectangle {
        anchors.right: parent.right; anchors.top: parent.top
        anchors.margins: root.s(28)
        width: root.s(34); height: width; radius: width / 2
        color: Qt.alpha(ThemeBackend.text, closeMouse.containsMouse ? 0.13 : 0.04)
        Text { anchors.centerIn: parent; text: "×"; font.pixelSize: root.s(25); color: ThemeBackend.text }
        MouseArea { id: closeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.canceled() }
    }

    GridView {
        id: grid
        objectName: "workspace-grid"
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.s(9)
        anchors.horizontalCenterOffset: root.metrics.gap / 2
        width: root.metrics.width + root.metrics.gap
        height: root.metrics.height
        opacity: Math.min(1, root.entryProgress * 1.2)
        scale: 0.97 + 0.03 * root.entryProgress
        transform: Translate { y: root.s(root.verticalOffset) }
        cellWidth: root.metrics.cardWidth + root.metrics.gap
        cellHeight: root.metrics.cardHeight + root.metrics.gap
        clip: !root.isDragging
        interactive: !root.isDragging
        boundsBehavior: Flickable.StopAtBounds
        model: ScriptModel { values: root.workspaceIds }

        Rectangle {
            id: dropSlotGhost
            parent: grid.contentItem
            visible: root.isActivelyDragging && root.dragHoverIndex >= 0
            z: 0
            readonly property int cols: Math.max(1, root.metrics.columns)
            x: visible ? (root.dragHoverIndex % cols) * grid.cellWidth : 0
            y: visible ? Math.floor(root.dragHoverIndex / cols) * grid.cellHeight : 0
            width: root.metrics.cardWidth
            height: root.metrics.cardHeight
            radius: root.s(22)
            color: Qt.alpha(ThemeBackend.mauve, 0.14)
            border.width: root.s(2)
            border.color: Qt.alpha(ThemeBackend.mauve, 0.72)
            Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }

        delegate: WorkspaceCard {
            required property int modelData
            required property int index
            objectName: "workspace-card-" + modelData
            width: root.metrics.cardWidth
            height: root.metrics.cardHeight
            workspaceId: modelData
            workspaceObject: root.workspaceLookup(modelData)
            fallbackMonitor: root.fallbackMonitor
            wallpaperSource: root.wallpaperSources[monitor ? monitor.name : ""] || null
            selected: index === root.selectedIndex
            captureLive: root.capturePreviews
            uiScale: root.uiScale
            draggable: !root.switching && !root.reordering && !root.isSettling && !root.isCommitting && root.reorderableIds.length >= 2 && root.isExistingWorkspace(modelData)
            isDragged: root.isDragging && index === root.dragFromIndex
            isSettling: isDragged && root.isSettling
            snapReset: root.snapReset
            freezePreview: root.freezeCards
            readonly property var slotShift: root.cellShiftFor(index)
            shiftX: slotShift.x
            shiftY: slotShift.y
            dragOffsetX: isDragged ? root.dragOffsetX : 0
            dragOffsetY: isDragged ? root.dragOffsetY : 0
            dragSpaceItem: root
            onActivated: { root.selectedIndex = index; root.choose(index); }
            onDragStarted: (px, py) => root.beginDrag(index, px, py)
            onDragMoved: (dx, dy) => root.updateDrag(dx, dy)
            onDragEnded: canceled => root.finishDrag(canceled)
        }
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.s(28)
        text: {
            if (root.errorText) return root.errorText;
            if (root.switching) return "Switching workspace…";
            if (root.reordering || root.isSettling || root.isCommitting) return "Rearranging workspaces…";
            if (root.isActivelyDragging && root.dragFromIndex >= 0 && root.dragHoverIndex >= 0 && root.dragFromIndex < root.workspaceIds.length && root.dragHoverIndex < root.workspaceIds.length) {
                let fromId = root.workspaceIds[root.dragFromIndex];
                let toId = root.workspaceIds[root.dragHoverIndex];
                return fromId === toId
                    ? ("Dragging Workspace " + fromId + " — drop on another workspace to rearrange     Esc  Cancel")
                    : ("Drop to move Workspace " + fromId + " → Workspace " + toId + "     Esc  Cancel");
            }
            return "← ↑ ↓ →  Select     Enter  Switch     Hold & Drag  Rearrange     Esc  Close";
        }
        font.family: ThemeBackend.fontFamily
        font.pixelSize: root.s(12)
        color: ThemeBackend.subtext0
    }
}
