#!/usr/bin/env bash
# EvhOS-dots installer (Serpantinum-style one-liner + Caelestia-style managed deployment)
#
# Quick install (Arch & Arch-based Linux):
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/ItzEvhyx/Evhos-dots/main/install/install.sh)"

set -euo pipefail

REPO_SLUG="${REPO_SLUG:-ItzEvhyx/Evhos-dots}"
REPO_BRANCH="${REPO_BRANCH:-main}"
REPO_URL="https://github.com/${REPO_SLUG}.git"
DEFAULT_CLONE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/evhos-dots"

ACTION="install"
DRY_RUN=0
ASSUME_YES=0
SKIP_PACKAGES=0
SKIP_BUILD=0
SKIP_SKI=0
SKIP_NIMBLE=0
SKIP_ASSETS=0
SKIP_SERVICES=0
SYSTEM_THEMES="prompt" # prompt | all | none | custom
INSTALL_PLYMOUTH=0
INSTALL_GRUB=0
INSTALL_SDDM=0

usage() {
    cat <<'EOF'
EvhOS-dots Installer (Arch & Arch-based Linux)

Usage:
  install.sh [install|update|doctor|uninstall] [OPTIONS]

Commands:
  install             Install EvhOS shell, dotfiles, core apps, and themes (default)
  update              Pull latest repo updates, rebuild native binaries, refresh links
  doctor              Run post-install diagnostics on shell, recorder, overview, AI usage & apps
  uninstall           Remove managed symlinks, disable EvhOS user services, show backups

Options:
  --plan, --dry-run   Preview every action without modifying the system
  -y, --yes           Skip confirmation prompts (non-interactive)
  --no-packages       Skip pacman / AUR package installation
  --no-build          Skip building native Rust daemons & RichNotes C++ QML plugin
  --no-ski            Skip building & installing the patched Ski file manager
  --no-nimble         Skip downloading & installing the Nimble browser
  --no-assets         Skip fetching the EvhOS icon-pack & media release archive
  --no-services       Skip enabling systemd user services
  --system-themes     Install all custom boot & login themes (Plymouth, GRUB, SDDM)
  --no-system-themes  Skip Plymouth, GRUB, and SDDM theme installation
  --plymouth          Install custom EvhOS Plymouth boot splash
  --grub              Install custom EvhOS Obsidian GRUB theme
  --sddm              Install custom EvhOS Obsidian Frame SDDM theme
  -h, --help          Show this help message

One-liner install:
  bash -c "$(curl -fsSL https://raw.githubusercontent.com/ItzEvhyx/Evhos-dots/main/install/install.sh)"
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        install|update|doctor|uninstall) ACTION="$1" ;;
        --plan|--dry-run) DRY_RUN=1 ;;
        -y|--yes) ASSUME_YES=1 ;;
        --no-packages) SKIP_PACKAGES=1 ;;
        --no-build) SKIP_BUILD=1 ;;
        --no-ski) SKIP_SKI=1 ;;
        --no-nimble) SKIP_NIMBLE=1 ;;
        --no-assets) SKIP_ASSETS=1 ;;
        --no-services) SKIP_SERVICES=1 ;;
        --system-themes) SYSTEM_THEMES="all"; INSTALL_PLYMOUTH=1; INSTALL_GRUB=1; INSTALL_SDDM=1 ;;
        --no-system-themes) SYSTEM_THEMES="none"; INSTALL_PLYMOUTH=0; INSTALL_GRUB=0; INSTALL_SDDM=0 ;;
        --plymouth) SYSTEM_THEMES="custom"; INSTALL_PLYMOUTH=1 ;;
        --grub) SYSTEM_THEMES="custom"; INSTALL_GRUB=1 ;;
        --sddm) SYSTEM_THEMES="custom"; INSTALL_SDDM=1 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown option: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [[ $EUID -eq 0 ]]; then
    printf 'Run this installer as your normal desktop user, not root.\n' >&2
    exit 1
fi

# Detect whether we are running from an existing Evhos-dots checkout or via curl | bash
PROJECT_ROOT=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    _self="$(realpath "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "${BASH_SOURCE[0]}")"
    _candidate="$(cd -- "$(dirname -- "$_self")/.." && pwd)"
    if [[ -f "$_candidate/manifest.toml" && -d "$_candidate/shell" ]]; then
        PROJECT_ROOT="$_candidate"
    fi
fi

# Self-bootstrap (Serpantinum pattern) when executed remotely via curl
if [[ -z "$PROJECT_ROOT" ]]; then
    if ! command -v pacman >/dev/null 2>&1; then
        printf 'EvhOS-dots currently supports Arch and Arch-based distributions only.\n' >&2
        exit 1
    fi
    if ! command -v git >/dev/null 2>&1; then
        printf 'Installing git...\n'
        sudo pacman -Sy --noconfirm --needed git
    fi
    if [[ -d "$DEFAULT_CLONE_DIR/.git" ]]; then
        printf 'Updating existing EvhOS-dots checkout at %s...\n' "$DEFAULT_CLONE_DIR"
        git -C "$DEFAULT_CLONE_DIR" pull --ff-only origin "$REPO_BRANCH" || true
    else
        printf 'Cloning %s into %s...\n' "$REPO_URL" "$DEFAULT_CLONE_DIR"
        mkdir -p "$(dirname "$DEFAULT_CLONE_DIR")"
        git clone --depth 1 --branch "$REPO_BRANCH" "$REPO_URL" "$DEFAULT_CLONE_DIR"
    fi
    PROJECT_ROOT="$DEFAULT_CLONE_DIR"
fi

export PROJECT_ROOT REPO_SLUG REPO_BRANCH REPO_URL ACTION DRY_RUN ASSUME_YES
export SKIP_PACKAGES SKIP_BUILD SKIP_SKI SKIP_NIMBLE SKIP_ASSETS SKIP_SERVICES
export SYSTEM_THEMES INSTALL_PLYMOUTH INSTALL_GRUB INSTALL_SDDM

# shellcheck source=install/lib/common.sh
source "$PROJECT_ROOT/install/lib/common.sh"

cat <<'BANNER'

   ███████╗██╗   ██╗██╗  ██╗ ██████╗ ███████╗
   ██╔════╝██║   ██║██║  ██║██╔═══██╗██╔════╝
   █████╗  ██║   ██║███████║██║   ██║███████╗
   ██╔══╝  ╚██╗ ██╔╝██╔══██║██║   ██║╚════██║
   ███████╗ ╚████╔╝ ██║  ██║╚██████╔╝███████║
   ╚══════╝  ╚═══╝  ╚═╝  ╚═╝ ╚═════╝ ╚══════╝
         Obsidian Hyprland + Quickshell Dots

BANNER

log_info "Repository: $PROJECT_ROOT"
log_info "Action:     $ACTION$(is_dry_run && printf ' (dry-run / plan mode)')"

case "$ACTION" in
    doctor)
        bash "$PROJECT_ROOT/install/modules/doctor.sh"
        exit 0
        ;;
    uninstall)
        bash "$PROJECT_ROOT/install/modules/uninstall.sh"
        exit 0
        ;;
    update)
        log_section "Updating EvhOS-dots repository"
        if is_dry_run; then
            log_info "[plan] git -C $PROJECT_ROOT pull --ff-only"
        elif [[ -d "$PROJECT_ROOT/.git" ]]; then
            git -C "$PROJECT_ROOT" pull --ff-only || log_warn "Could not fast-forward git repo; continuing with local tree."
        fi
        ;;
esac

# Run pipeline
source "$PROJECT_ROOT/install/modules/00-preflight.sh"

if [[ "$SKIP_PACKAGES" == "0" ]]; then
    bash "$PROJECT_ROOT/install/modules/10-packages.sh"
else
    log_info "Skipping package installation (--no-packages)"
fi

if [[ "$SKIP_BUILD" == "0" ]]; then
    bash "$PROJECT_ROOT/install/modules/20-build-native.sh"
else
    log_info "Skipping native builds (--no-build)"
fi

if [[ "$SKIP_SKI" == "0" || "$SKIP_NIMBLE" == "0" ]]; then
    bash "$PROJECT_ROOT/install/modules/30-apps.sh"
else
    log_info "Skipping Ski & Nimble installation (--no-ski --no-nimble)"
fi

bash "$PROJECT_ROOT/install/modules/40-deploy-dots.sh"

if [[ "$SKIP_ASSETS" == "0" ]]; then
    bash "$PROJECT_ROOT/install/modules/45-assets.sh"
else
    log_info "Skipping release asset pack fetch (--no-assets)"
fi

if [[ "$SKIP_SERVICES" == "0" ]]; then
    bash "$PROJECT_ROOT/install/modules/50-services.sh"
else
    log_info "Skipping systemd user services (--no-services)"
fi

if [[ "$ACTION" == "install" && "$SYSTEM_THEMES" != "none" ]]; then
    bash "$PROJECT_ROOT/install/modules/60-system-themes.sh"
fi

log_section "Done"
if is_dry_run; then
    log_ok "Dry-run plan completed. Re-run without --plan to apply."
else
    log_ok "EvhOS-dots ($ACTION) finished!"
    if [[ -n "${BACKUP_DIR:-}" && -d "${BACKUP_DIR:-}" ]]; then
        log_info "Pre-existing configs backed up to: $BACKUP_DIR"
    fi
    log_info "Next steps:"
    log_info "  1. Run 'evhos-dots doctor' (or '$PROJECT_ROOT/install/install.sh doctor') to verify your setup."
    log_info "  2. Reload Hyprland or log out and select 'Hyprland (UWSM)' in SDDM."
    log_info "  3. Put personal overrides in ~/.config/evhos/hypr-vars.lua, hypr-user.lua, and user-config.fish."
fi
