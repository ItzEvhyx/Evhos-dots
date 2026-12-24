#!/usr/bin/env bash
set -euo pipefail

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/evhos/gamemode"
STATE_FILE="$CACHE_DIR/state.json"
LOCK_FILE="$CACHE_DIR/lock"
mkdir -p "$CACHE_DIR"

exec 9>"$LOCK_FILE"
flock -w 10 9 || { echo "Game Mode is busy" >&2; exit 1; }

ACTION="${1:-toggle}"
SCHEDULER="${GAMEMODE_SCX:-scx_lavd}"

resolve_hypr_env() {
    if [[ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" && -d "${XDG_RUNTIME_DIR:-/run/user/$UID}/hypr" ]]; then
        local sig
        sig="$(ls -1t "${XDG_RUNTIME_DIR:-/run/user/$UID}/hypr" 2>/dev/null | head -n 1 || true)"
        [[ -n "$sig" ]] && export HYPRLAND_INSTANCE_SIGNATURE="$sig"
    fi
}

is_active() {
    [[ -f "$STATE_FILE" ]] && python3 -c '
import json, sys
try:
    with open(sys.argv[1]) as f:
        sys.exit(0 if json.load(f).get("active") else 1)
except Exception:
    sys.exit(1)
' "$STATE_FILE"
}

get_scx_state() {
    if command -v scxcli >/dev/null 2>&1; then
        scxcli get --json 2>/dev/null || echo "{}"
    else
        echo "{}"
    fi
}

run_scx() {
    local target="$1"
    if [[ ! -x /usr/bin/scxcli ]]; then
        return 0
    fi
    [[ -z "$target" ]] && target="default"
    if [[ "$EUID" -eq 0 ]]; then
        /usr/bin/scxcli start "$target" </dev/null >/dev/null 2>&1 || true
    elif command -v pkexec >/dev/null 2>&1; then
        pkexec /usr/bin/scxcli start "$target" </dev/null >/dev/null 2>&1 || true
    fi
}

apply_hypr_lua() {
    local lua_code="$1"
    local batch_fallback="$2"
    if command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
        if ! hyprctl eval "$lua_code" >/dev/null 2>&1; then
            hyprctl --batch "$batch_fallback" >/dev/null 2>&1 || true
        fi
    fi
}

enable_game_mode() {
    if is_active; then
        echo "on"
        return 0
    fi

    resolve_hypr_env

    local prev_profile=""
    if command -v powerprofilesctl >/dev/null 2>&1; then
        prev_profile="$(powerprofilesctl get 2>/dev/null || true)"
    fi

    local scx_json
    scx_json="$(get_scx_state)"

    # Snapshot current Hyprland options + power profile + sched-ext state atomically
    python3 - "$STATE_FILE" "$prev_profile" "$scx_json" "$SCHEDULER" <<'PY'
import json, os, subprocess, sys, tempfile

state_file, prev_profile, scx_raw, target_sched = sys.argv[1:5]
opts = [
    "animations:enabled",
    "decoration:blur:enabled",
    "decoration:shadow:enabled",
    "decoration:rounding",
    "decoration:dim_inactive",
    "general:allow_tearing",
    "render:direct_scanout",
]

hypr = {}
for opt in opts:
    try:
        out = subprocess.check_output(["hyprctl", "-j", "getoption", opt], text=True, stderr=subprocess.DEVNULL)
        data = json.loads(out)
        if "bool" in data:
            hypr[opt] = bool(data["bool"])
        elif "int" in data:
            hypr[opt] = int(data["int"])
        elif "float" in data:
            hypr[opt] = float(data["float"])
    except Exception:
        pass

prev_scx = "default"
try:
    s = json.loads(scx_raw)
    running = s.get("running")
    if isinstance(running, dict):
        prev_scx = running.get("id") or running.get("scheduler") or "default"
    elif isinstance(running, str) and running.strip() and running.strip().lower() not in ("nothing", "none"):
        prev_scx = running.strip()
except Exception:
    pass

state = {
    "active": True,
    "scheduler": target_sched,
    "prev": {
        "hypr": hypr,
        "power_profile": prev_profile,
        "scx": prev_scx,
    },
}

fd, tmp = tempfile.mkstemp(dir=os.path.dirname(state_file), prefix=".state-")
try:
    with os.fdopen(fd, "w") as f:
        json.dump(state, f, indent=2)
    os.replace(tmp, state_file)
except Exception:
    os.unlink(tmp)
    raise
PY

    # 1. Strip Hyprland compositor effects & enable low-latency gaming scanout/tearing
    apply_hypr_lua \
        'hl.config({ animations = { enabled = false }, decoration = { blur = { enabled = false }, shadow = { enabled = false }, rounding = 0, dim_inactive = false }, general = { allow_tearing = true }, render = { direct_scanout = 2 } })' \
        'keyword animations:enabled 0; keyword decoration:blur:enabled 0; keyword decoration:shadow:enabled 0; keyword decoration:rounding 0; keyword decoration:dim_inactive 0; keyword general:allow_tearing 1; keyword render:direct_scanout 2'

    # 2. Force CPU performance profile
    if command -v powerprofilesctl >/dev/null 2>&1; then
        powerprofilesctl set performance >/dev/null 2>&1 || true
    fi

    # 3. Attach sched-ext gaming scheduler (scx_lavd)
    run_scx "$SCHEDULER"

    echo "on"
}

disable_game_mode() {
    if ! is_active; then
        echo "off"
        return 0
    fi

    resolve_hypr_env

    # Parse saved values and build exact Lua + fallback restore commands
    local restore_lua restore_batch prev_profile prev_scx
    eval "$(python3 - "$STATE_FILE" <<'PY'
import json, shlex, sys

with open(sys.argv[1]) as f:
    state = json.load(f)

prev = state.get("prev", {})
hypr = prev.get("hypr", {})

def get_bool(key, default):
    v = hypr.get(key, default)
    return bool(v)

def get_int(key, default):
    v = hypr.get(key, default)
    return int(v)

anim = get_bool("animations:enabled", True)
blur = get_bool("decoration:blur:enabled", True)
shadow = get_bool("decoration:shadow:enabled", False)
rounding = get_int("decoration:rounding", 5)
dim = get_bool("decoration:dim_inactive", True)
tearing = get_bool("general:allow_tearing", False)
scanout = get_int("render:direct_scanout", 0)

lb = lambda b: "true" if b else "false"
ib = lambda b: "1" if b else "0"

lua = (
    f"hl.config({{ "
    f"animations = {{ enabled = {lb(anim)} }}, "
    f"decoration = {{ blur = {{ enabled = {lb(blur)} }}, shadow = {{ enabled = {lb(shadow)} }}, rounding = {rounding}, dim_inactive = {lb(dim)} }}, "
    f"general = {{ allow_tearing = {lb(tearing)} }}, "
    f"render = {{ direct_scanout = {scanout} }} "
    f"}})"
)

batch = "; ".join([
    f"keyword animations:enabled {ib(anim)}",
    f"keyword decoration:blur:enabled {ib(blur)}",
    f"keyword decoration:shadow:enabled {ib(shadow)}",
    f"keyword decoration:rounding {rounding}",
    f"keyword decoration:dim_inactive {ib(dim)}",
    f"keyword general:allow_tearing {ib(tearing)}",
    f"keyword render:direct_scanout {scanout}",
])

print("restore_lua=" + shlex.quote(lua))
print("restore_batch=" + shlex.quote(batch))
print("prev_profile=" + shlex.quote(str(prev.get("power_profile") or "")))
print("prev_scx=" + shlex.quote(str(prev.get("scx") or "default")))
PY
)"

    # 1. Restore Hyprland compositor options
    apply_hypr_lua "$restore_lua" "$restore_batch"

    # 2. Restore CPU power profile
    if [[ -n "$prev_profile" ]] && command -v powerprofilesctl >/dev/null 2>&1; then
        powerprofilesctl set "$prev_profile" >/dev/null 2>&1 || true
    fi

    # 3. Restore sched-ext scheduler
    run_scx "$prev_scx"

    # 4. Mark inactive atomically
    python3 - "$STATE_FILE" <<'PY'
import json, os, sys, tempfile
state_file = sys.argv[1]
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(state_file), prefix=".state-")
try:
    with os.fdopen(fd, "w") as f:
        json.dump({"active": False}, f, indent=2)
    os.replace(tmp, state_file)
except Exception:
    os.unlink(tmp)
    raise
PY

    echo "off"
}

case "$ACTION" in
    on|enable)
        enable_game_mode
        ;;
    off|disable)
        disable_game_mode
        ;;
    toggle)
        if is_active; then
            disable_game_mode
        else
            enable_game_mode
        fi
        ;;
    status)
        if is_active; then
            echo "on"
        else
            echo "off"
        fi
        ;;
    *)
        echo "Usage: $0 {on|off|toggle|status}" >&2
        exit 2
        ;;
esac
