#!/usr/bin/env bash
# Step 50: Enable EvhOS systemd user units and refresh desktop/font/icon caches.

set -euo pipefail
source "$PROJECT_ROOT/install/lib/common.sh"

log_section "Enabling services & refreshing desktop caches"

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

if is_dry_run; then
    log_info "[plan] systemctl --user daemon-reload"
    log_info "[plan] systemctl --user enable ${UNITS[*]}"
    log_info "[plan] fc-cache -f && update-desktop-database ~/.local/share/applications"
    exit 0
fi

# Refresh caches
command -v xdg-user-dirs-update >/dev/null 2>&1 && xdg-user-dirs-update || true
command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null 2>&1 || true
if command -v update-desktop-database >/dev/null 2>&1 && [[ -d "$HOME/.local/share/applications" ]]; then
    update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
fi
log_ok "Refreshed font and desktop caches"

# Enable systemd user units if a user bus is available
if systemctl --user show-environment >/dev/null 2>&1; then
    systemctl --user daemon-reload
    for unit in "${UNITS[@]}"; do
        if [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$unit" ]]; then
            systemctl --user enable "$unit" >/dev/null 2>&1 || log_warn "Could not enable $unit"
        fi
    done
    log_ok "Enabled EvhOS systemd user services"
else
    log_warn "No active systemd user session detected; run 'systemctl --user daemon-reload && systemctl --user enable ...' after logging in."
fi

# Refresh fastfetch greeting colors if palette already exists
if [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch/gen-greeting.py" && -f "${XDG_STATE_HOME:-$HOME/.local/state}/evhos/qs_colors.json" ]]; then
    python3 "${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch/gen-greeting.py" >/dev/null 2>&1 || true
fi
