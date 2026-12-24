#!/usr/bin/env bash

PACTL_JSON="$(pactl list cards 2>/dev/null | awk '
    /Name: bluez_card/ {
        match($0, /bluez_card\.[0-9A-Fa-f_]+/)
        mac = substr($0, RSTART+11, RLENGTH-11)
        gsub(/_/, ":", mac)
        mac = tolower(mac)
        found=1
    }
    found && /Active Profile:/ {
        sub(/.*Active Profile: /, "")
        prof = $0
        if (prof ~ /a2dp/) prof = "Hi-Fi (A2DP)"
        else if (prof ~ /headset|hfp|hsp/) prof = "Headset (HFP)"
        else if (prof == "off") prof = "None"
        else prof = "Connected"

        printf "%s\037%s\n", mac, prof
        found=0
    }
' | jq -R -s -c '
    split("\n") | map(select(length > 0) | split("\u001f")) | map({(.[0]): .[1]}) | add // {}
')"

[[ -z "$PACTL_JSON" ]] && PACTL_JSON='{}'

# Detect dual-mode Classic devices stuck with only BLE connected (no BR/EDR audio link).
LE_ONLY_LINES=""
while IFS= read -r dev_path; do
    [[ -z "$dev_path" ]] && continue
    bredr_paired="$(busctl get-property org.bluez "$dev_path" org.bluez.Bearer.BREDR1 Paired 2>/dev/null | awk '{print $2}')"
    [[ "$bredr_paired" != "true" ]] && continue
    bredr_conn="$(busctl get-property org.bluez "$dev_path" org.bluez.Bearer.BREDR1 Connected 2>/dev/null | awk '{print $2}')"
    le_conn="$(busctl get-property org.bluez "$dev_path" org.bluez.Bearer.LE1 Connected 2>/dev/null | awk '{print $2}')"
    if [[ "$bredr_conn" != "true" && "$le_conn" == "true" ]]; then
        mac="${dev_path##*/dev_}"
        mac="$(printf '%s' "${mac//_/:}" | tr '[:upper:]' '[:lower:]')"
        LE_ONLY_LINES+="${mac}"$'\037'"No Audio (LE only)"$'\n'
    fi
done < <(busctl tree --list org.bluez 2>/dev/null | grep -E '^/org/bluez/hci[0-9]+/dev_[0-9A-Fa-f_]+$')

if [[ -n "$LE_ONLY_LINES" ]]; then
    LE_ONLY_JSON="$(printf '%s' "$LE_ONLY_LINES" | jq -R -s -c '
        split("\n") | map(select(length > 0) | split("\u001f")) | map({(.[0]): .[1]}) | add // {}
    ')"
    jq -n -c --argjson le "$LE_ONLY_JSON" --argjson pa "$PACTL_JSON" '$le + $pa'
else
    printf '%s\n' "$PACTL_JSON"
fi
