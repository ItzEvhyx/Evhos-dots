#!/usr/bin/env bash
# Event-driven charger connection notifications (replaces 2s Python poller)
# and wakes battery alarm watchers immediately on power_supply uevents.

set -uo pipefail

POWER_DIR="${POWER_SUPPLY_DIR:-/sys/class/power_supply}"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}"

read_sys() {
    local val
    [[ -r "$1" ]] || return 1
    IFS= read -r val <"$1" 2>/dev/null || return 1
    printf '%s' "${val//[[:space:]]/}"
}

nudge_watcher() {
    local dir="$1"
    local pid_file="$dir/watcher.pid"
    local fifo="$dir/wake.fifo"
    local pid
    [[ -r "$pid_file" && -p "$fifo" ]] || return 0
    IFS= read -r pid <"$pid_file" 2>/dev/null || return 0
    if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
        exec 7<>"$fifo" 2>/dev/null || return 0
        printf '\n' >&7 2>/dev/null || true
        exec 7>&- 2>/dev/null || true
    fi
}

power_state() {
    local d type present online cap
    local has_bat=0 has_ac=0 ac_online=0 cap_sum=0 cap_cnt=0

    for d in "$POWER_DIR"/*; do
        [[ -d "$d" ]] || continue
        type=$(read_sys "$d/type" 2>/dev/null || true)
        case "$type" in
            Battery)
                present=$(read_sys "$d/present" 2>/dev/null || echo 1)
                if [[ "$present" != "0" ]]; then
                    has_bat=1
                    cap=$(read_sys "$d/capacity" 2>/dev/null || true)
                    if [[ "$cap" =~ ^[0-9]+$ ]]; then
                        (( cap_sum += cap, cap_cnt += 1 ))
                    fi
                fi
                ;;
            Mains|USB|USB_C|USB_PD)
                online=$(read_sys "$d/online" 2>/dev/null || true)
                if [[ "$online" == "0" || "$online" == "1" ]]; then
                    has_ac=1
                    [[ "$online" == "1" ]] && ac_online=1
                fi
                ;;
        esac
    done

    if (( !has_bat || !has_ac )); then
        CONNECTED=""
        PERCENTAGE=""
        return 1
    fi

    CONNECTED="$ac_online"
    if (( cap_cnt > 0 )); then
        PERCENTAGE=$(( (cap_sum + cap_cnt / 2) / cap_cnt ))
    else
        PERCENTAGE=""
    fi
    return 0
}

notify_power() {
    local connected="$1" pct="$2" title body icon
    if [[ "$connected" == "1" ]]; then
        title="Charger connected"
        body="Laptop is connected to power"
        icon="battery-good-charging-symbolic"
    else
        title="Charger disconnected"
        body="Laptop is running on battery"
        icon="battery-good-symbolic"
    fi
    if [[ -n "$pct" ]]; then
        body="${body} · ${pct}% battery"
    fi
    notify-send -a "Power" -i "$icon" "$title" "$body" >/dev/null 2>&1 || true
}

previous=""
CONNECTED=""
PERCENTAGE=""

if power_state; then
    previous="$CONNECTED"
fi

while true; do
    while IFS= read -r line; do
        # udevadm monitor prints blank lines or UDEV lines per event; act on UDEV lines
        [[ "$line" == UDEV* ]] || continue
        nudge_watcher "$RUNTIME_DIR/full-charge-alarm"
        nudge_watcher "$RUNTIME_DIR/low-battery-alarm"
        if power_state; then
            if [[ -n "$previous" && "$CONNECTED" != "$previous" ]]; then
                notify_power "$CONNECTED" "$PERCENTAGE"
            fi
            previous="$CONNECTED"
        fi
    done < <(stdbuf -oL udevadm monitor --udev --subsystem-match=power_supply 2>/dev/null)
    sleep 2
done
