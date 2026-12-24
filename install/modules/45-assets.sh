#!/usr/bin/env bash
# Step 45: Fetch EvhOS icon packs & heavy audio assets from GitHub Release (keeps git lean).

set -euo pipefail
source "$PROJECT_ROOT/install/lib/common.sh"

log_section "Fetching EvhOS icon packs & media assets"

ASSETS_TAG="${EVHOS_ASSETS_TAG:-assets-v1}"
ARCHIVE_NAME="evhos-assets.tar.zst"
BASE_URL="https://github.com/${REPO_SLUG}/releases/download/${ASSETS_TAG}"
XDG_DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
ICONS_DIR="$XDG_DATA/icons"
SOUNDS_DIR="$PROJECT_ROOT/shell/src/assets/sounds"

# Skip if all 8 icon packs are already installed during updates
have_all_packs=1
for pack in EvhOs-Mono-Soft EvhOs-Mono-Soft-Light EvhOs-Satin EvhOs-Facet EvhOs-Pixel-Arcade EvhOs-Sticker-Pals EvhOs-Type-Density EvhOs-Type-Density-Light; do
    if [[ ! -d "$ICONS_DIR/$pack" ]]; then
        have_all_packs=0
        break
    fi
done

if [[ "$have_all_packs" == "1" && -f "$SOUNDS_DIR/start/background.wav" ]]; then
    log_ok "All 8 EvhOS icon packs and media assets are already installed"
    exit 0
fi

if is_dry_run; then
    log_info "[plan] Download ${BASE_URL}/${ARCHIVE_NAME} + SHA256SUMS.txt"
    log_info "[plan] Extract icon packs -> $ICONS_DIR and audio -> $SOUNDS_DIR"
    exit 0
fi

_tmp="$(mktemp -d)"
trap 'rm -rf "$_tmp"' EXIT

log_info "Downloading ${ARCHIVE_NAME} from ${REPO_SLUG} (${ASSETS_TAG})..."
if curl -fsSL "${BASE_URL}/${ARCHIVE_NAME}" -o "$_tmp/${ARCHIVE_NAME}"; then
    if curl -fsSL "${BASE_URL}/SHA256SUMS.txt" -o "$_tmp/SHA256SUMS.txt" 2>/dev/null; then
        expected_sha="$(awk -v name="$ARCHIVE_NAME" '$2 == name || $2 == "*"name {print $1; exit}' "$_tmp/SHA256SUMS.txt")"
        actual_sha="$(sha256sum "$_tmp/${ARCHIVE_NAME}" | awk '{print $1}')"
        if [[ -n "$expected_sha" && "$expected_sha" != "$actual_sha" ]]; then
            die "SHA-256 mismatch for ${ARCHIVE_NAME} (expected $expected_sha, got $actual_sha)"
        fi
        log_ok "Verified SHA-256 checksum for ${ARCHIVE_NAME}"
    fi

    mkdir -p "$_tmp/extract" "$ICONS_DIR" "$SOUNDS_DIR/start"
    tar --zstd -xf "$_tmp/${ARCHIVE_NAME}" -C "$_tmp/extract"

    if [[ -d "$_tmp/extract/icons" ]]; then
        cp -a "$_tmp/extract/icons/." "$ICONS_DIR/"
        log_ok "Installed EvhOS icon packs -> $ICONS_DIR"
    fi
    if [[ -d "$_tmp/extract/sounds" ]]; then
        cp -a "$_tmp/extract/sounds/." "$SOUNDS_DIR/"
        log_ok "Installed EvhOS media sounds -> $SOUNDS_DIR"
    fi
else
    log_warn "Release asset ${ASSETS_TAG}/${ARCHIVE_NAME} is not reachable yet (offline or unpublished)."
    log_warn "The shell still works with system Papirus icons; re-run 'evhos-dots update' once the release is live."
fi
