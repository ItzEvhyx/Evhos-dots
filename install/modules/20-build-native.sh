#!/usr/bin/env bash
# Step 20: Build native EvhOS Rust daemons, evhos-bluetooth, and RichNotes C++ QML plugin.

set -euo pipefail
source "$PROJECT_ROOT/install/lib/common.sh"

log_section "Building native EvhOS daemons & plugins"

export PATH="$HOME/.cargo/bin:$PATH"
LOCAL_BIN="$HOME/.local/bin"

# 1. EvhOS Rust daemons workspace (evhos-focusd, evhos-idled, evhos-kblocks, hypr-powerd)
DAEMONS_DIR="$PROJECT_ROOT/shell/daemons"
if [[ -f "$DAEMONS_DIR/Cargo.toml" ]]; then
    if is_dry_run; then
        log_info "[plan] cargo build --release in $DAEMONS_DIR -> $LOCAL_BIN/{evhos-focusd,evhos-idled,evhos-kblocks,hypr-powerd}"
    else
        command -v cargo >/dev/null 2>&1 || die "cargo not found; install rust or omit --no-packages."
        log_info "Compiling EvhOS Rust daemons..."
        (cd "$DAEMONS_DIR" && cargo build --release --locked)
        mkdir -p "$LOCAL_BIN"
        for bin in evhos-focusd evhos-idled evhos-kblocks hypr-powerd; do
            install -Dm755 "$DAEMONS_DIR/target/release/$bin" "$LOCAL_BIN/$bin"
        done
        log_ok "Installed evhos-focusd, evhos-idled, evhos-kblocks, hypr-powerd -> $LOCAL_BIN"
    fi
fi

# 2. EvhOS Bluetooth helper (Rust)
BT_RUST_DIR="$PROJECT_ROOT/shell/src/quickshell/network/rust"
BT_OUT="$PROJECT_ROOT/shell/src/quickshell/network/evhos-bluetooth"
if [[ -f "$BT_RUST_DIR/Cargo.toml" ]]; then
    if is_dry_run; then
        log_info "[plan] cargo build --release in $BT_RUST_DIR -> $BT_OUT"
    else
        log_info "Compiling evhos-bluetooth..."
        (cd "$BT_RUST_DIR" && cargo build --release)
        _bt_bin="$(find "$BT_RUST_DIR/target/release" -maxdepth 1 -type f -executable \( -name 'evhos-bluetooth' -o -name 'serp-bluetooth' -o -name '*bluetooth*' \) ! -name '*.so' | head -n 1)"
        [[ -n "$_bt_bin" ]] || die "Built bluetooth binary not found in $BT_RUST_DIR/target/release"
        install -Dm755 "$_bt_bin" "$BT_OUT"
        log_ok "Installed evhos-bluetooth"
    fi
fi

# 3. RichNotes C++ Qt6 QML plugin
NOTES_DIR="$PROJECT_ROOT/shell/src/quickshell/quickactions/actions/RichNotes"
NOTES_SRC="$NOTES_DIR/source/native"
if [[ -f "$NOTES_SRC/CMakeLists.txt" ]]; then
    if is_dry_run; then
        log_info "[plan] cmake build in $NOTES_SRC -> $NOTES_DIR/libevhnotesplugin.so"
    else
        command -v cmake >/dev/null 2>&1 || die "cmake not found; install cmake or omit --no-packages."
        log_info "Compiling RichNotes C++ QML plugin..."
        _build_dir="$(mktemp -d)"
        trap 'rm -rf "$_build_dir"' EXIT
        cmake -S "$NOTES_SRC" -B "$_build_dir" -DCMAKE_BUILD_TYPE=Release >/dev/null
        cmake --build "$_build_dir" -j"$(nproc)"
        _so="$(find "$_build_dir" -type f -name 'lib*.so' | head -n 1)"
        [[ -n "$_so" ]] || die "Compiled RichNotes plugin (.so) not found in $_build_dir"
        install -Dm755 "$_so" "$NOTES_DIR/libevhnotesplugin.so"
        cat > "$NOTES_DIR/qmldir" <<'EOF'
module RichNotes
plugin evhnotesplugin
EOF
        log_ok "Installed RichNotes plugin (libevhnotesplugin.so)"
    fi
fi
