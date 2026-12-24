#!/usr/bin/env bash
# Step 00: Arch Linux verification and AUR helper detection.
# Sourced by install/install.sh so AUR_HELPER is exported to later stages.

log_section "Preflight checks"

if [[ ! -r /etc/os-release ]]; then
    die "Cannot read /etc/os-release."
fi

# shellcheck disable=SC1091
source /etc/os-release
os_tokens=" ${ID:-} ${ID_LIKE:-} "
if [[ "$os_tokens" != *" arch "* && "$os_tokens" != *" cachyos "* && "$os_tokens" != *" endeavouros "* && "$os_tokens" != *" manjaro "* ]]; then
    die "Unsupported distro '${PRETTY_NAME:-unknown}'. EvhOS-dots currently supports Arch and Arch-based distributions only."
fi

if ! command -v pacman >/dev/null 2>&1; then
    die "pacman not found — Arch-based distribution required."
fi
log_ok "Detected Arch-based Linux: ${PRETTY_NAME:-Arch Linux}"

AUR_HELPER=""
if command -v paru >/dev/null 2>&1; then
    AUR_HELPER="paru"
elif command -v yay >/dev/null 2>&1; then
    AUR_HELPER="yay"
fi

if [[ -n "$AUR_HELPER" ]]; then
    log_ok "Found AUR helper: $AUR_HELPER"
elif [[ "$SKIP_PACKAGES" == "0" ]]; then
    log_warn "No AUR helper (paru or yay) found."
    if is_dry_run; then
        log_info "[plan] Bootstrap paru-bin from AUR (requires base-devel & git)"
        AUR_HELPER="paru"
    elif confirm "Install paru-bin from AUR so HyprMod & Qt6 AUR packages can be installed?" y; then
        sudo pacman -Sy --noconfirm --needed base-devel git
        _tmp="$(mktemp -d)"
        git clone --depth 1 https://aur.archlinux.org/paru-bin.git "$_tmp/paru-bin"
        (cd "$_tmp/paru-bin" && makepkg -si --noconfirm)
        rm -rf "$_tmp"
        AUR_HELPER="paru"
        log_ok "Installed paru"
    else
        log_warn "Proceeding without an AUR helper; AUR packages in packages/arch-aur.txt will be skipped."
    fi
fi

export AUR_HELPER

if [[ "$ACTION" == "install" ]] && ! is_dry_run; then
    log_info "This will install EvhOS shell, core apps (Ski, HyprMod, Celluloid, Loupe, Nimble), and symlink managed dotfiles."
    log_info "Existing conflicting files will be backed up automatically."
    confirm "Continue with EvhOS-dots installation?" y || exit 0
fi
