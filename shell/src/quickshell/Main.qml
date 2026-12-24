import QtQuick
import QtQuick.Window
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Bluetooth
import Quickshell.Networking
import "WindowRegistry.js" as Registry
import "desktop/PanelPlacement.js" as PanelPlacement
import "notifications" as Notifs

PanelWindow {
    id: masterWindow
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: masterWindow.isVisible && !masterWindow.isClosing
        onActivated: switchWidget("hidden", "")
    }

    function resolveTargetScreen() {
        try {
            if (typeof Hyprland !== "undefined" && Hyprland.focusedMonitor) {
                let monName = Hyprland.focusedMonitor.name;
                let screens = Quickshell.screens || [];
                let len = screens.length !== undefined ? screens.length : (screens.count !== undefined ? screens.count : 0);
                for (let i = 0; i < len; i++) {
                    let s = screens[i] !== undefined ? screens[i] : screens.get(i);
                    if (s && s.name === monName) return s;
                }
            }
        } catch (e) {}

        try {
            if (typeof ToplevelManager !== "undefined" && ToplevelManager.activeToplevel && ToplevelManager.activeToplevel.screens && ToplevelManager.activeToplevel.screens.length > 0) {
                return ToplevelManager.activeToplevel.screens[0];
            }
        } catch (e) {}

        if (masterWindow.screen) return masterWindow.screen;
        return (Quickshell.screens && (Quickshell.screens.length > 0 || Quickshell.screens.count > 0))
            ? (Quickshell.screens[0] || Quickshell.screens.get(0))
            : null;
    }

    function reportWidgetState() {
        if (typeof Caching === "undefined" || !Caching.runDir) return;
        let sName = (masterWindow.currentActive === "hidden" || !masterWindow.screen) ? "" : (masterWindow.screen.name || "");
        let payload = JSON.stringify({
            widget: masterWindow.currentActive,
            screen: sName
        });
        Quickshell.execDetached(["bash", "-c", "echo '" + payload + "' > " + Caching.runDir + "/current_widget"]);
    }

    Process {
        id: startupResetProcess
        command: ["bash", "-c", `[ -n "${Caching.runDir}" ] && echo '{"widget":"hidden","screen":""}' > "${Caching.runDir}/current_widget"`]
        running: true
    }

    Connections {
        target: (typeof Caching !== "undefined") ? Caching : null
        function onRunDirChanged() {
            masterWindow.reportWidgetState();
        }
    }

    Connections {
        target: PanelActions
        function onRequested(action, name, arg) { mainIpc.handleCommand(action, name, arg); }
    }

    IpcHandler {
        id: mainIpc
        target: "main"

        function forceReload(): void {
            Quickshell.reload(true);
        }

        function clearNotifications(): void {
            NotificationManager.clearNotifications();
        }

        function embeddedSettings(action: string, tab: string): void {
            masterWindow.handleEmbeddedSettings(action || "toggle", tab || "");
        }

        function handleCommand(cmd: string, targetWidget: string, arg: string): void {
            cmd = cmd || "";
            targetWidget = targetWidget || "";
            arg = arg || "";

            if (cmd === "clearNotifications" || cmd === "clear_notifications" || cmd === "clearNotifs") {
                NotificationManager.clearNotifications();
                return;
            }

            let isSettingsCmd = cmd === "settings" || targetWidget === "settings";
            let isGuideCmd = cmd === "guide" || targetWidget === "guide";
            if (isSettingsCmd || isGuideCmd) {
                if (isGuideCmd) {
                    console.warn("'guide' is deprecated, use 'settings' instead");
                }
                let settingsAction = cmd === "close" ? "close" : (cmd === "open" ? "open" : "toggle");
                let settingsTab = (cmd === "settings" || cmd === "guide") ? targetWidget : arg;
                if (settingsTab === "settings" || settingsTab === "guide") settingsTab = "";
                if (masterWindow.settingsSeparateWindow && masterWindow.targetActive !== "guide") {
                    Quickshell.execDetached(["bash", Caching.evhosDir + "/scripts/settings.sh", "--window", settingsAction, settingsTab]);
                } else {
                    masterWindow.handleEmbeddedSettings(settingsAction, settingsTab);
                }
                return;
            }

            if (cmd === "launcher" || targetWidget === "launcher" || cmd === "applauncher" || targetWidget === "applauncher") {
                if (cmd === "close") {
                    LauncherController.hide();
                } else if (cmd === "open") {
                    ClipboardController.hide();
                    LauncherController.show();
                } else {
                    ClipboardController.hide();
                    LauncherController.toggle();
                }
                return;
            }

            if (cmd === "clipboard" || targetWidget === "clipboard" || cmd === "clip" || targetWidget === "clip") {
                if (cmd === "close") {
                    ClipboardController.hide();
                } else if (cmd === "open") {
                    LauncherController.hide();
                    ClipboardController.show();
                } else {
                    LauncherController.hide();
                    ClipboardController.toggle();
                }
                return;
            }

            if (cmd === "airplane" || targetWidget === "airplane" || cmd === "flight" || targetWidget === "flight") {
                let isAirplane = !Networking.wifiEnabled && !(Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.enabled);
                if (isAirplane) {
                    Networking.wifiEnabled = true;
                    if (Bluetooth.defaultAdapter) Bluetooth.defaultAdapter.enabled = true;
                } else {
                    Networking.wifiEnabled = false;
                    if (Bluetooth.defaultAdapter) Bluetooth.defaultAdapter.enabled = false;
                }
                return;
            }

            if (cmd === "autohide" || targetWidget === "autohide") {
                let bar = Config.getSetting("bar", {});
                bar.autohide = !bar.autohide;
                Config.setSetting("bar", bar);
                return;
            }

            if ((cmd === "toggle" || cmd === "open") && targetWidget === "network"
                    && ["bt", "bluetooth"].includes(arg.toLowerCase())) {
                targetWidget = "bluetooth";
                arg = "";
            } else if (cmd === "network" && ["bt", "bluetooth"].includes(targetWidget.toLowerCase())) {
                cmd = "bluetooth";
                targetWidget = "";
            }

            let effectivelyActive = masterWindow.targetActive;

            if (cmd === "joinWifi" && targetWidget === "network" && arg !== "") {
                let popup = widgetCache.network;
                if (effectivelyActive === "network" && popup && popup.visible) {
                    popup.gotoTab("wifi");
                    popup.requestWifiConnection(arg);
                } else {
                    switchWidget("network", "wifi", arg);
                }
                return;
            }

            if (cmd === "close") {
                if (typeof DockAppMenuController !== "undefined") {
                    DockAppMenuController.hide();
                }
                switchWidget("hidden", "");
            } else if (cmd === "toggle" || cmd === "open") {
                if (targetWidget === effectivelyActive) {
                    let currentItem = widgetCache[targetWidget] || widgetStack.currentItem;

                    if (arg !== "" && arg !== masterWindow.activeArg) {
                        masterWindow.activeArg = arg;
                        if (currentItem && currentItem.activeMode !== undefined) {
                            currentItem.activeMode = arg;
                        }
                        if (currentItem && currentItem.gotoTab !== undefined) {
                            currentItem.gotoTab(arg);
                        }
                    } else if (cmd === "toggle") {
                        switchWidget("hidden", "");
                    }
                } else if (getLayout(targetWidget)) {
                    switchWidget(targetWidget, arg);
                }
            } else if (getLayout(cmd)) {
                let legacyArg = targetWidget;

                if (cmd === effectivelyActive) {
                    let currentItem = widgetCache[cmd] || widgetStack.currentItem;
                    if (legacyArg !== "" && currentItem && currentItem.activeMode !== undefined && currentItem.activeMode !== legacyArg) {
                        currentItem.activeMode = legacyArg;
                    } else if (legacyArg !== "" && currentItem && currentItem.gotoTab !== undefined) {
                        currentItem.gotoTab(legacyArg);
                    } else {
                        switchWidget("hidden", "");
                    }
                } else {
                    switchWidget(cmd, legacyArg);
                }
            }
        }
    }

    WlrLayershell.namespace: masterWindow.systemPanelActive ? "qs-master-system-panel" : "qs-master"
    WlrLayershell.layer: WlrLayer.Overlay

    exclusionMode: ExclusionMode.Ignore
    focusable: true

    implicitWidth: masterWindow.screen ? masterWindow.screen.width : 0
    implicitHeight: masterWindow.screen ? masterWindow.screen.height : 0

    visible: !PrivacyMode.active && isVisible

    mask: Region {
        item: masterWindow.isCurrentDraggable ? maskContent : topBarHole
        intersection: masterWindow.isCurrentDraggable ? Intersection.Combine : Intersection.Xor
    }

    property var rawBarSettings: (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar) ? Config.rawSettings.bar : ({})
    property string barPosition: (rawBarSettings && rawBarSettings.position !== undefined) ? rawBarSettings.position : "top"
    property bool barAutohide: (rawBarSettings && rawBarSettings.autohide !== undefined) ? Boolean(rawBarSettings.autohide) : false
    readonly property bool settingsSeparateWindow: (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.general) ? Boolean(Config.rawSettings.general.settingsSeparateWindow) : false

    function handleEmbeddedSettings(action, tab) {
        let isOpen = masterWindow.targetActive === "guide";
        if (action === "close") {
            if (isOpen) switchWidget("hidden", "");
            return;
        }
        if (!isOpen) {
            let t = getLayout("guide");
            if (t) switchWidget("guide", tab);
            return;
        }
        let item = widgetCache["guide"] || widgetStack.currentItem;
        if (tab !== "" && (action === "open" || tab !== masterWindow.activeArg)) {
            masterWindow.activeArg = tab;
            if (item && item.gotoTab !== undefined) item.gotoTab(tab);
        } else if (action === "toggle") {
            switchWidget("hidden", "");
        }
    }

    readonly property bool isFullscreenActive: {
        try {
            if (typeof Hyprland !== "undefined" && Hyprland.focusedWorkspace) {
                return Boolean(Hyprland.focusedWorkspace.hasFullscreen || (Hyprland.activeToplevel && Hyprland.activeToplevel.fullscreen));
            }
        } catch (e) {}
        return false;
    }

    // Bar popups are opened from a revealed bar, even when auto-hide or
    // fullscreen is active, so leave room for it and keep it clickable.
    readonly property bool isBarPopupOpen: ["volume", "network", "bluetooth", "music", "calendar"].includes(currentActive)
    readonly property bool isBarEffectivelyHidden: !isBarPopupOpen && (barAutohide || isFullscreenActive)
    readonly property bool screenReady: masterWindow.width >= 100 && masterWindow.height >= 100
    readonly property bool isCurrentDraggable: {
        let t = getLayout(masterWindow.currentActive);
        return Boolean(t && t.draggable);
    }

    Item {
        id: maskContent
        x: masterWindow._animX
        y: masterWindow._animY
        width: masterWindow._animW
        height: masterWindow._animH
    }

    Item {
        id: topBarHole
        readonly property var bar: masterWindow.popupBarRectangle()
        readonly property var published: BarGeometry.bars[masterWindow.screen ? masterWindow.screen.name : ""]
        readonly property bool activeBar: published ? (published.revealed || masterWindow.isBarPopupOpen) : !masterWindow.isBarEffectivelyHidden
        x: activeBar ? bar.x : 0
        y: activeBar ? bar.y : 0
        width: activeBar ? bar.width : 0
        height: activeBar ? bar.height : 0
    }

    MouseArea {
        anchors.fill: parent
        enabled: masterWindow.isVisible && !masterWindow.isCurrentDraggable && !masterWindow.isClosing
        onClicked: switchWidget("hidden", "")
    }

    Item {
        id: preloaderContainer
        visible: false
    }

    property var widgetCache: ({})
    property var componentCache: ({})

    function widgetNameForItem(item) {
        for (let name in widgetCache) {
            if (widgetCache[name] === item) return name;
        }
        return null;
    }

    function ensureWidgetItem(name, t) {
        let cached = widgetCache[name];
        if (cached) return cached;

        let comp = componentCache[name];
        if (!comp) {
            comp = typeof t.comp === "string" ? Qt.createComponent(t.comp) : t.comp;
            if (comp) componentCache[name] = comp;
        }
        if (!comp) return null;

        if (comp.status === Component.Loading) return null;
        if (comp.status === Component.Error) {
            console.warn("Widget component failed to load:", name, comp.errorString());
            return null;
        }

        let item = comp.createObject(preloaderContainer);
        if (item) {
            item.visible = false;
            widgetCache[name] = item;
        }
        return item;
    }

    Component.onCompleted: {
        applyConfigSettings();
        reportWidgetState();
    }

    // Panels are instantiated on demand via ensureWidgetItem() on first open.
    Timer {
        id: warmPanelTimer
        property var names: []
        property int nextIndex: 0
        interval: 1800
        repeat: false
        running: false
    }

    Component.onDestruction: {
        if (typeof Caching !== "undefined" && Caching.runDir) {
            Quickshell.execDetached(["bash", "-c", "echo '{\"widget\":\"hidden\",\"screen\":\"\"}' > " + Caching.runDir + "/current_widget"]);
        }
    }

    property string targetActive: "hidden"
    property string currentActive: "hidden"
    readonly property bool systemPanelActive: currentActive === "system"

    Binding {
        target: BarGeometry
        property: "systemPanelInset"
        value: {
            const panel = masterWindow.systemPanelActive ? masterWindow.widgetCache["system"] : null;
            if (!masterWindow.visible || !panel || !panel.visible || panel.isLeftAnchored) return 0;
            const panelLeft = animContainer.x + panel.slideOffsetX;
            return Math.ceil(Math.max(0, Math.min(animContainer.width, masterWindow.width - panelLeft)));
        }
    }

    function syncPopupGeometry() {
        BarGeometry.activePopup = currentActive;
        BarGeometry.popupScreen = screen ? screen.name : "";
    }
    onCurrentActiveChanged: {
        syncPopupGeometry();
        reportWidgetState();
    }

    onScreenChanged: {
        syncPopupGeometry();
        applyConfigSettings();
        if (currentActive !== "hidden") {
            reportWidgetState();
        }
    }

    property bool isVisible: false
    property bool isClosing: false
    property string activeArg: ""
    property bool disableMorph: true
    property int switchGeneration: 0
    property bool userMoved: false

    property int morphDuration:       170
    property int morphDurationSwitch: 170
    property int exitDuration:        110

    property real _animW: 1
    property real _animH: 1
    property real _animX: 0
    property real _animY: 0

    property real _stageW: 1
    property real _stageH: 1

    property real globalUiScale: 1.0

    Notifs.NotificationPopups {
        id: osdPopups
    }

    function applyConfigSettings() {
        let parsed = (typeof Config !== "undefined" && Config.rawSettings) ? Config.rawSettings : {};
        let sVal = undefined;

        if (parsed.general && parsed.general.uiScale !== undefined) {
            sVal = parsed.general.uiScale;
        } else if (parsed.uiScale !== undefined) {
            sVal = parsed.uiScale;
        }

        let targetScale = (sVal !== undefined && typeof sVal === "number" && !isNaN(sVal) && sVal > 0) ? sVal : 1.0;
        if (masterWindow.globalUiScale !== targetScale) {
            masterWindow.globalUiScale = targetScale;
        }

        let b = parsed.bar || {};
        masterWindow.rawBarSettings = b;
        if (b.position !== undefined) masterWindow.barPosition = b.position;
        if (b.autohide !== undefined) masterWindow.barAutohide = Boolean(b.autohide);
    }

    Connections {
        target: (typeof Config !== "undefined") ? Config : null
        function onSettingsLoaded() {
            masterWindow.applyConfigSettings();
        }
        function onRawSettingsChanged() {
            masterWindow.applyConfigSettings();
        }
        function onDesktopPresetTransactionStarted() {
            masterWindow.clearPopupAnchors();
            if (BarGeometry.barPopups.includes(masterWindow.currentActive)) masterWindow.switchWidget("hidden", "");
        }
    }

    function clearPopupAnchors() {
        OsdController.volumePanelAnchor = null;
        OsdController.networkPanelAnchor = null;
    }
    readonly property string barGeometrySignature: JSON.stringify([
        rawBarSettings.position, rawBarSettings.width, rawBarSettings.height, rawBarSettings.style, globalUiScale
    ])
    onBarGeometrySignatureChanged: {
        clearPopupAnchors();
        if (BarGeometry.barPopups.includes(currentActive)) switchWidget("hidden", "");
    }
    function popupBarRectangle() {
        let name = screen ? screen.name : "";
        let actual = BarGeometry.bars[name];
        if (actual && actual.position === barPosition) return actual;
        let scale = globalUiScale || 1;
        let thickness = Math.round(Math.max(28, Math.min(48, Number(rawBarSettings.height) || 40)) * scale);
        return { position: barPosition,
            x: barPosition === "right" ? width - thickness : 0,
            y: barPosition === "bottom" ? height - thickness : 0,
            width: (barPosition === "left" || barPosition === "right") ? thickness : width,
            height: (barPosition === "top" || barPosition === "bottom") ? thickness : height };
    }

    function getLayout(name) {
        let bp = masterWindow.barPosition;
        let effHidden = masterWindow.isBarEffectivelyHidden;
        let scrW = masterWindow.screen ? masterWindow.screen.width : masterWindow.width;
        let scrH = masterWindow.screen ? masterWindow.screen.height : masterWindow.height;

        let result = Registry.getLayout(name, 0, 0, scrW, scrH, masterWindow.globalUiScale, bp);
        if (!result) return null;

        if (name === "wallpaper" && Config.wallpaperFullHeightPicker) {
            result.ry = 0;
            result.h = scrH;
            return result;
        }

        // Align the volume panel with the bar button, keeping it inside the bar.
        let volumeAnchor = OsdController.volumePanelAnchor;
        if (name === "volume" && (bp === "top" || bp === "bottom") && volumeAnchor
                && volumeAnchor.screen === masterWindow.screen) {
            let minX = Math.max(0, volumeAnchor.minX);
            let maxX = Math.min(scrW, volumeAnchor.maxX);
            if (maxX - minX < result.w) { minX = 0; maxX = scrW; }
            result.rx = Math.round(Math.max(minX, Math.min(maxX - result.w, volumeAnchor.centerX - result.w / 2)));
        }

        // Align the network panel with the Wi-Fi or Bluetooth bar button.
        let networkAnchor = OsdController.networkPanelAnchor;
        if ((name === "network" || name === "bluetooth") && (bp === "top" || bp === "bottom") && networkAnchor
                && networkAnchor.screen === masterWindow.screen) {
            let minX = Math.max(0, networkAnchor.minX);
            let maxX = Math.min(scrW, networkAnchor.maxX);
            if (maxX - minX < result.w) { minX = 0; maxX = scrW; }
            result.rx = Math.round(Math.max(minX, Math.min(maxX - result.w, networkAnchor.centerX - result.w / 2)));
        }

        // Keep the wide music panel centered with the weather/calendar container.
        if (name === "music") {
            let bar = popupBarRectangle();
            let scale = masterWindow.globalUiScale || 1;
            if (bp === "top" || bp === "bottom") {
                result.w = Math.min(Math.round(1360 * scale), scrW - Math.round(12 * scale));
                result.rx = Math.round((scrW - result.w) / 2);
            } else {
                result.w = Math.min(Math.round(1040 * scale), scrW - bar.width - Math.round(20 * scale));
            }
            result.h = Math.round(460 * scale);

        }

        if (["volume", "network", "bluetooth", "music", "calendar"].includes(name)) {
            return PanelPlacement.place(result, popupBarRectangle(), scrW, scrH, masterWindow.globalUiScale || 1);
        }

        let scale = masterWindow.globalUiScale || 1.0;
        let isFixed = (name === "guide" || name === "wallpaper" || name === "notifications" || name === "system" || name === "hidden");

        if (effHidden && !isFixed) {
            let offsetAdjustment = Math.round(46 * scale);
            let adjusted = {
                w: result.w,
                h: result.h,
                rx: result.rx,
                ry: result.ry,
                comp: result.comp,
                draggable: result.draggable
            };

            if (bp === "top") {
                adjusted.ry = Math.max(Math.round(6 * scale), result.ry - offsetAdjustment);
            } else if (bp === "bottom") {
                adjusted.ry = Math.min(masterWindow.height - result.h - Math.round(6 * scale), result.ry + offsetAdjustment);
            } else if (bp === "left" && name !== "calendar") {
                adjusted.rx = Math.max(Math.round(6 * scale), result.rx - offsetAdjustment);
            } else if (bp === "right" && name !== "calendar") {
                adjusted.rx = Math.min(masterWindow.width - result.w - Math.round(6 * scale), result.rx + offsetAdjustment);
            }

            return adjusted;
        }

        return result;
    }

    function recenterX(t, dynW) {
        let originalCenterX = t.rx + Math.floor(t.w / 2);
        return Math.floor(originalCenterX - (dynW / 2));
    }

    readonly property var targetLayout: {
        if (currentActive === "hidden" || currentActive === "") return null;
        if (!screenReady) return null;

        let t = getLayout(currentActive);
        if (!t || !t.w || !t.h || t.w < 10 || t.h < 10) return null;

        if (t.rx < -t.w - 50 || t.ry < -t.h - 50 ||
            t.rx > masterWindow.width + 50 || t.ry > masterWindow.height + 50) {
            return null;
        }

        let item = widgetCache[currentActive];
        let tw = t.w, th = t.h;
        if (item) {
            if (typeof item.targetMasterWidth === "number" && !isNaN(item.targetMasterWidth) && item.targetMasterWidth >= 50) {
                tw = item.targetMasterWidth;
            }
            if (typeof item.targetMasterHeight === "number" && !isNaN(item.targetMasterHeight) && item.targetMasterHeight >= 50) {
                th = item.targetMasterHeight;
            }
        }

        let x = (tw !== t.w) ? recenterX(t, tw) : t.rx;
        if (["volume", "network", "bluetooth", "music", "calendar"].includes(currentActive)) {
            let placed = PanelPlacement.place({w: tw, h: th, rx: x, ry: t.ry}, popupBarRectangle(),
                masterWindow.width, masterWindow.height, globalUiScale || 1);
            return { x: placed.rx, y: placed.ry, w: placed.w, h: placed.h };
        }
        return { x: x, y: t.ry, w: tw, h: th };
    }

    onTargetLayoutChanged: {
        if (!targetLayout || masterWindow.currentActive === "hidden" || !masterWindow.isVisible) return;
        if (!masterWindow.userMoved || !masterWindow.isCurrentDraggable) {
            masterWindow._animX = targetLayout.x;
            masterWindow._animY = targetLayout.y;
        }
        masterWindow._animW = targetLayout.w;
        masterWindow._animH = targetLayout.h;
        masterWindow._stageW = targetLayout.w;
        masterWindow._stageH = targetLayout.h;
    }

    onIsVisibleChanged: {
        if (isVisible) {
            widgetStack.forceActiveFocus();
        } else if (currentActive === "hidden" && !delayedClear.running) {
            for (let k in widgetCache) {
                let it = widgetCache[k];
                if (it) it.visible = false;
            }
        }
    }

    Item {
        id: animContainer
        x: masterWindow._animX
        y: masterWindow._animY
        width: masterWindow._animW
        height: masterWindow._animH
        clip: true

        DragHandler {
            id: windowDragHandler
            target: null
            acceptedButtons: Qt.LeftButton
            enabled: masterWindow.isCurrentDraggable

            property real startX: 0
            property real startY: 0

            onActiveChanged: {
                if (active) {
                    masterWindow.disableMorph = true;
                    startX = masterWindow._animX;
                    startY = masterWindow._animY;
                } else {
                    masterWindow.disableMorph = false;
                }
            }

            onTranslationChanged: {
                if (active) {
                    masterWindow.userMoved = true;
                    masterWindow._animX = startX + translation.x;
                    masterWindow._animY = startY + translation.y;
                }
            }
        }

        Item {
            id: contentStage
            width: masterWindow._stageW
            height: masterWindow._stageH
            x: (animContainer.width - width) / 2
            y: (animContainer.height - height) / 2
            transformOrigin: Item.Center

            scale: masterWindow.systemPanelActive || masterWindow.isVisible ? 1.0 : 0.96
            Behavior on scale {
                enabled: !masterWindow.systemPanelActive
                NumberAnimation {
                    duration: masterWindow.isVisible ? 160 : 100
                    easing.type: masterWindow.isVisible ? Easing.OutQuint : Easing.InCubic
                }
            }

            opacity: masterWindow.systemPanelActive || masterWindow.isVisible ? 1.0 : 0.0
            visible: masterWindow.isVisible || opacity > 0
            Behavior on opacity {
                enabled: !masterWindow.systemPanelActive
                NumberAnimation {
                    duration: masterWindow.isVisible ? 120 : 85
                    easing.type: Easing.OutCubic
                }
            }

            MouseArea {
                anchors.fill: parent
                // The card picker spans the screen. Let clicks outside its controls dismiss it.
                enabled: masterWindow.currentActive !== "wallpaper" || !Config.wallpaperFullHeightPicker
            }

            StackView {
                id: widgetStack
                anchors.fill: parent
                focus: true

                replaceEnter: null
                replaceExit: null
                pushEnter: null
                pushExit: null
                popEnter: null
                popExit: null

                Keys.onEscapePressed: (event) => {
                    switchWidget("hidden", "");
                    event.accepted = true;
                }

                onCurrentItemChanged: {
                    if (currentItem) currentItem.forceActiveFocus();
                }
            }
        }

        Behavior on x {
            enabled: !masterWindow.disableMorph && !masterWindow.systemPanelActive
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: Easing.OutCubic }
        }
        Behavior on y {
            enabled: !masterWindow.disableMorph && !masterWindow.systemPanelActive
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: Easing.OutCubic }
        }
        Behavior on width {
            enabled: !masterWindow.disableMorph && !masterWindow.systemPanelActive
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: Easing.OutCubic }
        }
        Behavior on height {
            enabled: !masterWindow.disableMorph && !masterWindow.systemPanelActive
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: Easing.OutCubic }
        }
    }

    function switchWidget(newWidget, arg, wifiSsid) {
        if (newWidget === "hidden" && masterWindow.isClosing && masterWindow.targetActive === "hidden") return;

        masterWindow.switchGeneration++;
        let gen = masterWindow.switchGeneration;
        masterWindow.targetActive = newWidget;

        if (newWidget !== "guide") {
            masterWindow.userMoved = false;
        }

        if (delayedClear.running) {
            delayedClear.stop();
        }
        exitSafetyTimer.stop();
        exitSafetyTimer.finish = null;

        if (newWidget === "hidden" || (masterWindow.systemPanelActive && newWidget !== "system")) {
            if (currentActive !== "hidden") {
                masterWindow.isClosing = true;

                let activeItem = widgetCache[currentActive] || widgetStack.currentItem;

                let finalizeClose = function() {
                    if (gen !== masterWindow.switchGeneration) return;
                    exitSafetyTimer.stop();
                    exitSafetyTimer.finish = null;
                    masterWindow.isClosing = false;
                    masterWindow.morphDuration = masterWindow.exitDuration;
                    masterWindow.disableMorph = true;
                    masterWindow.isVisible = false;
                    masterWindow.currentActive = "hidden";

                    for (let k in widgetCache) {
                        let it = widgetCache[k];
                        if (it) it.visible = false;
                    }
                    reportWidgetState();
                    if (newWidget !== "hidden") masterWindow.switchWidget(newWidget, arg, wifiSsid);
                };

                if (activeItem && typeof activeItem.startExit === "function") {
                    exitSafetyTimer.finish = finalizeClose;
                    exitSafetyTimer.restart();
                    activeItem.startExit(finalizeClose);
                } else {
                    finalizeClose();
                }
            }
        } else {
            masterWindow.isClosing = false;
            let targetScreen = resolveTargetScreen();
            if (targetScreen && masterWindow.screen !== targetScreen) {
                masterWindow.screen = targetScreen;
            }
            executeSwitch(newWidget, arg, gen, wifiSsid);
        }
    }

    function executeSwitch(newWidget, arg, gen, wifiSsid) {
        if (gen !== masterWindow.switchGeneration || newWidget === "hidden") return;

        let targetScreen = resolveTargetScreen();
        if (targetScreen && masterWindow.screen !== targetScreen) {
            masterWindow.screen = targetScreen;
        }

        let t = getLayout(newWidget);
        if (!t || !t.w || !t.h || t.w < 10 || t.h < 10) {
            Qt.callLater(function() {
                if (gen === masterWindow.switchGeneration) {
                    executeSwitch(newWidget, arg, gen, wifiSsid);
                }
            });
            return;
        }

        let cachedItem = ensureWidgetItem(newWidget, t);
        if (!cachedItem) {
            Qt.callLater(function() {
                if (gen === masterWindow.switchGeneration) {
                    executeSwitch(newWidget, arg, gen, wifiSsid);
                }
            });
            return;
        }

        if (gen !== masterWindow.switchGeneration) return;

        if (cachedItem.targetMasterWidth !== undefined)  cachedItem.targetMasterWidth  = t.w;
        if (cachedItem.targetMasterHeight !== undefined) cachedItem.targetMasterHeight = t.h;

        // A layer-shell namespace is assigned when the surface is created.
        if (newWidget === "system" && !masterWindow.systemPanelActive && masterWindow.isVisible) {
            masterWindow.isVisible = false;
        }

        let isComingFromHidden = (!masterWindow.isVisible || widgetStack.currentItem === null || masterWindow.currentActive === "hidden");
        const reopeningSystem = newWidget === "system" && masterWindow.systemPanelActive && cachedItem.visible;

        masterWindow.currentActive = newWidget;
        masterWindow.activeArg = arg;

        let finalW = (typeof cachedItem.targetMasterWidth === "number" && cachedItem.targetMasterWidth >= 50) ? cachedItem.targetMasterWidth : t.w;
        let finalH = (typeof cachedItem.targetMasterHeight === "number" && cachedItem.targetMasterHeight >= 50) ? cachedItem.targetMasterHeight : t.h;
        let finalX = (finalW !== t.w) ? recenterX(t, finalW) : t.rx;
        let finalY = t.ry;

        if (!masterWindow.userMoved || !masterWindow.isCurrentDraggable) {
            masterWindow._animX = finalX;
            masterWindow._animY = finalY;
        }
        masterWindow._animW = finalW;
        masterWindow._animH = finalH;
        masterWindow._stageW = finalW;
        masterWindow._stageH = finalH;

        if (isComingFromHidden) {
            masterWindow.disableMorph = true;
        } else {
            masterWindow.morphDuration = masterWindow.morphDurationSwitch;
            masterWindow.disableMorph = false;
        }

        if (newWidget === "wallpaper" && cachedItem.widgetArg !== undefined) cachedItem.widgetArg = arg;
        if (newWidget === "wallpaper" && cachedItem.refreshForDisplay !== undefined) cachedItem.refreshForDisplay();
        if (arg !== "" && cachedItem.activeMode !== undefined) cachedItem.activeMode = arg;
        if (arg !== "" && cachedItem.gotoTab !== undefined) cachedItem.gotoTab(arg);

        if (widgetStack.currentItem !== cachedItem) {
            widgetStack.replace(cachedItem, {}, StackView.Immediate);
        }

        for (let k in widgetCache) {
            let it = widgetCache[k];
            if (it && it !== cachedItem) {
                it.visible = false;
            }
        }
        cachedItem.visible = true;
        if (reopeningSystem) cachedItem.startEntrance();

        masterWindow.isVisible = true;
        if (newWidget === "network" && wifiSsid) cachedItem.requestWifiConnection(wifiSsid);

        if (isComingFromHidden) {
            Qt.callLater(function() {
                if (gen === masterWindow.switchGeneration && masterWindow.isVisible && masterWindow.currentActive === newWidget) {
                    masterWindow.disableMorph = false;
                }
            });
        }
    }

    Timer {
        id: exitSafetyTimer
        interval: 260
        property var finish: null
        onTriggered: if (finish) finish()
    }

    Timer {
        id: delayedClear
        interval: 120
        property int scheduledGeneration: -1
        onTriggered: {
            if (masterWindow.currentActive === "hidden" && scheduledGeneration === masterWindow.switchGeneration) {
                masterWindow.disableMorph = true;
                for (let k in widgetCache) {
                    let it = widgetCache[k];
                    if (it) it.visible = false;
                }
            }
        }
    }
}
