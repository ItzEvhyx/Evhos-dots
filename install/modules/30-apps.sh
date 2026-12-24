#!/usr/bin/env bash
# Step 30: Build patched Ski file manager and install latest verified Nimble browser release.

set -euo pipefail
source "$PROJECT_ROOT/install/lib/common.sh"

log_section "Installing EvhOS core apps (Ski & Nimble)"

export PATH="$HOME/.cargo/bin:$PATH"
LOCAL_BIN="$HOME/.local/bin"
mkdir -p "$LOCAL_BIN"

# 1. Patched Ski file manager (ilyamiro/Ski + EvhOS translucency & recent-sort patch)
if [[ "${SKIP_SKI:-0}" == "0" ]]; then
    SKI_PATCH="$PROJECT_ROOT/integrations/ski/evhos.patch"
    if [[ -x "$LOCAL_BIN/ski" && "$ACTION" == "update" ]]; then
        log_ok "Ski already installed at $LOCAL_BIN/ski (re-run install to rebuild)"
    elif is_dry_run; then
        log_info "[plan] Clone https://github.com/ilyamiro/Ski.git, apply $SKI_PATCH, cargo build --release -> $LOCAL_BIN/ski"
    else
        command -v cargo >/dev/null 2>&1 || die "cargo not found; cannot build Ski."
        _ski_tmp="$(mktemp -d)"
        log_info "Cloning upstream Ski and applying EvhOS patch..."
        git clone --depth 1 https://github.com/ilyamiro/Ski.git "$_ski_tmp/ski"
        if [[ -f "$SKI_PATCH" ]]; then
            if ! git -C "$_ski_tmp/ski" apply --check "$SKI_PATCH" 2>/dev/null; then
                log_warn "EvhOS Ski patch did not apply cleanly to latest upstream HEAD; building stock upstream Ski."
            else
                git -C "$_ski_tmp/ski" apply "$SKI_PATCH"
                log_ok "Applied EvhOS Ski patch"
            fi
        fi
        log_info "Compiling Ski (release)..."
        (cd "$_ski_tmp/ski" && cargo build --release)
        install -Dm755 "$_ski_tmp/ski/target/release/ski" "$LOCAL_BIN/ski"
        rm -rf "$_ski_tmp"
        log_ok "Installed Ski -> $LOCAL_BIN/ski"
    fi
else
    log_info "Skipping Ski (--no-ski)"
fi

# 2. Nimble browser (ItzEvhyx/Nimble-browser latest Linux GitHub release + SHA256 verify)
if [[ "${SKIP_NIMBLE:-0}" == "0" ]]; then
    arch="$(uname -m)"
    case "$arch" in
        x86_64)  nimble_asset="nimble-linux-x64" ;;
        aarch64) nimble_asset="nimble-linux-arm64" ;;
        *)       log_warn "Unsupported architecture for prebuilt Nimble: $arch"; nimble_asset="" ;;
    esac

    if [[ -n "$nimble_asset" ]]; then
        if is_dry_run; then
            log_info "[plan] Fetch latest ItzEvhyx/Nimble-browser release asset '${nimble_asset}' + .sha256 -> $LOCAL_BIN/nimble"
        else
            log_info "Fetching latest Nimble release (${nimble_asset})..."
            _nimble_tmp="$(mktemp -d)"
            _base="https://github.com/ItzEvhyx/Nimble-browser/releases/latest/download"
            if curl -fsSL "${_base}/${nimble_asset}" -o "$_nimble_tmp/nimble" && \
               curl -fsSL "${_base}/${nimble_asset}.sha256" -o "$_nimble_tmp/nimble.sha256"; then
                expected_sha="$(awk '{print $1}' "$_nimble_tmp/nimble.sha256")"
                actual_sha="$(sha256sum "$_nimble_tmp/nimble" | awk '{print $1}')"
                if [[ -n "$expected_sha" && "$expected_sha" == "$actual_sha" ]]; then
                    install -Dm755 "$_nimble_tmp/nimble" "$LOCAL_BIN/nimble"
                    log_ok "Installed Nimble (SHA-256 verified) -> $LOCAL_BIN/nimble"
                else
                    log_warn "Nimble SHA-256 mismatch (expected $expected_sha, got $actual_sha); skipping Nimble install."
                fi
            else
                log_warn "Could not download Nimble release from GitHub; you can install it manually from https://github.com/ItzEvhyx/Nimble-browser/releases"
            fi
            rm -rf "$_nimble_tmp"
        fi
    fi
else
    log_info "Skipping Nimble (--no-nimble)"
fi
