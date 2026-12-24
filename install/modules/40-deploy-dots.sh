#!/usr/bin/env bash
# Step 40: Caelestia-style managed symlink deployment + copy-once user templates.

set -euo pipefail
source "$PROJECT_ROOT/install/lib/common.sh"

log_section "Deploying EvhOS shell & dotfiles (Caelestia-style symlinks)"

XDG_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
XDG_STATE="${XDG_STATE_HOME:-$HOME/.local/state}"
LOCAL_BIN="$HOME/.local/bin"

# 1. Shell & primary CLI binaries
link_managed "$PROJECT_ROOT/shell"                    "$XDG_DATA/evhos"
link_managed "$PROJECT_ROOT/shell/bin/evhos"          "$LOCAL_BIN/evhos"
link_managed "$PROJECT_ROOT/shell/bin/evhosd"         "$LOCAL_BIN/evhosd"
link_managed "$PROJECT_ROOT/install/install.sh"       "$LOCAL_BIN/evhos-dots"

for helper in start-shell switch-shell evhos-bar-auto hyprmod celluloid celluloid-x11 alarm low-alarm; do
    link_managed "$PROJECT_ROOT/dots/local/bin/$helper" "$LOCAL_BIN/$helper"
done

# 2. Managed Hyprland Lua modules (leaves ~/.config/hypr/ writable for HyprMod's hyprland-gui.lua)
link_managed "$PROJECT_ROOT/dots/config/hypr/hyprland.lua"  "$XDG_CONFIG/hypr/hyprland.lua"
link_managed "$PROJECT_ROOT/dots/config/hypr/variables.lua" "$XDG_CONFIG/hypr/variables.lua"
link_managed "$PROJECT_ROOT/dots/config/hypr/hyprland"      "$XDG_CONFIG/hypr/hyprland"
link_managed "$PROJECT_ROOT/dots/config/hypr/scheme"        "$XDG_CONFIG/hypr/scheme"
link_managed "$PROJECT_ROOT/dots/config/hypr/scripts"       "$XDG_CONFIG/hypr/scripts"
link_managed "$PROJECT_ROOT/dots/config/hypr/utils"         "$XDG_CONFIG/hypr/utils"

# 3. Managed EvhOS config assets & AI usage scripts
link_managed "$PROJECT_ROOT/dots/config/evhos/assets"       "$XDG_CONFIG/evhos/assets"
link_managed "$PROJECT_ROOT/dots/config/evhos/codex-usage"  "$XDG_CONFIG/evhos/codex-usage"

# 4. Managed core desktop app & styling configs
for dir in hyprmod-theme foot fish cava btop celluloid gtk-3.0 gtk-4.0 qt5ct qt6ct qtengine uwsm xsettingsd; do
    link_managed "$PROJECT_ROOT/dots/config/$dir" "$XDG_CONFIG/$dir"
done

link_managed "$PROJECT_ROOT/dots/config/xdg-desktop-portal/portals.conf" "$XDG_CONFIG/xdg-desktop-portal/portals.conf"
link_managed "$PROJECT_ROOT/dots/config/starship.toml"                   "$XDG_CONFIG/starship.toml"
link_managed "$PROJECT_ROOT/dots/config/fastfetch/config.jsonc"          "$XDG_CONFIG/fastfetch/config.jsonc"
link_managed "$PROJECT_ROOT/dots/config/fastfetch/gen-greeting.py"       "$XDG_CONFIG/fastfetch/gen-greeting.py"
link_managed "$PROJECT_ROOT/dots/config/kitty/colors.conf"               "$XDG_CONFIG/kitty/colors.conf"
link_managed "$PROJECT_ROOT/dots/local/share/evhos-calendar"             "$XDG_DATA/evhos-calendar"
link_managed "$PROJECT_ROOT/dots/local/share/icons/default/index.theme"  "$XDG_DATA/icons/default/index.theme"

# Environment.d drop-ins (individual symlinks so user's own drop-ins are untouched)
for envf in "$PROJECT_ROOT/dots/config/environment.d/"*.conf; do
    [[ -f "$envf" ]] || continue
    link_managed "$envf" "$XDG_CONFIG/environment.d/$(basename "$envf")"
done

# Systemd user units (individual symlinks so user's own units are untouched)
for unit in "$PROJECT_ROOT/dots/config/systemd/user/"*; do
    [[ -f "$unit" ]] || continue
    link_managed "$unit" "$XDG_CONFIG/systemd/user/$(basename "$unit")"
done

# 5. User-owned files (copy-once; NEVER overwritten on update)
seed_user_template "$PROJECT_ROOT/dots/config/evhos/settings.json.tmpl"     "$XDG_CONFIG/evhos/settings.json"
seed_user_template "$PROJECT_ROOT/dots/config/evhos/hypr-vars.lua.tmpl"     "$XDG_CONFIG/evhos/hypr-vars.lua"
seed_user_template "$PROJECT_ROOT/dots/config/evhos/hypr-user.lua.tmpl"     "$XDG_CONFIG/evhos/hypr-user.lua"
seed_user_template "$PROJECT_ROOT/dots/config/hypr/hyprland-gui.lua.tmpl"   "$XDG_CONFIG/hypr/hyprland-gui.lua"
seed_user_template "$PROJECT_ROOT/dots/config/ski/settings.json"            "$XDG_CONFIG/ski/settings.json"
seed_user_template "$PROJECT_ROOT/dots/config/mimeapps.list"                "$XDG_CONFIG/mimeapps.list"
seed_user_template "$PROJECT_ROOT/dots/config/fastfetch/greeting.jsonc.tmpl" "$XDG_CONFIG/fastfetch/greeting.jsonc"

# Ensure user-owned Fish override file exists (Caelestia pattern)
if is_dry_run; then
    log_info "[plan] touch $XDG_CONFIG/evhos/user-config.fish"
else
    mkdir -p "$XDG_CONFIG/evhos"
    if [[ ! -f "$XDG_CONFIG/evhos/user-config.fish" ]]; then
        printf '# Personal Fish shell overrides (never overwritten by EvhOS updates)\n' > "$XDG_CONFIG/evhos/user-config.fish"
        log_ok "Created $XDG_CONFIG/evhos/user-config.fish"
    fi
fi

# 6. Managed desktop entries & Wayland session entry (rendered with $HOME)
for tmpl in "$PROJECT_ROOT/dots/local/share/applications/"*.desktop.tmpl; do
    [[ -f "$tmpl" ]] || continue
    base="$(basename "$tmpl" .tmpl)"
    render_managed_template "$tmpl" "$XDG_DATA/applications/$base" 0644
done

if [[ -f "$PROJECT_ROOT/dots/local/share/wayland-sessions/hyprland-uwsm.desktop.tmpl" ]]; then
    render_managed_template \
        "$PROJECT_ROOT/dots/local/share/wayland-sessions/hyprland-uwsm.desktop.tmpl" \
        "$XDG_DATA/wayland-sessions/hyprland-uwsm.desktop" 0644
fi

# 7. Seed clean initial EvhOS theme/color state (preserve existing state on updates)
seed_user_template "$PROJECT_ROOT/dots/local/state/evhos/themes/Dynamic.json"       "$XDG_STATE/evhos/themes/Dynamic.json"
seed_user_template "$PROJECT_ROOT/dots/local/state/evhos/qs_colors.json"            "$XDG_STATE/evhos/qs_colors.json"
seed_user_template "$PROJECT_ROOT/dots/local/state/evhos/qs_matugen_colors.json"    "$XDG_STATE/evhos/qs_matugen_colors.json"

if ! is_dry_run; then
    mkdir -p "$XDG_STATE"
    printf '%s\n' evhos > "$XDG_STATE/active-shell"
    # Seed ~/.face if user doesn't already have one
    if [[ ! -e "$HOME/.face" && -f "$PROJECT_ROOT/shell/src/assets/branding/default_avatar.png" ]]; then
        cp "$PROJECT_ROOT/shell/src/assets/branding/default_avatar.png" "$HOME/.face"
        log_ok "Seeded default ~/.face avatar"
    fi
fi
