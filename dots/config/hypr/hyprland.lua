local home = os.getenv("HOME")
local xdg_config = os.getenv("XDG_CONFIG_HOME") or (home .. "/.config")
local hypr = xdg_config .. "/hypr"
local evhos_cfg = xdg_config .. "/evhos"
package.path = package.path .. ";" .. hypr .. "/?.lua;" .. evhos_cfg .. "/?.lua"

-- Create a file if it doesn't exist, optionally with initial content
local function maybe_create(file, content)
    local f = io.open(file, "r")
    if f then
        f:close()
        return
    end
    f = io.open(file, "w")
    if f then
        if content then f:write(content) end
        f:close()
    end
end

-- Copy src to dst, but only if dst doesn't already exist
local function maybe_copy(src, dst)
    local out = io.open(dst, "r")
    if out then
        out:close()
        return
    end
    local input = io.open(src, "r")
    if not input then return end
    out = io.open(dst, "w")
    if out then
        out:write(input:read("*a"))
        out:close()
    end
    input:close()
end

-- Load a Lua file safely if it exists
local function safe_dofile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    f:close()
    return dofile(path)
end

-- Maybe set current colours to defaults
maybe_copy(hypr .. "/scheme/default.lua", hypr .. "/scheme/current.lua")

-- User variable overrides (Caelestia pattern: kept in ~/.config/evhos/ so updates never conflict)
maybe_create(evhos_cfg .. "/hypr-vars.lua", "return {}\n")
local overrides = safe_dofile(evhos_cfg .. "/hypr-vars.lua")
if type(overrides) == "table" then
    local vars = require("variables")
    for k, v in pairs(overrides) do
        vars[k] = v
    end
end

-- Default monitor conf
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = 1,
})

-- Managed Hyprland + EvhOS configs
require("hyprland.env")
require("hyprland.general")
require("hyprland.input")
require("hyprland.misc")
require("hyprland.animations")
require("hyprland.decoration")
require("hyprland.group")
require("hyprland.execs")
require("hyprland.rules")
require("hyprland.gestures")
require("hyprland.keybinds")
require("hyprland.evhos")

-- HyprMod GUI-managed settings (~/.config/hypr/hyprland-gui.lua)
maybe_create(hypr .. "/hyprland-gui.lua", "-- Managed by HyprMod\n")
safe_dofile(hypr .. "/hyprland-gui.lua")

-- Personal user overrides (~/.config/evhos/hypr-user.lua — never overwritten on update)
maybe_create(evhos_cfg .. "/hypr-user.lua", "-- Personal Hyprland overrides (never overwritten by EvhOS updates)\n")
safe_dofile(evhos_cfg .. "/hypr-user.lua")
