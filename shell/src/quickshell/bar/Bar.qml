import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import "../reusables"
import "../"

Variants {
    id: bars
    property var entrance: null
    model: Quickshell.screens

    delegate: Component {
        PanelWindow {
            id: barWindowRoot
            WlrLayershell.namespace: "qs-custom-bar" // local glass style
            visible: barConfigReady && !shouldHideForRedact
            readonly property real loginProgress: bars.entrance ? bars.entrance.progress : 1
            readonly property real loginSlide: (1 - loginProgress) * (barHeight + edgePadding + cornerRadius + s(6))
            readonly property bool loginPrepared: !!bars.entrance && bars.entrance.active
                && barConfigReady && isStartupReady && !!screen

            onLoginPreparedChanged: {
                if (loginPrepared) bars.entrance.reportReady("barScreens", screen.name);
            }

            property bool pendingReload: false
            property bool isRedacting: false

            property bool hideBarInRedactor: {
                let dummy = configRevision;
                if (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.widgets && Config.rawSettings.widgets.hideBarInRedactor !== undefined) {
                    return Config.rawSettings.widgets.hideBarInRedactor;
                }
                if (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar && Config.rawSettings.bar.hideBarInRedactor !== undefined) {
                    return Config.rawSettings.bar.hideBarInRedactor;
                }
                return true;
            }

            property bool shouldHideForRedact: isRedacting && hideBarInRedactor

            property var activeToplevel: ToplevelManager.activeToplevel
            property bool isFullscreenActive: {
                if (!activeToplevel || !activeToplevel.fullscreen) return false;
                if (activeToplevel.screens && activeToplevel.screens.length > 0) {
                    return activeToplevel.screens.indexOf(barWindowRoot.screen) !== -1;
                }
                return true;
            }

            onIsFullscreenActiveChanged: {
                if (barWindowRoot.isFullscreenActive) {
                    OsdController.isFullscreen = true;
                } else if (!OsdController.screen || OsdController.screen === barWindowRoot.screen) {
                    OsdController.isFullscreen = false;
                }
            }

            WlrLayershell.keyboardFocus: (barWindowRoot.isNotifOpen || barWindowRoot.isSysOpen)
                ? WlrKeyboardFocus.OnDemand
                : WlrKeyboardFocus.None

            property int configRevision: 0

            Connections {
                target: (typeof Config !== "undefined") ? Config : null
                function onSettingsLoaded() {
                    barWindowRoot.configRevision++;
                }
                function onDataReadyChanged() {
                    barWindowRoot.configRevision++;
                }
                function onRawSettingsChanged() {
                    barWindowRoot.configRevision++;
                }
            }

            Component.onCompleted: {
                if (typeof Config !== "undefined" && Config.dataReady) {
                    barWindowRoot.configRevision++;
                }
            }

            property string barStyle: {
                let dummy = configRevision;
                if (typeof Config === "undefined" || !Config.rawSettings || !Config.rawSettings.bar) return "modular";
                let s = Config.rawSettings.bar.style;
                if (typeof s === "string") return s;
                if (s && typeof s === "object") {
                    if (s.fill || s.mode === "fill") return "fill";
                    if (s.solid || s.mode === "solid") return "solid";
                }
                return "modular";
            }
            property bool isFill: barStyle === "fill"
            property bool isSolid: barStyle === "solid" || barStyle === "fill"
            property bool distinctPills: {
                let dummy = configRevision;
                return (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar && Config.rawSettings.bar.distinctPills !== undefined) ? Config.rawSettings.bar.distinctPills : false;
            }
            property bool centerByEdges: {
                let dummy = configRevision;
                return (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar && Config.rawSettings.bar.centerByEdges !== undefined) ? Config.rawSettings.bar.centerByEdges : true;
            }

            property bool barConfigReady: {
                let dummy = configRevision;
                if (typeof Config === "undefined") return true;
                if (Config.dataReady !== undefined) return Config.dataReady;
                return true;
            }

            // local double-click reveal v1
            readonly property bool localUsesHyprland: Boolean(Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"))
            property bool localWorkspaceBusy: true
            property string localWorkspaceKey: ""
            property bool localEdgeRevealed: false

            function localResetReveal() {
                localEdgeRevealed = false;
                hideTimer.stop();
            }
            onLocalWorkspaceBusyChanged: localResetReveal()
            onLocalWorkspaceKeyChanged: localResetReveal()
            onAutohideChanged: localResetReveal()

            Timer {
                id: localWorkspaceRefresh
                interval: 20
                onTriggered: {
                    if (localWorkspacePoller.running) restart();
                    else localWorkspacePoller.running = true;
                }
            }
            Connections {
                target: barWindowRoot.localUsesHyprland ? Hyprland : null
                function onRawEvent(event) {
                    if (!event || !event.name) return;
                    if (["workspace", "workspacev2", "focusedmon", "focusedmonv2", "activespecial", "activespecialv2"].includes(event.name))
                        barWindowRoot.localResetReveal();
                    if (["workspace", "workspacev2", "focusedmon", "focusedmonv2", "openwindow", "closewindow", "movewindow", "movewindowv2", "activespecial", "activespecialv2", "fullscreen", "createworkspace", "createworkspacev2", "destroyworkspace", "destroyworkspacev2", "monitoradded", "monitoraddedv2", "monitorremoved", "monitorremovedv2", "changefloatingmode"].includes(event.name))
                        localWorkspaceRefresh.restart();
                }
            }
            Timer {
                interval: 100
                repeat: false
                running: barWindowRoot.localUsesHyprland
                triggeredOnStart: true
                onTriggered: if (!localWorkspacePoller.running) localWorkspacePoller.running = true
            }
            Process {
                id: localWorkspacePoller
                command: ["bash", "-c", "{ hyprctl -j monitors && hyprctl -j workspaces; } | jq -s ."]
                stdout: StdioCollector {
                    onStreamFinished: {
                        try {
                            let data = JSON.parse(this.text);
                            let mon = data[0].find(m => barWindowRoot.screen && m.name === barWindowRoot.screen.name);
                            if (!mon) return;
                            let ws = data[1].find(w => w.id === mon.activeWorkspace.id);
                            let special = mon.specialWorkspace && mon.specialWorkspace.id
                                ? data[1].find(w => w.id === mon.specialWorkspace.id) : null;
                            if (!ws) return;
                            barWindowRoot.localWorkspaceKey = String(ws.id) + ":" + (special ? special.id : 0);
                            barWindowRoot.localWorkspaceBusy = ws.windows > 0 || !!(special && special.windows > 0);
                        } catch (e) {}
                    }
                }
            }

            property bool autohide: {
                if (localUsesHyprland) return localWorkspaceBusy;
                let dummy = configRevision;
                return (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar && Config.rawSettings.bar.autohide !== undefined) ? Config.rawSettings.bar.autohide : false;
            }
            property int autohideTimeout: {
                let dummy = configRevision;
                return (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar && Config.rawSettings.bar.autohideTimeout !== undefined) ? Config.rawSettings.bar.autohideTimeout : 1000;
            }
            property real barOpacity: 0.78 // local glass style
            readonly property bool hoverableNotch: barStyle === "solid" && barPosition === "top"
            property real notchHoverProgress: hoverableNotch && isRevealed && !positionChanging && loginProgress === 1
                && (barHover.hovered || (TrayMenuController.isVisible && TrayMenuController.screen === screen)) ? 1 : 0
            Behavior on notchHoverProgress { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            readonly property real notchHoverHeightGrowth: 0.10
            readonly property real notchScaleX: Math.max(1, Math.min(1 + 0.06 * notchHoverProgress,
                horizontalAvailableWidth / Math.max(1, currentBarMaxX - currentBarMinX)))
            readonly property real notchScaleY: 1 + notchHoverHeightGrowth * notchHoverProgress
            readonly property real notchHoverHeadroom: hoverableNotch ? Math.ceil(barHeight * notchHoverHeightGrowth) : 0
            readonly property real notchPivotX: horizontalAvailableWidth / 2
            readonly property real scaledBarMinX: notchPivotX + (currentBarMinX - notchPivotX) * notchScaleX
            readonly property real scaledBarMaxX: notchPivotX + (currentBarMaxX - notchPivotX) * notchScaleX

            HoverHandler {
                id: barHover
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            }

            Timer {
                id: hideTimer
                interval: barWindowRoot.autohideTimeout
                onTriggered: barWindowRoot.localEdgeRevealed = false
            }

            function checkHideTimer() {
                if (localEdgeRevealed && !barHover.hovered && barWindowRoot.autohide && !localPanelOpen) {
                    hideTimer.restart();
                } else {
                    hideTimer.stop();
                }
            }

            Connections {
                target: barHover
                function onHoveredChanged() { barWindowRoot.checkHideTimer(); }
            }

            property bool statsPanelOpen: false // evhos-process-desk-v1
            readonly property bool localPanelOpen: statsPanelOpen || isNotifOpen || isSysOpen || BarGeometry.holdsOpen(screen ? screen.name : "") || (TrayMenuController.isVisible && TrayMenuController.screen === barWindowRoot.screen)
            onLocalPanelOpenChanged: checkHideTimer()

            // Only the hidden panel's thin input strip catches the double-click.
            // Visible controls keep their normal click behavior.
            MouseArea {
                anchors.fill: parent
                z: 100000
                enabled: barWindowRoot.autohide && !barWindowRoot.isRevealed && !barWindowRoot.shouldHideForRedact
                acceptedButtons: Qt.LeftButton
                onDoubleClicked: function(mouse) {
                    barWindowRoot.localEdgeRevealed = true;
                    hideTimer.stop();
                    barWindowRoot.checkHideTimer();
                    mouse.accepted = true;
                }
            }

            property bool isRevealed: {
                if (shouldHideForRedact) return false;
                if (!autohide) return true;
                if (bars.entrance && bars.entrance.sliding) return true;
                if (localPanelOpen) return true;
                if (localEdgeRevealed) return true;
                return false;
            }

            IpcHandler {
                target: "topbar"
                function setRedactMode(active: string): void {
                    barWindowRoot.isRedacting = (active === "true" || active === "1");
                }
                function forceReload() {
                    Quickshell.reload(true)
                }
                function queueReload() {
                    if (!barWindowRoot.isNotifOpen && !barWindowRoot.isSysOpen) {
                        Quickshell.reload(true)
                    } else {
                        barWindowRoot.pendingReload = true
                    }
                }
                function toggleUpdate() {
                    let target = null;
                    let layout = barWindowRoot.isVertical ? verticalLoader.item : horizontalLoader.item;
                    if (layout) target = layout.getWidget("left");
                    if (target && typeof target.toggleUpdate === "function") {
                        target.toggleUpdate();
                    }
                }
            }

            required property var modelData
            screen: modelData

            property string barPosition: {
                let dummy = configRevision;
                return (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar && Config.rawSettings.bar.position !== undefined) ? Config.rawSettings.bar.position : "top";
            }
            property bool positionChanging: false

            property real barWidthPercent: {
                let dummy = configRevision;
                return (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar && Config.rawSettings.bar.width !== undefined) ? Config.rawSettings.bar.width : 100;
            }
            property real edgePadding: (barPosition === "top" && barStyle === "solid") ? 0 : ((autohide && !isFill) ? s(4) : 0) // local notch
            readonly property real systemPanelInset: !isVertical && isSysOpen ? BarGeometry.systemPanelInset : 0
            readonly property real horizontalAvailableWidth: Math.max(0, width - systemPanelInset)
            property real effectiveBarWidth: Math.round(isVertical ? width
                : Math.max(0, horizontalAvailableWidth - (autohide ? edgePadding * 2 : 0)) * (barWidthPercent / 100.0))
            property real horizontalOffset: Math.round(isVertical ? 0 : (horizontalAvailableWidth - effectiveBarWidth) / 2)

            property real effectiveBarHeight: Math.round(!isVertical ? barWindowRoot.height : ((barWindowRoot.height - (autohide ? edgePadding * 2 : 0)) * (barWidthPercent / 100.0)))
            property real verticalOffset: Math.round(!isVertical ? 0 : ((barWindowRoot.height - effectiveBarHeight) / 2))

            readonly property var horizontalLayout: horizontalLoader.item
            readonly property var verticalLayout: verticalLoader.item

            property real currentBarMinX: (horizontalLayout && horizontalLayout.dynamicMaxX > horizontalLayout.dynamicMinX) ? horizontalLayout.dynamicMinX : horizontalOffset
            property real currentBarMaxX: (horizontalLayout && horizontalLayout.dynamicMaxX > horizontalLayout.dynamicMinX) ? horizontalLayout.dynamicMaxX : (horizontalOffset + effectiveBarWidth)

            property real currentBarMinY: (verticalLayout && verticalLayout.dynamicMaxY > verticalLayout.dynamicMinY) ? verticalLayout.dynamicMinY : verticalOffset
            property real currentBarMaxY: (verticalLayout && verticalLayout.dynamicMaxY > verticalLayout.dynamicMinY) ? verticalLayout.dynamicMaxY : (verticalOffset + effectiveBarHeight)

            property bool fillAttached: isFill && (isVertical
                ? (currentBarMinY > 0.5 || currentBarMaxY < barWindowRoot.height - 0.5)
                : (currentBarMinX > 0.5 || currentBarMaxX < barWindowRoot.width - 0.5))

            Timer {
                id: positionChangeTimer
                interval: 200
                onTriggered: barWindowRoot.positionChanging = false
            }

            onBarPositionChanged: {
                barWindowRoot.positionChanging = true;
                positionChangeTimer.restart();
            }

            property bool isVertical: barPosition === "left" || barPosition === "right"

            readonly property var publishedGeometry: {
                if (!screen) return null;
                let sw = screen.width, sh = screen.height;
                let margin = (isFill || autohide) ? 0 : s(4);
                let thick = barHeight + edgePadding + margin;
                const topSlide = barPosition === "top" && horizontalLayout
                    ? horizontalLayout.slideOffsetY * notchScaleY - loginSlide : 0;
                const bottom = margins.top + (baseOffsetY + barHeight) * notchScaleY + topSlide;
                return {
                    position: barPosition,
                    x: isVertical ? (barPosition === "right" ? sw - thick : margin) : scaledBarMinX,
                    y: isVertical ? currentBarMinY : (barPosition === "bottom" ? sh - thick : margin),
                    width: isVertical ? barHeight + edgePadding : Math.max(1, scaledBarMaxX - scaledBarMinX),
                    height: isVertical ? Math.max(1, currentBarMaxY - currentBarMinY) : (barHeight + edgePadding) * notchScaleY,
                    backgroundOpacity: barOpacity,
                    revealed: isRevealed && !shouldHideForRedact,
                    workspaceEmpty: localWorkspaceKey !== "" && !localWorkspaceBusy,
                    fullscreen: isFullscreenActive,
                    notchCenterX: margins.left + (scaledBarMinX + scaledBarMaxX) / 2,
                    notchBottom: visible && !positionChanging ? Math.max(0, bottom) : 0,
                    notchBottomLimit: margins.top + baseOffsetY + barHeight + notchHoverHeadroom
                };
            }
            onPublishedGeometryChanged: if (screen && publishedGeometry) BarGeometry.publish(screen.name, publishedGeometry)
            Component.onDestruction: if (screen) BarGeometry.remove(screen.name)

            property real baseScale: Scaler.baseScale

            function s(val) {
                return Math.round(Scaler.s(val));
            }

            readonly property real baseThickness: 40
            readonly property real minThickness: 28
            readonly property real maxThickness: 48
            property real thicknessSetting: {
                let dummy = configRevision;
                let v = (typeof Config !== "undefined" && Config.rawSettings && Config.rawSettings.bar && Config.rawSettings.bar.height !== undefined) ? Number(Config.rawSettings.bar.height) : baseThickness;
                if (isNaN(v)) v = baseThickness;
                return Math.max(minThickness, Math.min(maxThickness, v));
            }
            property real contentRatio: thicknessSetting / baseThickness

            function cs(val) {
                return Math.round(Scaler.s(val) * contentRatio);
            }

            property int barHeight: s(thicknessSetting)
            property real cornerRadius: s(12)

            property real baseOffsetY: {
                if (barPosition === "bottom") {
                    return isFill ? (barWindowRoot.height - barWindowRoot.barHeight) : (barWindowRoot.height - barWindowRoot.barHeight - edgePadding);
                } else {
                    return isFill ? 0 : edgePadding;
                }
            }

            anchors {
                top: barPosition === "top" || barWindowRoot.isVertical
                bottom: barPosition === "bottom" || barWindowRoot.isVertical
                left: barPosition === "left" || !barWindowRoot.isVertical
                right: barPosition === "right" || !barWindowRoot.isVertical
            }

            implicitHeight: barWindowRoot.isVertical ? 0 : barHeight + (isFill ? cornerRadius : edgePadding) + notchHoverHeadroom
            implicitWidth: barWindowRoot.isVertical ? (barHeight + (isFill ? cornerRadius : edgePadding)) : 0

            margins {
                top: (isFill || (barPosition === "top" && barStyle === "solid")) ? 0 : (barPosition === "bottom" ? 0 : (autohide ? 0 : s(4))) // local notch
                bottom: isFill ? 0 : (barPosition === "top" ? 0 : (autohide ? 0 : s(4)))
                left: isFill ? 0 : (barPosition === "right" ? 0 : (autohide ? 0 : s(4)))
                right: isFill ? 0 : (barPosition === "left" ? 0 : (autohide ? 0 : s(4)))
            }

            exclusiveZone: (!barConfigReady || autohide || shouldHideForRedact) ? 0 : barHeight
            color: "transparent"

            property real activeMaskHeight: shouldHideForRedact ? 0 : ((autohide && !isRevealed) ? s(4) : (isVertical ? (isFill ? barWindowRoot.height : (effectiveBarHeight + edgePadding * 2)) : (isFill ? (barHeight + cornerRadius) : (barHeight + edgePadding))))
            property real activeMaskWidth: shouldHideForRedact ? 0 : ((autohide && !isRevealed) ? s(4) : (isVertical ? (isFill ? (barHeight + cornerRadius) : (barHeight + edgePadding)) : (isFill ? barWindowRoot.width : (effectiveBarWidth + edgePadding * 2))))

            mask: Region {
                Region {
                    x: barWindowRoot.isVertical ? (barWindowRoot.barPosition === "right" ? (barWindowRoot.width - barWindowRoot.activeMaskWidth) : 0) : barWindowRoot.scaledBarMinX
                    y: barWindowRoot.isVertical ? barWindowRoot.currentBarMinY : (barWindowRoot.barPosition === "bottom" ? barWindowRoot.baseOffsetY : 0)
                    width: barWindowRoot.loginProgress < 1 ? 0 : (barWindowRoot.isVertical ? barWindowRoot.activeMaskWidth : (barWindowRoot.scaledBarMaxX - barWindowRoot.scaledBarMinX))
                    height: barWindowRoot.isVertical ? (barWindowRoot.currentBarMaxY - barWindowRoot.currentBarMinY)
                        : (isFill ? barWindowRoot.barHeight : barWindowRoot.activeMaskHeight * barWindowRoot.notchScaleY)
                }
                Region {
                    x: barWindowRoot.isVertical ? (barWindowRoot.barPosition === "right" ? (barWindowRoot.width - barWindowRoot.barHeight - barWindowRoot.cornerRadius) : barWindowRoot.barHeight) : 0
                    y: barWindowRoot.isVertical ? 0 : (barWindowRoot.barPosition === "bottom" ? (barWindowRoot.baseOffsetY - barWindowRoot.cornerRadius) : (barWindowRoot.baseOffsetY + barWindowRoot.barHeight))
                    width: (barWindowRoot.loginProgress === 1 && barWindowRoot.isFill && !barWindowRoot.fillAttached) ? barWindowRoot.cornerRadius : 0
                    height: (barWindowRoot.isFill && !barWindowRoot.fillAttached) ? barWindowRoot.cornerRadius : 0
                }
                Region {
                    x: barWindowRoot.isVertical ? (barWindowRoot.barPosition === "right" ? (barWindowRoot.width - barWindowRoot.barHeight - barWindowRoot.cornerRadius) : barWindowRoot.barHeight) : (barWindowRoot.width - barWindowRoot.cornerRadius)
                    y: barWindowRoot.isVertical ? (barWindowRoot.height - barWindowRoot.cornerRadius) : (barWindowRoot.barPosition === "bottom" ? (barWindowRoot.baseOffsetY - barWindowRoot.cornerRadius) : (barWindowRoot.baseOffsetY + barWindowRoot.barHeight))
                    width: (barWindowRoot.loginProgress === 1 && barWindowRoot.isFill && !barWindowRoot.fillAttached) ? barWindowRoot.cornerRadius : 0
                    height: (barWindowRoot.isFill && !barWindowRoot.fillAttached) ? barWindowRoot.cornerRadius : 0
                }
            }

            readonly property string activeWidget: screen && BarGeometry.popupScreen === screen.name
                ? BarGeometry.activePopup : "hidden"
            property bool isNotifOpen: activeWidget === "notifications"
            property bool isSysOpen: activeWidget === "system"

            onActiveWidgetChanged: {
                if (!barWindowRoot.isNotifOpen && !barWindowRoot.isSysOpen && barWindowRoot.pendingReload) {
                    barWindowRoot.pendingReload = false;
                    Quickshell.reload(true);
                }
            }

            property bool isStartupReady: false
            Timer { interval: 10; running: true; onTriggered: barWindowRoot.isStartupReady = true }

            property bool startupCascadeFinished: false
            Timer { interval: 1050; running: true; onTriggered: barWindowRoot.startupCascadeFinished = true }

            property bool fastPollerLoaded: false
            property bool isDataReady: fastPollerLoaded
            Timer { interval: 400; running: true; onTriggered: barWindowRoot.isDataReady = true }

            Loader {
                id: verticalLoader
                anchors.fill: parent
                active: barWindowRoot.isVertical
                opacity: barWindowRoot.loginProgress
                transform: Translate { x: barWindowRoot.barPosition === "right" ? barWindowRoot.loginSlide : -barWindowRoot.loginSlide }
                sourceComponent: Component {
                    SideBar {
                        id: verticalWrapper
                        barWindow: barWindowRoot
                        property real hideOffsetX: {
                            if (!barWindowRoot || barWindowRoot.isRevealed) return 0;
                            let offset = barWindowRoot.barHeight + barWindowRoot.edgePadding + barWindowRoot.s(10);
                            return barWindowRoot.barPosition === "right" ? offset : -offset;
                        }
                        transform: Translate {
                            x: verticalWrapper.hideOffsetX
                            Behavior on x { NumberAnimation { duration: 250; easing.type: Easing.OutQuint } }
                        }
                    }
                }
            }

            Loader {
                id: horizontalLoader
                anchors.fill: parent
                anchors.rightMargin: barWindowRoot.systemPanelInset
                anchors.bottomMargin: barWindowRoot.notchHoverHeadroom
                clip: barWindowRoot.systemPanelInset > 0
                active: !barWindowRoot.isVertical
                opacity: barWindowRoot.loginProgress
                transform: [
                    Scale {
                        origin.x: barWindowRoot.notchPivotX
                        xScale: barWindowRoot.notchScaleX
                        yScale: barWindowRoot.notchScaleY
                    },
                    Translate { y: barWindowRoot.barPosition === "bottom" ? barWindowRoot.loginSlide : -barWindowRoot.loginSlide }
                ]
                sourceComponent: Component {
                    TopBar {
                        barWindow: barWindowRoot
                    }
                }
            }
        }
    }
}
