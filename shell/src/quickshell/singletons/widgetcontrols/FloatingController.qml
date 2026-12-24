pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../../"

Item {
    id: controller

    signal dismissRequested()
    signal toggleRequested(var screen)
    signal setIndexRequested(var screen, string index)
    signal showSystemUsageRequested(var screen)
    signal showNotesRequested(var screen)
    signal showClipboardRequested(var screen)

    function targetScreen(screen) {
        if (screen) return screen;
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
        if (Quickshell.cursorScreen) return Quickshell.cursorScreen;
        return Quickshell.screens && Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }

    function toggle(screen) {
        let target = targetScreen(screen);
        if (target) controller.toggleRequested(target);
    }

    function setIndex(index, screen) {
        let target = targetScreen(screen);
        if (target) controller.setIndexRequested(target, index);
    }

    function showSystemUsage(screen) {
        let target = targetScreen(screen);
        if (target) controller.showSystemUsageRequested(target);
    }

    function showNotes(screen) {
        let target = targetScreen(screen);
        if (target) controller.showNotesRequested(target);
    }

    function showClipboard(screen) {
        let target = targetScreen(screen);
        if (target) controller.showClipboardRequested(target);
    }

    IpcHandler {
        target: "floating"

        function toggle() {
            controller.toggle(null);
        }

        function setIndex(index: string) {
            controller.setIndex(index, null);
        }

        function showSystemUsage() {
            controller.showSystemUsage(null);
        }

        function showNotes() {
            controller.showNotes(null);
        }

        function showClipboard() {
            controller.showClipboard(null);
        }

        function close() {
            controller.dismissRequested();
        }

        function forceReload() {
            Quickshell.reload(true)
        }
    }
}
