#!/bin/bash
# Smoke test of a built package inside a fresh Arch container (called by
# .github/workflows/build-channel.yml after every build, so every release and every
# auto-port gate runs it). Installs the package like a user would, then:
#
#   1. namcap on the installed package: no error beyond tests/namcap-allowed-errors.txt;
#   2. headless slice: the bambu-studio CLI slices tests/cube-20mm.stl with the X1 Carbon,
#      0.20 mm Standard and Bambu PLA Basic system profiles under xvfb-run; it must exit 0
#      and write plate_1.gcode with 100 layers (20 mm / 0.2 mm), result.json with
#      return_code 0 and the project 3MF;
#   3. GUI start: the app opens the cube under xvfb-run and is still running after 30 s
#      (no crash on start-up, where most of the patched GUI code runs).
#
# Mounts:  /work/pkg  ci/ and tests/ of the trusted commit (never seen by the build), read-only
#          /out       the built package (exactly one *.pkg.tar.zst, copied out of the build's
#                     output), read-only
set -euo pipefail

# Setup is its own stage in the failure issue (ci/failure-excerpt.sh): a mirror or network
# failure here says nothing about the package. pacman runs up to three times for that.
echo "==> Smoke test setup"
retry() { # <command...>: up to three attempts, 30 s apart
	local i
	for i in 1 2 3; do
		"$@" && return 0
		[ "$i" -eq 3 ] || {
			echo "smoke setup: attempt $i failed, retrying in 30 s" >&2
			sleep 30
		}
	done
	return 1
}
pacman-key --init >/dev/null 2>&1
retry pacman -Syu --noconfirm --needed --disable-sandbox xorg-server-xvfb xorg-xauth namcap >/dev/null
shopt -s nullglob
pkgs=(/out/*.pkg.tar.zst)
[ ${#pkgs[@]} -eq 1 ] || {
	echo "smoke: expected one package in /out, found ${#pkgs[@]}" >&2
	exit 1
}
pkg=${pkgs[0]}

echo "--- install"
retry pacman -U --noconfirm --disable-sandbox "$pkg" >/dev/null

echo "==> Smoke test"
# After the install: namcap reports dependencies of an installed package as satisfied.
echo "--- namcap $(basename "$pkg")"
namcap "$pkg" | tee /tmp/namcap.txt
unexpected=$(sed -n 's/^[^ ]* E: //p' /tmp/namcap.txt | grep -vxF -f <(grep -v '^#' /work/pkg/tests/namcap-allowed-errors.txt) || true)
if [ -n "$unexpected" ]; then
	echo "smoke: namcap errors not in tests/namcap-allowed-errors.txt:" >&2
	echo "$unexpected" >&2
	exit 1
fi
useradd -m smoke
install -o smoke -m 0644 /work/pkg/tests/cube-20mm.stl /home/smoke/
profiles=/opt/BambuStudio/resources/profiles/BBL
machine="$profiles/machine/Bambu Lab X1 Carbon 0.4 nozzle.json"
process="$profiles/process/0.20mm Standard @BBL X1C.json"
filament="$profiles/filament/Bambu PLA Basic @BBL X1C.json"
for f in "$machine" "$process" "$filament"; do
	[ -f "$f" ] || {
		echo "smoke: system profile missing: $f" >&2
		exit 1
	}
done

echo "--- headless slice"
rc=0
# shellcheck disable=SC2016 # $1..$3 and ~ belong to the inner shell
runuser -u smoke -- env HOME=/home/smoke XDG_RUNTIME_DIR=/tmp/xdg-smoke bash -c '
	set -eu
	mkdir -p -m 0700 "$XDG_RUNTIME_DIR" ~/out
	cd ~
	timeout 600 xvfb-run -a -s "-screen 0 1280x1024x24" bambu-studio --datadir ~/data \
		--slice 0 --load-settings "$1;$2" --load-filaments "$3" \
		--outputdir ~/out --export-3mf cube.3mf cube-20mm.stl' smoke "$machine" "$process" "$filament" \
	>/tmp/slice.log 2>&1 || rc=$?
tail -n 20 /tmp/slice.log
out=/home/smoke/out
ls -l "$out"
[ "$rc" -eq 0 ] || {
	echo "smoke: bambu-studio --slice exited with $rc" >&2
	exit 1
}
grep -qxF '; total layer number: 100' "$out/plate_1.gcode" || {
	echo "smoke: plate_1.gcode missing or not 100 layers" >&2
	exit 1
}
grep -qE '"return_code": 0,' "$out/result.json" || {
	echo "smoke: result.json does not report return_code 0" >&2
	exit 1
}
[ -s "$out/cube.3mf" ] || {
	echo "smoke: cube.3mf not written" >&2
	exit 1
}
echo "sliced: $(grep -c '^G1 ' "$out/plate_1.gcode") G1 moves, 100 layers"

echo "--- GUI start"
rc=0
runuser -u smoke -- env HOME=/home/smoke XDG_RUNTIME_DIR=/tmp/xdg-smoke bash -c '
	cd ~
	timeout -s TERM 30 xvfb-run -a -s "-screen 0 1280x1024x24" bambu-studio --datadir ~/gui-data cube-20mm.stl' \
	>/tmp/gui.log 2>&1 || rc=$?
tail -n 20 /tmp/gui.log
# 124: still running when timeout stopped it after 30 s, the expected outcome.
[ "$rc" -eq 124 ] || {
	echo "smoke: the GUI exited by itself within 30 s (exit $rc)" >&2
	exit 1
}
echo "smoke test passed"
