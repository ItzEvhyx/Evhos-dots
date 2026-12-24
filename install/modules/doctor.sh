#!/usr/bin/env bash
# EvhOS-dots health & feature verification script.

set -euo pipefail
source "$PROJECT_ROOT/install/lib/common.sh"

pass=0; warn=0; fail=0

check_ok()   { pass=$((pass + 1)); log_ok "$*"; }
check_warn() { warn=$((warn + 1)); log_warn "$*"; }
check_fail() { fail=$((fail + 1)); log_err "$*"; }

check_cmd() {
    local bin="$1" label="$2" req="${3:-req}"
    if command -v "$bin" >/dev/null 2>&1 || [[ -x "$HOME/.local/bin/$bin" ]]; then
        check_ok "$label ($bin)"
    elif [[ "$req" == "opt" ]]; then
        check_warn "$label ($bin not found — optional)"
    else
        check_fail "$label ($bin missing)"
    fi
}

log_section "EvhOS Core Shell & Compositor"
check_cmd hyprland   "Hyprland compositor"
check_cmd quickshell "Quickshell runtime"
check_cmd evhos      "EvhOS CLI"
check_cmd evhosd     "EvhOS daemon"
check_cmd matugen    "Matugen color engine"

if [[ -f "${XDG_DATA_HOME:-$HOME/.local/share}/evhos/src/quickshell/Shell.qml" ]]; then
    check_ok "Shell.qml present"
else
    check_fail "Shell.qml missing at ~/.local/share/evhos/src/quickshell/Shell.qml"
fi

log_section "Native Rust Daemons & C++ Plugins"
for bin in evhos-focusd evhos-idled evhos-kblocks hypr-powerd; do
    check_cmd "$bin" "Rust daemon $bin"
done
if [[ -x "${XDG_DATA_HOME:-$HOME/.local/share}/evhos/src/quickshell/network/evhos-bluetooth" ]]; then
    check_ok "evhos-bluetooth helper built"
else
    check_warn "evhos-bluetooth not built yet (run ./install/install.sh update)"
fi
if [[ -f "${XDG_DATA_HOME:-$HOME/.local/share}/evhos/src/quickshell/quickactions/actions/RichNotes/libevhnotesplugin.so" ]]; then
    check_ok "RichNotes Qt6 C++ plugin built"
else
    check_warn "RichNotes plugin missing (run ./install/install.sh update)"
fi

log_section "Headline Features (Screenrecorder, Desktop Preview, AI Usage)"
if command -v gpu-screen-recorder >/dev/null 2>&1 || command -v wf-recorder >/dev/null 2>&1; then
    check_ok "Screenrecorder backend available (gpu-screen-recorder / wf-recorder)"
else
    check_fail "Screenrecorder backend missing (install gpu-screen-recorder or wf-recorder)"
fi
check_cmd pactl "Screenrecorder PipeWire audio (pactl)"
check_cmd grim  "Desktop Preview / Workspace Overview capture (grim)"
check_cmd slurp "Region selector (slurp)"

if [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/evhos/codex-usage/usage.py" ]]; then
    check_ok "AI Usage Viewer: Codex backend script installed"
else
    check_fail "AI Usage Viewer: ~/.config/evhos/codex-usage/usage.py missing"
fi
if [[ -f "${XDG_DATA_HOME:-$HOME/.local/share}/evhos/src/scripts/antigravity_usage.py" ]]; then
    check_ok "AI Usage Viewer: Antigravity/Claude backend script installed"
else
    check_fail "AI Usage Viewer: antigravity_usage.py missing"
fi
check_cmd codex "Codex CLI (for live Codex usage tab)" opt
check_cmd agy   "Antigravity CLI (for live Antigravity/Claude usage tabs)" opt

log_section "Included Core Apps"
check_cmd ski       "Ski file manager"
check_cmd hyprmod   "HyprMod settings app"
check_cmd celluloid "Celluloid video player"
check_cmd loupe     "Loupe image viewer"
check_cmd nimble    "Nimble browser"
check_cmd foot      "Foot terminal"
check_cmd fish      "Fish shell"

log_section "Icon Packs & System Themes"
if [[ -d "${XDG_DATA_HOME:-$HOME/.local/share}/icons/EvhOs-Mono-Soft" ]]; then
    check_ok "EvhOs-Mono-Soft icon pack installed"
else
    check_warn "EvhOs icon packs not fetched yet (run evhos-dots update)"
fi
[[ -d /usr/share/plymouth/themes/evhos ]] && check_ok "Plymouth theme 'evhos' installed" || check_warn "Plymouth theme not installed (use --plymouth)"
[[ -d /boot/grub/themes/evhos-obsidian ]] && check_ok "GRUB theme 'evhos-obsidian' installed" || check_warn "GRUB theme not installed (use --grub)"
[[ -d /usr/share/sddm/themes/evhos-obsidian-frame ]] && check_ok "SDDM theme 'evhos-obsidian-frame' installed" || check_warn "SDDM theme not installed (use --sddm)"

printf '\nSummary: %s passed, %s warnings, %s failed\n' "$pass" "$warn" "$fail"
[[ "$fail" -eq 0 ]]
