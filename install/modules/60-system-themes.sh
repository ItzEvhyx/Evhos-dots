#!/usr/bin/env bash
# Step 60: Install custom EvhOS boot & login themes (Plymouth, GRUB, SDDM).

set -euo pipefail
source "$PROJECT_ROOT/install/lib/common.sh"

log_section "Custom Boot & Login Themes (Plymouth, GRUB, SDDM)"

do_plymouth="${INSTALL_PLYMOUTH:-0}"
do_grub="${INSTALL_GRUB:-0}"
do_sddm="${INSTALL_SDDM:-0}"

if [[ "${SYSTEM_THEMES:-prompt}" == "prompt" ]]; then
    if is_dry_run; then
        log_info "[plan] Prompt to install Plymouth (evhos), GRUB (evhos-obsidian), and SDDM (evhos-obsidian-frame)"
        do_plymouth=1; do_grub=1; do_sddm=1
    else
        confirm "Install EvhOS custom Plymouth boot splash theme?" y && do_plymouth=1 || true
        confirm "Install EvhOS custom GRUB bootloader theme?" y && do_grub=1 || true
        confirm "Install EvhOS custom SDDM login theme?" y && do_sddm=1 || true
    fi
fi

# 1. Plymouth boot splash
if [[ "$do_plymouth" == "1" ]]; then
    SRC="$PROJECT_ROOT/themes/plymouth/evhos"
    if [[ ! -d "$SRC" ]]; then
        log_warn "Plymouth theme source not found at $SRC"
    elif is_dry_run; then
        log_info "[plan] sudo cp -a $SRC /usr/share/plymouth/themes/evhos"
        log_info "[plan] sudo plymouth-set-default-theme -R evhos"
    else
        if ! command -v plymouth-set-default-theme >/dev/null 2>&1; then
            log_info "Installing plymouth..."
            sudo pacman -S --needed --noconfirm plymouth
        fi
        sudo mkdir -p /usr/share/plymouth/themes
        sudo rm -rf /usr/share/plymouth/themes/evhos
        sudo cp -a "$SRC" /usr/share/plymouth/themes/evhos
        sudo plymouth-set-default-theme -R evhos
        log_ok "Installed & activated Plymouth theme 'evhos'"
    fi
fi

# 2. GRUB bootloader theme
if [[ "$do_grub" == "1" ]]; then
    SRC="$PROJECT_ROOT/themes/grub/evhos-obsidian"
    GRUB_DEFAULT="/etc/default/grub"
    if [[ ! -d "$SRC" ]]; then
        log_warn "GRUB theme source not found at $SRC"
    elif [[ ! -f "$GRUB_DEFAULT" ]]; then
        log_warn "$GRUB_DEFAULT not found (system may use systemd-boot or Limine); skipping GRUB theme."
    elif is_dry_run; then
        log_info "[plan] sudo cp -a $SRC /boot/grub/themes/evhos-obsidian"
        log_info "[plan] Update GRUB_THEME in $GRUB_DEFAULT and run grub-mkconfig -o /boot/grub/grub.cfg"
    else
        sudo mkdir -p /boot/grub/themes
        sudo rm -rf /boot/grub/themes/evhos-obsidian
        sudo cp -a "$SRC" /boot/grub/themes/evhos-obsidian
        sudo cp "$GRUB_DEFAULT" "${GRUB_DEFAULT}.evhos.bak.$(date +%Y%m%d-%H%M%S)"
        if grep -qE '^#?GRUB_THEME=' "$GRUB_DEFAULT"; then
            sudo sed -i 's|^#\?GRUB_THEME=.*|GRUB_THEME="/boot/grub/themes/evhos-obsidian/theme.txt"|' "$GRUB_DEFAULT"
        else
            printf '\nGRUB_THEME="/boot/grub/themes/evhos-obsidian/theme.txt"\n' | sudo tee -a "$GRUB_DEFAULT" >/dev/null
        fi
        if command -v grub-mkconfig >/dev/null 2>&1; then
            sudo grub-mkconfig -o /boot/grub/grub.cfg
            log_ok "Installed & activated GRUB theme 'evhos-obsidian'"
        else
            log_warn "Copied GRUB theme, but grub-mkconfig was not found; regenerate grub.cfg manually."
        fi
    fi
fi

# 3. SDDM Obsidian Frame login theme
if [[ "$do_sddm" == "1" ]]; then
    SRC="$PROJECT_ROOT/themes/sddm/evhos-obsidian-frame"
    if [[ ! -d "$SRC" ]]; then
        log_warn "SDDM theme source not found at $SRC"
    elif is_dry_run; then
        log_info "[plan] sudo cp -a $SRC /usr/share/sddm/themes/evhos-obsidian-frame"
        log_info "[plan] Configure /etc/sddm.conf.d/evhos-theme.conf (Current=evhos-obsidian-frame)"
    else
        if ! command -v sddm >/dev/null 2>&1; then
            log_info "Installing sddm..."
            sudo pacman -S --needed --noconfirm sddm
        fi
        sudo mkdir -p /usr/share/sddm/themes /etc/sddm.conf.d
        sudo rm -rf /usr/share/sddm/themes/evhos-obsidian-frame
        sudo cp -a "$SRC" /usr/share/sddm/themes/evhos-obsidian-frame
        sudo tee /etc/sddm.conf.d/evhos-theme.conf >/dev/null <<'EOF'
[Theme]
Current=evhos-obsidian-frame
CursorTheme=Bibata-Modern-Ice
EOF
        log_ok "Installed & configured SDDM theme 'evhos-obsidian-frame'"
    fi
fi
