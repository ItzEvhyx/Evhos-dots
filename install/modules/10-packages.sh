#!/usr/bin/env bash
# Step 10: Install missing official Arch packages, fonts, and AUR packages.

set -euo pipefail
source "$PROJECT_ROOT/install/lib/common.sh"

log_section "Installing Arch & AUR packages"

filter_missing() {
    local pkg
    for pkg in "$@"; do
        if ! pacman -Qi "$pkg" >/dev/null 2>&1 && ! pacman -Qq "$pkg" >/dev/null 2>&1; then
            printf '%s\n' "$pkg"
        fi
    done
}

install_repo_group() {
    local label="$1"
    local manifest="$2"
    mapfile -t all_pkgs < <(read_pkg_file "$manifest")
    mapfile -t missing < <(filter_missing "${all_pkgs[@]}")

    if [[ ${#missing[@]} -eq 0 ]]; then
        log_ok "$label: all ${#all_pkgs[@]} packages already installed"
        return 0
    fi

    log_info "$label: ${#missing[@]} package(s) to install: ${missing[*]}"
    if is_dry_run; then
        return 0
    fi

    local available=()
    local fallback_aur=()
    local pkg
    for pkg in "${missing[@]}"; do
        if pacman -Si "$pkg" >/dev/null 2>&1; then
            available+=("$pkg")
        else
            fallback_aur+=("$pkg")
        fi
    done

    if [[ ${#available[@]} -gt 0 ]]; then
        sudo pacman -S --needed --noconfirm "${available[@]}"
    fi
    if [[ ${#fallback_aur[@]} -gt 0 ]]; then
        if [[ -n "${AUR_HELPER:-}" ]]; then
            log_info "Installing repo-absent packages via $AUR_HELPER: ${fallback_aur[*]}"
            "$AUR_HELPER" -S --needed --noconfirm "${fallback_aur[@]}"
        else
            log_warn "Packages not in official repos and no AUR helper available: ${fallback_aur[*]}"
        fi
    fi
    log_ok "$label installed"
}

install_repo_group "Core shell & Wayland" "$PROJECT_ROOT/packages/arch-core.txt"
install_repo_group "Desktop apps, capture & theming" "$PROJECT_ROOT/packages/arch-desktop.txt"
install_repo_group "Fonts" "$PROJECT_ROOT/packages/arch-fonts.txt"

mapfile -t aur_pkgs < <(read_pkg_file "$PROJECT_ROOT/packages/arch-aur.txt")
mapfile -t aur_missing < <(filter_missing "${aur_pkgs[@]}")

if [[ ${#aur_missing[@]} -eq 0 ]]; then
    log_ok "AUR integrations: all ${#aur_pkgs[@]} packages already installed"
elif [[ -z "${AUR_HELPER:-}" ]]; then
    log_warn "Skipping AUR packages (no AUR helper): ${aur_missing[*]}"
elif is_dry_run; then
    log_info "[plan] $AUR_HELPER -S --needed ${aur_missing[*]}"
else
    log_info "AUR integrations (${AUR_HELPER}): ${aur_missing[*]}"
    "$AUR_HELPER" -S --needed --noconfirm "${aur_missing[@]}"
    log_ok "AUR integrations installed"
fi
