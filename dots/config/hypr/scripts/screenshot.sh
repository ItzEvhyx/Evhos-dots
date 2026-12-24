#!/bin/sh
if [ "$1" = "region" ]; then
    geom=$(slurp) || exit 0
    grim -g "$geom" - | wl-copy
    exit 0
fi

dir="${XDG_RUNTIME_DIR:-/tmp}/screenshots"
mkdir -p "$dir"
find "$dir" -type f -mmin +1440 -delete

f="$dir/shot-$(date +%s).png"
grim "$f" || exit 1
wl-copy < "$f" || exit 1
notify-send -a Screenshot -i "$f" -h "string:image-path:$f" "Screenshot taken" "Copied to clipboard"
