#!/usr/bin/env bash
# Shared helpers for EvhOS-dots installer modules.

set -euo pipefail

# Colors (disabled when stdout is not a TTY)
if [[ -t 1 ]]; then
    C_RESET=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_WHITE=$'\033[97m'
    C_GRAY=$'\033[90m'
    C_GREEN=$'\033[32m'
    C_YELLOW=$'\033[33m'
    C_RED=$'\033[31m'
    C_CYAN=$'\033[36m'
else
    C_RESET="" C_BOLD="" C_DIM="" C_WHITE="" C_GRAY="" C_GREEN="" C_YELLOW="" C_RED="" C_CYAN=""
fi

log_section() { printf '\n%s▸ %s%s\n' "${C_BOLD}${C_WHITE}" "$*" "${C_RESET}"; }
log_info()    { printf '  %s•%s %s\n' "${C_CYAN}" "${C_RESET}" "$*"; }
log_ok()      { printf '  %s✓%s %s\n' "${C_GREEN}" "${C_RESET}" "$*"; }
log_warn()    { printf '  %s!%s %s\n' "${C_YELLOW}" "${C_RESET}" "$*" >&2; }
log_err()     { printf '  %s✗%s %s\n' "${C_RED}" "${C_RESET}" "$*" >&2; }

die() {
    log_err "$*"
    exit 1
}

ensure_cargo_toolchain() {
    export PATH="$HOME/.cargo/bin:$PATH"
    command -v cargo >/dev/null 2>&1 || die "cargo not found; install rust or omit --no-packages."
    if ! cargo --version >/dev/null 2>&1; then
        if command -v rustup >/dev/null 2>&1; then
            log_info "Configuring default Rust stable toolchain via rustup..."
            rustup default stable
        else
            die "cargo is present but failed to run; ensure a Rust toolchain is installed."
        fi
    fi
}

is_dry_run() {
    [[ "${DRY_RUN:-0}" == "1" ]]
}

confirm() {
    local prompt="${1:-Proceed?}"
    local default="${2:-y}"
    if [[ "${ASSUME_YES:-0}" == "1" ]]; then
        return 0
    fi
    local hint="[Y/n]"
    [[ "$default" == "n" ]] && hint="[y/N]"
    local reply=""
    if [[ -r /dev/tty ]]; then
        printf '  %s?%s %s %s ' "${C_CYAN}" "${C_RESET}" "$prompt" "$hint" >/dev/tty
        IFS= read -r reply </dev/tty || reply=""
    fi
    reply="${reply,,}"
    if [[ -z "$reply" ]]; then
        [[ "$default" == "y" ]]
        return
    fi
    [[ "$reply" == "y" || "$reply" == "yes" ]]
}

# Read package names from a manifest file (ignoring blanks & # comments)
read_pkg_file() {
    local file="$1"
    [[ -r "$file" ]] || return 0
    awk '{
        sub(/#.*/, "")
        gsub(/^[ \t]+|[ \t]+$/, "")
        if (length($0) > 0) print $0
    }' "$file"
}

ensure_backup_dir() {
    if [[ -z "${BACKUP_DIR:-}" ]]; then
        local state_home="${XDG_STATE_HOME:-$HOME/.local/state}"
        BACKUP_DIR="${state_home}/evhos-dots/backups/$(date +%Y%m%d-%H%M%S)"
        export BACKUP_DIR
    fi
    if ! is_dry_run; then
        mkdir -p "$BACKUP_DIR"
    fi
}

backup_existing() {
    local target="$1"
    [[ -e "$target" || -L "$target" ]] || return 0
    ensure_backup_dir
    local rel="${target#"$HOME"/}"
    [[ "$rel" == "$target" ]] && rel="${target#/}"
    local dest="${BACKUP_DIR}/${rel}"
    if is_dry_run; then
        log_info "[plan] backup $target -> $dest"
        return 0
    fi
    mkdir -p "$(dirname "$dest")"
    mv "$target" "$dest"
    log_info "Backed up $target -> $dest"
}

# Caelestia-style managed symlink deployment:
# - Idempotent if already linked to the exact source
# - Backs up any pre-existing non-matching file/dir/symlink first
link_managed() {
    local src="$1"
    local dest="$2"
    [[ -e "$src" ]] || { log_warn "Missing source for symlink: $src"; return 0; }
    local resolved_src
    resolved_src="$(realpath "$src")"

    if [[ -L "$dest" ]]; then
        local current_target
        current_target="$(readlink -f "$dest" 2>/dev/null || true)"
        if [[ "$current_target" == "$resolved_src" ]]; then
            log_ok "Already linked: $dest"
            return 0
        fi
    fi

    if is_dry_run; then
        log_info "[plan] symlink $dest -> $resolved_src"
        return 0
    fi

    mkdir -p "$(dirname "$dest")"
    if [[ -e "$dest" || -L "$dest" ]]; then
        backup_existing "$dest"
    fi
    ln -s "$resolved_src" "$dest"
    log_ok "Linked $dest -> $resolved_src"
}

# Copy-once user template: renders __HOME__ -> $HOME, never overwrites existing user files
seed_user_template() {
    local src="$1"
    local dest="$2"
    local mode="${3:-0644}"
    [[ -f "$src" ]] || { log_warn "Missing template: $src"; return 0; }
    if [[ -e "$dest" ]]; then
        log_info "Preserving user file: $dest"
        return 0
    fi
    if is_dry_run; then
        log_info "[plan] seed user file $dest (from $src)"
        return 0
    fi
    mkdir -p "$(dirname "$dest")"
    sed "s|__HOME__|${HOME}|g" "$src" > "$dest"
    chmod "$mode" "$dest"
    log_ok "Seeded $dest"
}

# Always render a managed template file (used for .desktop entries & generated launchers)
render_managed_template() {
    local src="$1"
    local dest="$2"
    local mode="${3:-0644}"
    [[ -f "$src" ]] || { log_warn "Missing managed template: $src"; return 0; }
    if is_dry_run; then
        log_info "[plan] render $dest (from $src)"
        return 0
    fi
    mkdir -p "$(dirname "$dest")"
    local tmp="${dest}.tmp.$$"
    sed "s|__HOME__|${HOME}|g" "$src" > "$tmp"
    if [[ -e "$dest" ]] && cmp -s "$tmp" "$dest"; then
        rm -f "$tmp"
        log_ok "Up to date: $dest"
        return 0
    fi
    if [[ -e "$dest" && ! -L "$dest" ]]; then
        backup_existing "$dest"
    elif [[ -L "$dest" ]]; then
        rm -f "$dest"
    fi
    mv "$tmp" "$dest"
    chmod "$mode" "$dest"
    log_ok "Rendered $dest"
}
