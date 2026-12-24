#!/usr/bin/env bash
# Maintainer helper: Package EvhOS icon packs + heavy startup audio into evhos-assets.tar.zst
# and optionally upload them to the GitHub release `assets-v1` on ItzEvhyx/Evhos-dots.

set -euo pipefail

REPO_SLUG="${REPO_SLUG:-ItzEvhyx/Evhos-dots}"
TAG="${EVHOS_ASSETS_TAG:-assets-v1}"
OUT_DIR="${1:-/tmp/evhos-assets-dist}"
PUBLISH=0
[[ "${2:-}" == "--publish" || "${1:-}" == "--publish" ]] && PUBLISH=1
[[ "${1:-}" == "--publish" ]] && OUT_DIR="/tmp/evhos-assets-dist"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/icons" "$STAGE/sounds/start" "$OUT_DIR"

PACKS=(
    EvhOs-Facet
    EvhOs-Mono-Soft
    EvhOs-Mono-Soft-Light
    EvhOs-Pixel-Arcade
    EvhOs-Satin
    EvhOs-Sticker-Pals
    EvhOs-Type-Density
    EvhOs-Type-Density-Light
)

for pack in "${PACKS[@]}"; do
    if [[ -d "$HOME/.local/share/icons/$pack" ]]; then
        cp -a "$HOME/.local/share/icons/$pack" "$STAGE/icons/"
    else
        printf 'Warning: missing icon pack %s\n' "$pack" >&2
    fi
done

if [[ -f "$HOME/.local/share/evhos/src/assets/sounds/start/background.wav" ]]; then
    cp -a "$HOME/.local/share/evhos/src/assets/sounds/start/background.wav" "$STAGE/sounds/start/"
fi

ARCHIVE="$OUT_DIR/evhos-assets.tar.zst"
tar --zstd -cf "$ARCHIVE" -C "$STAGE" .
(cd "$OUT_DIR" && sha256sum evhos-assets.tar.zst > SHA256SUMS.txt)

ls -lh "$ARCHIVE" "$OUT_DIR/SHA256SUMS.txt"

if [[ "$PUBLISH" == "1" ]]; then
    if gh release view "$TAG" -R "$REPO_SLUG" >/dev/null 2>&1; then
        gh release upload "$TAG" "$ARCHIVE" "$OUT_DIR/SHA256SUMS.txt" --clobber -R "$REPO_SLUG"
    else
        gh release create "$TAG" "$ARCHIVE" "$OUT_DIR/SHA256SUMS.txt" \
            -R "$REPO_SLUG" \
            --title "EvhOS Assets Bundle ($TAG)" \
            --notes "Pre-packaged EvhOS icon packs (8 styles) and optional startup audio fetched automatically by install.sh."
    fi
fi
