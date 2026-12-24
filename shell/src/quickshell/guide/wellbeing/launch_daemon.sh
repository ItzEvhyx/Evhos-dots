#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/caching.sh"
exec "$HOME/.local/bin/evhos-focusd"
