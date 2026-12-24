import QtQuick
import Quickshell
import Quickshell.Io
import "widgets"
import "desktop"
import "recording"
import "login"

ShellRoot {
    id: shellRoot

    readonly property string activeIconPack: IconPacks.selected
    readonly property bool configPerformanceMode: !!(Config.getSetting("general", {}).performance)
    readonly property bool performanceMode: configPerformanceMode || GameMode.active
    readonly property bool quickactionsEnabled: Config.getSetting("general", {}).quickactions !== false
    readonly property bool dockEnabled: Config.getSetting("dock", {}).enabled !== false

    LoginEntrance {
        id: loginEntrance
        settingsReady: Config.dataReady
        wallpaperEnabled: !shellRoot.configPerformanceMode
        dockEnabled: shellRoot.dockEnabled
    }

    Loader {
        active: !configPerformanceMode
        sourceComponent: WallpaperEngine {}
    }

    Connections {
        target: Quickshell
        function onReloadCompleted() { Quickshell.inhibitReloadPopup() }
        function onReloadFailed(errorString) { Quickshell.inhibitReloadPopup() }
    }

    LazyLoader {
        id: screenshotLoader
        ScreenshotOverlay {}
    }

    function ensureScreenshotOverlay() {
        if (!screenshotLoader.item) screenshotLoader.active = true;
        return screenshotLoader.item;
    }

    IpcHandler {
        target: "screenshotOverlay"

        function toggle(img: string, editMode: string, audioPrefs: string, cGeom: string, cGeomVideo: string, cMode: string, cBackend: string, targetMon: string): void {
            let overlay = ensureScreenshotOverlay();
            if (overlay) overlay.toggleOverlay(img, editMode, audioPrefs, cGeom, cGeomVideo, cMode, cBackend, targetMon);
        }

        function activate(img: string, editMode: string, audioPrefs: string, cGeom: string, cGeomVideo: string, cMode: string, cBackend: string, targetMon: string): void {
            let overlay = ensureScreenshotOverlay();
            if (overlay) overlay.activate(img, editMode, audioPrefs, cGeom, cGeomVideo, cMode, cBackend, targetMon);
        }

        function deactivate(): void {
            if (screenshotLoader.item) screenshotLoader.item.deactivate();
        }
    }

    WorkspaceOverviewWindow {}
    PrivacyOverlay {}
    DesktopPresetOverlay {}
    Main {}
    Loader {
        asynchronous: loginEntrance.active
        sourceComponent: Bar { entrance: loginEntrance }
    }
    ScreenRecorder {}
    Lock { id: sessionLock }
    Binding { target: NachtCalendar; property: "locked"; value: sessionLock.sessionLocked }
    NachtOverlay {}
    WidgetRedactor {}
    LockRedactor {}

    Launcher {}
    Clipboard {}    

    Polkit {}
    WellbeingLimitOverlay {}
    PopoutManager {}

    Loader {
        active: dockEnabled
        asynchronous: loginEntrance.active
        sourceComponent: Dock { entrance: loginEntrance }
    }

    Loader {
        active: !performanceMode
        sourceComponent: Idle {}
    }
    Variants {
        model: performanceMode ? [] : Quickshell.screens
        delegate: WidgetLoader {
            required property var modelData
            screen: modelData
            monitorName: modelData.name
        }
    }
    Loader {
        active: !performanceMode && quickactionsEnabled
        sourceComponent: Floating {}
    }

    Component.onCompleted: {
        Qt.application.organization = "evhos";
        Qt.application.domain = "evhos.org";
        Qt.application.name = "evhos";
        FirstLaunch.checkFirstLaunch();
        SysNotif.checkBattery();
    }
}
