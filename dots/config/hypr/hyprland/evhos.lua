-- Managed EvhOS desktop shell bindings, glass surfaces, and app window rules.
-- Personal overrides belong in ~/.config/evhos/hypr-user.lua.

local home = os.getenv("HOME") or ""
local local_bin = home .. "/.local/bin"
local shell_qml = home .. "/.local/share/evhos/src/quickshell/Shell.qml"

-- Screenshot region directly to clipboard.
hl.unbind("SUPER + SHIFT + S")
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd('grim -g "$(slurp)" - | wl-copy'))

-- Keep tiled windows flush with the screen edges while retaining subtle focus dimming.
hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
hl.workspace_rule({ workspace = "f[1]", gaps_out = 0, gaps_in = 0 })
hl.window_rule({
    name = "flush-tiled-windows",
    match = { float = false },
    rounding = 0,
    border_size = 0,
})
hl.config({ decoration = { dim_inactive = true, dim_strength = 0.12 } })

-- EvhOS Shell controls.
hl.unbind("SUPER + SUPER_L")
hl.bind(
    "SUPER + SUPER_L",
    hl.dsp.exec_cmd("pgrep -f '[e]vhosd' >/dev/null && " .. local_bin .. "/evhos msg toggle launcher"),
    { release = true }
)
hl.unbind("SUPER + N")
hl.bind("SUPER + N", hl.dsp.exec_cmd("pgrep -f '[e]vhosd' >/dev/null && " .. local_bin .. "/evhos msg toggle system"))
hl.unbind("SUPER + I")
hl.bind("SUPER + I", hl.dsp.exec_cmd(local_bin .. "/evhos settings"))

-- Wallpaper switcher, Workspace Overview (Desktop Preview), Floating controls, and Screen Recorder.
hl.unbind("SUPER + S")
hl.bind(
    "SUPER + S",
    hl.dsp.exec_cmd('quickshell -p "' .. shell_qml .. '" ipc call main handleCommand toggle wallpaper ""')
)
hl.unbind("SUPER + W")
hl.bind(
    "SUPER + W",
    hl.dsp.exec_cmd('quickshell -p "' .. shell_qml .. '" ipc call workspaceOverview toggle')
)
hl.unbind("SUPER + U")
hl.bind(
    "SUPER + U",
    hl.dsp.exec_cmd('quickshell -p "' .. shell_qml .. '" ipc call floating toggle')
)
hl.unbind("SUPER + R")
hl.bind(
    "SUPER + R",
    hl.dsp.exec_cmd('quickshell -p "' .. shell_qml .. '" ipc call evhosRecorder toggle')
)

-- Navigate workspaces directly with Super+Left/Right.
hl.unbind("SUPER + left")
hl.unbind("SUPER + right")
hl.bind("SUPER + left", hl.dsp.focus({ workspace = "-1" }), { repeating = true })
hl.bind("SUPER + right", hl.dsp.focus({ workspace = "+1" }), { repeating = true })

-- Core EvhOS app shortcuts (Ski, Nimble, Color Picker, OCR).
hl.unbind("SUPER + E")
hl.bind("SUPER + E", hl.dsp.exec_cmd(local_bin .. "/ski"))
hl.unbind("SUPER + B")
hl.bind("SUPER + B", hl.dsp.exec_cmd(local_bin .. "/nimble"))
hl.unbind("SUPER + C")
hl.bind("SUPER + C", hl.dsp.exec_cmd("hyprpicker -a"))
hl.unbind("SUPER + SHIFT + T")
hl.bind("SUPER + SHIFT + T", hl.dsp.exec_cmd(home .. "/.config/hypr/scripts/ocr-select.sh"))

-- Use EvhOS brightness OSD when daemon is active.
hl.unbind("XF86MonBrightnessDown")
hl.unbind("XF86MonBrightnessUp")
hl.bind(
    "XF86MonBrightnessDown",
    hl.dsp.exec_cmd("pgrep -f '[e]vhosd' >/dev/null && " .. local_bin .. "/evhos brightness lower"),
    { locked = true, repeating = true }
)
hl.bind(
    "XF86MonBrightnessUp",
    hl.dsp.exec_cmd("pgrep -f '[e]vhosd' >/dev/null && " .. local_bin .. "/evhos brightness raise"),
    { locked = true, repeating = true }
)

-- Glass blur layer rules for EvhOS surfaces.
hl.layer_rule({ name = "evhos-glass-bar", match = { namespace = "^qs-custom-bar$" }, blur = true, ignore_alpha = 0.05 })
hl.layer_rule({ name = "evhos-glass-dock", match = { namespace = "^qs-dock$" }, blur = true, ignore_alpha = 0.05 })
hl.layer_rule({ name = "evhos-glass-widgets", match = { namespace = "^qs-master$" }, blur = true, ignore_alpha = 0.05 })
hl.layer_rule({
    name = "evhos-notification-center",
    match = { namespace = "^qs-master-system-panel$" },
    blur = true,
    ignore_alpha = 0.05,
    no_anim = true,
})
hl.layer_rule({ name = "evhos-glass-process-desk", match = { namespace = "^evhos-process-desk$" }, blur = true, ignore_alpha = 0.05 })
hl.layer_rule({ name = "evhos-glass-tray-menu", match = { namespace = "^traymenu$" }, blur = true, ignore_alpha = 0.05, no_anim = true })
hl.layer_rule({ name = "evhos-nacht-animation", match = { namespace = "^evhos-nacht-calendar$" }, no_anim = true })
hl.layer_rule({ name = "evhos-glass-osd", match = { namespace = "^osd$" }, blur = true, ignore_alpha = 0.05 })
hl.layer_rule({ name = "evhos-glass-launcher", match = { namespace = "^qs-applauncher$" }, blur = true, ignore_alpha = 0.05 })
hl.layer_rule({ name = "evhos-glass-overview", match = { namespace = "^evhos-workspace-overview$" }, blur = true, ignore_alpha = 0.05 })
hl.layer_rule({
    name = "evhos-screen-recorder",
    match = { namespace = "^evhos-screen-recorder$" },
    blur = true,
    ignore_alpha = 0.12,
    no_anim = true,
})

-- Floating glass treatment for HyprMod.
hl.window_rule({
    name = "hyprmod-glass",
    match = { class = "^io\\.github\\.bluemancz\\.hyprmod$" },
    float = true,
    size = "1200 750",
    center = true,
    rounding = 20,
    opacity = "1.0 override",
})

-- Preserve Ski's native background translucency with Hyprland blur.
hl.window_rule({
    name = "ski-glass",
    match = { class = "^ski-file-manager$" },
    opaque = false,
})

-- Centered translucent floating container for Ski's XDG file chooser.
hl.window_rule({
    name = "ski-chooser-glass",
    match = { class = "^ski-chooser$" },
    float = true,
    size = "(monitor_w*0.58) (monitor_h*0.72)",
    center = true,
    rounding = 20,
    border_size = 0,
    opaque = false,
    opacity = "0.84 override",
})

-- Let the EvhOS launcher discover Flatpak entries if installed.
hl.env("XDG_DATA_DIRS", home .. "/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share")
