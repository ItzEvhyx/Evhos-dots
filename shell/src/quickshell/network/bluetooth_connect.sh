#!/usr/bin/env bash
set -u

MAC="${1:-}"
DEV_PATH="${2:-}"

if [[ -z "$MAC" ]]; then
    echo "ERROR:Missing MAC address"
    exit 1
fi

MAC_UPPER="$(printf '%s' "$MAC" | tr '[:lower:]' '[:upper:]')"
if [[ -z "$DEV_PATH" ]]; then
    DEV_PATH="/org/bluez/hci0/dev_${MAC_UPPER//:/_}"
fi
ADAPTER_PATH="${DEV_PATH%/dev_*}"

get_prop() {
    local iface="$1"
    local prop="$2"
    busctl get-property org.bluez "$DEV_PATH" "$iface" "$prop" 2>/dev/null | awk '{print $2}'
}

is_key_error() {
    local msg="$1"
    [[ "$msg" == *"br-connection-key-missing"* \
    || "$msg" == *"AuthenticationFailed"* \
    || "$msg" == *"Authentication Failed"* \
    || "$msg" == *"AuthenticationRejected"* \
    || "$msg" == *"Permission denied"* ]]
}

has_audio_sink_uuid() {
    busctl get-property org.bluez "$DEV_PATH" org.bluez.Device1 UUIDs 2>/dev/null | grep -qi "0000110b-0000-1000-8000-00805f9b34fb"
}

# Trust device first so reconnects and profile requests are permitted.
busctl set-property org.bluez "$DEV_PATH" org.bluez.Device1 Trusted b true 2>/dev/null || true

PAIRED="$(get_prop org.bluez.Device1 Paired)"
BONDED="$(get_prop org.bluez.Device1 Bonded)"

# Pair unpaired devices with Pairable enabled and a NoInputNoOutput agent so
# BlueZ creates a persistent bond (Bonded=yes) instead of dropping Paired on disconnect.
if [[ "$PAIRED" != "true" && "$BONDED" != "true" ]]; then
    busctl set-property org.bluez "$ADAPTER_PATH" org.bluez.Adapter1 Pairable b true 2>/dev/null || true
    PAIR_OUT="$(bluetoothctl --agent NoInputNoOutput --timeout 20 pair "$MAC_UPPER" 2>&1)"
    PAIR_RC=$?
    PAIRED="$(get_prop org.bluez.Device1 Paired)"
    BONDED="$(get_prop org.bluez.Device1 Bonded)"
    if [[ "$PAIRED" != "true" && "$BONDED" != "true" ]]; then
        if is_key_error "$PAIR_OUT"; then
            echo "KEY_MISSING"
            exit 2
        fi
        ERR_LINE="$(printf '%s\n' "$PAIR_OUT" | grep -iE 'Failed|Error' | tail -n 1)"
        echo "ERROR:${ERR_LINE:-Pairing failed (exit $PAIR_RC)}"
        exit 1
    fi
    busctl set-property org.bluez "$DEV_PATH" org.bluez.Device1 Trusted b true 2>/dev/null || true
fi

BREDR_PAIRED="$(get_prop org.bluez.Bearer.BREDR1 Paired)"
BREDR_CONN="$(get_prop org.bluez.Bearer.BREDR1 Connected)"
LE_CONN="$(get_prop org.bluez.Bearer.LE1 Connected)"

# If a dual-mode Classic device is stuck in LE-only mode, disconnect LE first so
# BlueZ does not treat the device as already connected and skip BR/EDR audio.
if [[ "$BREDR_PAIRED" == "true" && "$BREDR_CONN" != "true" && "$LE_CONN" == "true" ]]; then
    busctl call org.bluez "$DEV_PATH" org.bluez.Bearer.LE1 Disconnect 2>/dev/null || \
        busctl call org.bluez "$DEV_PATH" org.bluez.Device1 Disconnect 2>/dev/null || true
    sleep 0.5
fi

# Connect via Device1.Connect so BlueZ connects profiles and surfaces real D-Bus errors.
CONN_OUT="$(busctl call org.bluez "$DEV_PATH" org.bluez.Device1 Connect 2>&1)"
CONN_RC=$?

if [[ "$CONN_RC" -ne 0 ]]; then
    if is_key_error "$CONN_OUT"; then
        echo "KEY_MISSING"
        exit 2
    fi
    # If Device1.Connect failed with a non-key error on a Classic audio device,
    # try A2DP Audio Sink directly before giving up.
    if [[ "$BREDR_PAIRED" == "true" ]] && has_audio_sink_uuid; then
        PROF_OUT="$(busctl call org.bluez "$DEV_PATH" org.bluez.Device1 ConnectProfile s "0000110b-0000-1000-8000-00805f9b34fb" 2>&1)"
        PROF_RC=$?
        if [[ "$PROF_RC" -eq 0 ]]; then
            echo "OK"
            exit 0
        fi
        if is_key_error "$PROF_OUT"; then
            echo "KEY_MISSING"
            exit 2
        fi
    fi
    echo "ERROR:${CONN_OUT:-Connect failed}"
    exit 1
fi

# Guard against dual-mode devices where Device1.Connect only brought up LE instead of BR/EDR audio.
if [[ "$BREDR_PAIRED" == "true" ]] && has_audio_sink_uuid; then
    sleep 0.6
    BREDR_CONN="$(get_prop org.bluez.Bearer.BREDR1 Connected)"
    LE_CONN="$(get_prop org.bluez.Bearer.LE1 Connected)"
    if [[ "$BREDR_CONN" != "true" && "$LE_CONN" == "true" ]]; then
        PROF_OUT="$(busctl call org.bluez "$DEV_PATH" org.bluez.Device1 ConnectProfile s "0000110b-0000-1000-8000-00805f9b34fb" 2>&1)"
        PROF_RC=$?
        if [[ "$PROF_RC" -ne 0 ]]; then
            # Disconnect the stray LE-only link so the UI doesn't falsely show Connected without audio.
            busctl call org.bluez "$DEV_PATH" org.bluez.Bearer.LE1 Disconnect 2>/dev/null || true
            if is_key_error "$PROF_OUT"; then
                echo "KEY_MISSING"
                exit 2
            fi
            echo "LE_ONLY:${PROF_OUT:-Audio profile unavailable}"
            exit 3
        fi
    fi
fi

echo "OK"
exit 0
