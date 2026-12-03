#!/usr/bin/env bash
# Replaces each low-res Workshop thumbnail with a full-size frame of the live wallpaper,
# rendered by a second we-layerd on a hidden headless output so nothing shows on screen.
# Usage: snap-workshop.sh <caelestia config dir> <wallpapers dir> <renderer dir> <state dir>
set -u
config=$1 previews=$2/Workshop renderer=$3 state=$4
mkdir -p "$state"

todo=()
for t in "$config"/workshop/*.toml; do
    n=$(basename "$t" .toml)
    [[ -f $previews/$n.jpg && ! -e $state/$n ]] && todo+=("$t")
done
((${#todo[@]})) || exit 0

out=WESNAP$$
rt=$(mktemp -d)
pid=
cleanup() {
    [[ $pid ]] && kill "$pid" 2>/dev/null && wait "$pid" 2>/dev/null
    hyprctl output remove "$out" >/dev/null 2>&1
    rm -rf "$config/monitors/$out" "$rt"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

# Caelestia must ignore the helper output, or its bar and background would cover the frame.
mkdir -p "$config/monitors/$out"
echo '{"enabled": false}' > "$config/monitors/$out/shell.json"
# shortcut: headless outputs default to 1920x1080, set a monitor rule for it on other screen sizes.
hyprctl output create headless "$out" >/dev/null || exit 1
# The running wallpaper daemon also attaches to new outputs; let it go first so our layer ends up on top.
sleep 2

locked() { [[ $(qs ipc -c caelestia call lock isLocked 2>/dev/null) == true ]]; }

# Our renderer must be the topmost background layer on the helper output.
on_top() {
    hyprctl layers -j | jq -e --arg o "$out" --argjson p "$1" '.[$o].levels["0"] | last | .pid == $p' >/dev/null
}

for t in "${todo[@]}"; do
    n=$(basename "$t" .toml)
    locked && break

    # Video wallpapers never fire the ready hook; their full-size frame is right in the file.
    src=$(sed -n 's/^source = "\(.*\)"$/\1/p' "$t" | head -1)
    video=$(sed '1s/^\xEF\xBB\xBF//' "$src/project.json" 2>/dev/null | jq -r 'select((.type // "") | ascii_downcase == "video") | .file // empty' 2>/dev/null)
    if [[ $video ]]; then
        ffmpeg -nostdin -v error -y -ss 1 -i "$src/$video" -frames:v 1 -q:v 2 "$rt/frame.jpg" &&
            mv "$rt/frame.jpg" "$previews/$n.jpg" && touch "$state/$n"
        continue
    fi

    {
        sed -e '/^source = /d' -e '/^\[hooks/,$d' "$t"
        printf '[hooks.wallpaper_applied]\ncommand = "/usr/bin/echo"\nargs = ["ready"]\n\n[outputs.%s]\nwallpaper_id = "snap"\n' "$out"
        # Same text-stripped copy the live renderer uses, so previews show no leaking clocks either.
        printf 'source = "%s"\n' "$(python3 "$(dirname "$0")/workshop_scene.py" "$src" "$(dirname "$state")")"
    } > "$rt/snap.toml"

    # A separate runtime dir and network namespace sidestep we-layerd's single-instance lock and abstract socket.
    coproc SNAP {
        WAYLAND_DISPLAY=$XDG_RUNTIME_DIR/${WAYLAND_DISPLAY:-wayland-0} XDG_RUNTIME_DIR=$rt \
            WE_CEF_HELPER_PATH=$renderer/lib/we-cef-helper \
            WE_CEF_RESOURCES_DIR=$renderer/lib/cef \
            WE_CEF_LOCALES_DIR=$renderer/lib/cef/locales \
            GST_PLUGIN_PATH_1_0=$renderer/lib/gstreamer-1.0${GST_PLUGIN_PATH_1_0:+:$GST_PLUGIN_PATH_1_0} \
            PATH=$renderer/lib/we-layerd:$PATH \
            exec unshare -rn "$renderer/bin/we-layerd" run --config "$rt/snap.toml" 2>/dev/null
    }
    pid=$SNAP_PID
    if timeout 30 grep -m1 -qx ready <&"${SNAP[0]}"; then
        sleep 3 # let intro animations settle
        if ! locked && on_top "$pid" && grim -o "$out" -t jpeg -q 92 "$rt/frame.jpg"; then
            mv "$rt/frame.jpg" "$previews/$n.jpg" && touch "$state/$n"
        fi
    else
        echo "Workshop snapshot failed: $n" >&2
    fi
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    pid=
done
