#!/bin/bash
# GUI start test, part of the smoke test (ci/smoke-in-container.sh), run as an unprivileged
# user in the container: opens a model in the installed package inside a headless sway and
# checks on a screenshot that the 3D view really shows the build plate and the model.
# "The process is still running" is not enough: a blank 3D view, or a modal dialog before the
# main window, keeps running just as well.
#
# Usage: ci/gui-start.sh <x11|wayland> <model.stl> <output dir>
# Exit 0 once the check passes and the app is still running 5 s later; 1 otherwise. The last
# screenshot, the colour counts and the logs stay in the output dir.
set -euo pipefail

mode=$1 model=$(realpath "$2") out=$(realpath "$3")
timeout_s=${GUI_START_TIMEOUT:-120}
case $mode in x11 | wayland) ;; *)
	echo "gui-start: unknown mode $mode" >&2
	exit 2
	;;
esac

work=$(mktemp -d)
pids=()
cleanup() {
	[ ${#pids[@]} -eq 0 ] || kill -KILL "${pids[@]}" 2>/dev/null || true
	wait 2>/dev/null || true
	rm -rf "$work"
}
trap cleanup EXIT
export XDG_RUNTIME_DIR=$work/run
mkdir -m 0700 "$XDG_RUNTIME_DIR"
# Never reach a real session, software rendering only, a locale the app accepts.
unset DISPLAY WAYLAND_DISPLAY
export LIBGL_ALWAYS_SOFTWARE=1 LANG=en_US.UTF-8
# No network for the app: online it offers a preset update in a dialog over the 3D view.
export http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9 all_proxy=http://127.0.0.1:9

# A profile past the first start: certificate store accepted, X1 Carbon chosen. Without it
# the app waits in a dialog before the main window.
mkdir "$work/data"
cat >"$work/data/BambuStudio.conf" <<'EOF'
{
  "app": {
    "language": "en_US",
    "region": "North America",
    "show_splash_screen": "false",
    "show_hints": "false",
    "single_instance": "false",
    "tls_cert_store_accepted": "yes",
    "tls_accepted_cert_store_location": "/etc/ssl/certs/ca-certificates.crt"
  },
  "firstguide": { "finish": "1", "privacyuse": "false" },
  "models": [
    { "vendor": "BBL", "model": "Bambu Lab X1 Carbon", "nozzle_diameter": "\"0.4\"" }
  ],
  "filaments": ["Bambu PLA Basic @BBL X1C"],
  "presets": {
    "machine": "Bambu Lab X1 Carbon 0.4 nozzle",
    "process": "0.20mm Standard @BBL X1C",
    "filaments": ["Bambu PLA Basic @BBL X1C"]
  }
}
EOF

# sway gives both modes the same full-size window; X11 runs through its Xwayland. The copy
# drops the binary's file capability, which an unprivileged container may not execute.
xwayland=disable
[ "$mode" = wayland ] || xwayland=force
printf 'output HEADLESS-1 resolution 1600x1000\ndefault_border none\nxwayland %s\nexec env > %s\n' \
	"$xwayland" "$work/env" >"$work/sway.conf"
cp /usr/bin/sway "$work/sway"
WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
	"$work/sway" -c "$work/sway.conf" >"$out/$mode-sway.log" 2>&1 &
pids+=($!)
for _ in $(seq 50); do
	grep -q '^WAYLAND_DISPLAY=' "$work/env" 2>/dev/null && break
	sleep 0.2
done
WAYLAND_DISPLAY=$(sed -n 's/^WAYLAND_DISPLAY=//p' "$work/env")
[ -n "$WAYLAND_DISPLAY" ] || {
	echo "gui-start: sway did not start" >&2
	tail -n 20 "$out/$mode-sway.log" >&2
	exit 1
}
export WAYLAND_DISPLAY
SWAYSOCK=$(sed -n 's/^SWAYSOCK=//p' "$work/env")
export SWAYSOCK

# In Wayland mode there is no X server at all, so the app cannot fall back to X11 unnoticed.
appenv=(GDK_BACKEND="$mode")
[ "$mode" = wayland ] || appenv+=(DISPLAY="$(sed -n 's/^DISPLAY=//p' "$work/env")")
start=$SECONDS
env "${appenv[@]}" bambu-studio --datadir "$work/data" "$model" >"$out/$mode-app.log" 2>&1 &
app=$!
pids+=("$app")

# Counts pixels in the 3D view, right of the sidebar, below the toolbar and above the
# notifications: the dark grey build plate, and the green model. The zoom of the first view
# differs between the modes, so the limits below are far under both; an empty view has none.
view=(-crop 1075x730+515+140 +repage)
plate_pixels() {
	magick "$1" "${view[@]}" -fuzz 6% -fill black +opaque '#3f4443' \
		-fill white -opaque '#3f4443' -format '%[fx:round(mean*w*h)]' info:
}
model_pixels() {
	magick "$1" "${view[@]}" -fx 'g-r>0.12 && g-b>0.06' -format '%[fx:round(mean*w*h)]' info:
}
# Titles of all open windows, one per line: more than the main window means that a dialog is
# open (e.g. "Loading of a model file failed").
windows() {
	swaymsg -t get_tree -r | jq -r '.. | objects | select(.pid? and (.type == "con" or .type == "floating_con")) | .name'
}
shot=$out/$mode.png
while :; do
	kill -0 "$app" 2>/dev/null || {
		rc=0
		wait "$app" || rc=$?
		echo "gui-start: $mode: the app exited by itself (exit $rc)" >&2
		tail -n 20 "$out/$mode-app.log" >&2
		exit 1
	}
	grim "$shot"
	plate=$(plate_pixels "$shot")
	cube=$(model_pixels "$shot")
	open=$(windows)
	if [ "$plate" -ge 4000 ] && [ "$cube" -ge 200 ] && [ "$(wc -l <<<"$open")" -eq 1 ]; then
		break
	fi
	if [ $((SECONDS - start)) -ge "$timeout_s" ]; then
		echo "gui-start: $mode: no build plate and model in an unobstructed 3D view after ${timeout_s} s" \
			"(plate pixels: $plate, model pixels: $cube, windows: ${open//$'\n'/, })" >&2
		tail -n 20 "$out/$mode-app.log" >&2
		exit 1
	fi
	sleep 2
done
took=$((SECONDS - start))
sleep 5
kill -0 "$app" 2>/dev/null || {
	echo "gui-start: $mode: the app exited right after the 3D view appeared" >&2
	exit 1
}
echo "gui-start: $mode: 3D view shown after $took s (plate pixels: $plate, model pixels: $cube)"
