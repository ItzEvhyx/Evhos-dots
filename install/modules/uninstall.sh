#!/usr/bin/env bash
# Cleanly remove managed EvhOS-dots symlinks and disable EvhOS user services.
# User-owned override files and backups are preserved unless manually removed.

set -euo pipefail
source "$PROJECT_ROOT/install/lib/common.sh"

log_section "Uninstalling EvhOS-dots managed links"

XDG_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
XDG_STATE="${XDG_STATE_HOME:-$HOME/.local/state}"
LOCAL_BIN="$HOME/.local/bin"

if ! is_dry_run; then
    confirm "Remove EvhOS-dots managed symlinks and disable EvhOS user services?" n || exit 0
fi

# Stop & disable user services
UNITS=(
    clear-stale-graphical-session.service
    evhos-bar-auto.service
    evhos-calendar-reminder.path
    evhos-calendar-reminder.timer
    hypr-powerd.service
    charger-notifications.service
    full-charge-alarm.service
    low-battery-alarm.service
    ski-resident.service
)

if ! is_dry_run && systemctl --user show-environment >/dev/null 2>&1; then
    for unit in "${UNITS[@]}"; do
        systemctl --user disable --now "$unit" >/dev/null 2>&1 || true
    done
    log_ok "Disabled EvhOS systemd user units"
fi

unlink_if_repo() {
    local target="$1"
    [[ -L "$target" ]] || return 0
    local resolved
    resolved="$(readlink -f "$target" 2>/dev/null || true)"
    if [[ "$resolved" == "$PROJECT_ROOT"* ]]; then
        if is_dry_run; then
            log_info "[plan] unlink $target"
        else
            rm -f "$target"
            log_ok "Unlinked $target"
        fi
    fi
}

unlink_if_repo "$XDG_DATA/evhos"
for bin in evhos evhosd evhos-dots start-shell switch-shell evhos-bar-auto hyprmod celluloid celluloid-x11 alarm low-alarm; do
    unlink_if_repo "$LOCAL_BIN/$bin"
done

for entry in hyprland.lua variables.lua hyprland scheme scripts utils; do
    unlink_if_repo "$XDG_CONFIG/hypr/$entry"
done
unlink_if_repo "$XDG_CONFIG/evhos/assets"
unlink_if_repo "$XDG_CONFIG/evhos/codex-usage"

for dir in hyprmod-theme foot fish cava btop celluloid gtk-3.0 gtk-4.0 qt5ct qt6ct qtengine uwsm xsettingsd; do
    unlink_if_repo "$XDG_CONFIG/$dir"
done
unlink_if_repo "$XDG_CONFIG/xdg-desktop-portal/portals.conf"
unlink_if_repo "$XDG_CONFIG/starship.toml"
unlink_if_repo "$XDG_CONFIG/fastfetch/config.jsonc"
unlink_if_repo "$XDG_CONFIG/fastfetch/gen-greeting.py"
unlink_if_repo "$XDG_CONFIG/kitty/colors.conf"
unlink_if_repo "$XDG_DATA/evhos-calendar"
unlink_if_repo "$XDG_DATA/icons/default/index.theme"

for f in "$XDG_CONFIG/environment.d/"*.conf "$XDG_CONFIG/systemd/user/"*; do
    unlink_if_repo "$f"
done

log_info "User override files (~/.config/evhos/hypr-*.lua, settings.json) were preserved."
if [[ -d "$XDG_STATE/evhos-dots/backups" ]]; then
    log_info "Your pre-install backups are located in: $XDG_STATE/evhos-dots/backups/"
fi
