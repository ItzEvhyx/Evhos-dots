local vars = require("variables")
local fn   = require("utils.functions")
local shell_qml = (os.getenv("HOME") or "") .. "/.local/share/evhos/src/quickshell/Shell.qml"

hl.config({
    gestures = {
        workspace_swipe_distance                 = 700,
        workspace_swipe_cancel_ratio             = 0.15,
        workspace_swipe_min_speed_to_force       = 5,
        workspace_swipe_direction_lock           = true,
        workspace_swipe_direction_lock_threshold = 10,
        workspace_swipe_create_new               = true,
    },
})

hl.gesture({ fingers = vars.workspaceSwipeFingers, direction = "horizontal", action = "workspace" })
-- Native overview swipe: respond when the gesture starts, once per swipe.
hl.gesture({
    fingers = 3,
    direction = "up",
    disable_inhibit = true,
    action = {
        start = function()
            hl.exec_cmd('quickshell -p "' .. shell_qml .. '" ipc call workspaceOverview openOverview')
        end,
    },
})
hl.gesture({
    fingers = 3,
    direction = "down",
    disable_inhibit = true,
    action = {
        start = function()
            hl.exec_cmd('quickshell -p "' .. shell_qml .. '" ipc call workspaceOverview closeOverview')
        end,
    },
})
hl.gesture({
    fingers   = vars.gestureFingersMore,
    direction = "down",
    action    = function()
        hl.exec_cmd(vars.sleepGestureCmd)
    end,
})
