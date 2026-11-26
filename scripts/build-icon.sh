#!/bin/sh
# Generate the macOS app icon from the selected transparent PNG source.
# Native sips creates standard and Retina representations; iconutil packs them
# into one ICNS, replacing the destination only after successful conversion.
set -eu
task_project_root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
task_icon_source="$task_project_root/img/ForgetfulChat.png"
task_icon_destination="$task_project_root/img/ForgetfulChat.icns"
if [ -L "$task_icon_source" ] || [ ! -f "$task_icon_source" ]; then
    echo 'Required icon source is missing or not a regular file: img/ForgetfulChat.png' >&2
    exit 1
fi
task_icon_work=$(mktemp -d "${TMPDIR:-/tmp}/forgetfulchat-icon.XXXXXX")
trap 'rm -rf "$task_icon_work"' EXIT HUP INT TERM
task_icon_set="$task_icon_work/ForgetfulChat.iconset"
mkdir "$task_icon_set"
for task_icon_size in 16 32 128 256 512; do
    task_icon_retina=$((task_icon_size * 2))
    sips -z "$task_icon_size" "$task_icon_size" "$task_icon_source" \
        --out "$task_icon_set/icon_${task_icon_size}x${task_icon_size}.png" >/dev/null
    sips -z "$task_icon_retina" "$task_icon_retina" "$task_icon_source" \
        --out "$task_icon_set/icon_${task_icon_size}x${task_icon_size}@2x.png" >/dev/null
done
iconutil -c icns "$task_icon_set" -o "$task_icon_work/ForgetfulChat.icns"
mv "$task_icon_work/ForgetfulChat.icns" "$task_icon_destination"
