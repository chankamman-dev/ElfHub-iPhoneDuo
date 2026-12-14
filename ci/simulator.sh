#!/bin/bash
set -euo pipefail
mkdir -p results
device=$(xcrun simctl list devices available | awk -F '[()]' '/iPhone Duo/{id=$2} END {print id}')
test -n "$device"
bundle=io.github.elfhub
xcrun simctl bootstatus "$device" -b >> results/boot.txt
app="$PWD/build/dd/Build/Products/Debug-iphonesimulator/ElfHub.app"
ditto "$app" "$RUNNER_TEMP/ElfHub.app"
xcrun simctl install "$device" "$RUNNER_TEMP/ElfHub.app"
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
doc="$container/Documents"
mkdir -p "$doc"
python3 - "$doc" <<'PY'
from pathlib import Path
import stat, sys, zipfile
doc=Path(sys.argv[1])
for tag,name in [('parent','../escape'),('absolute','/tmp/escape'),('link','link')]:
    with zipfile.ZipFile(doc/(tag+'.zip'),'w') as z:
        info=zipfile.ZipInfo(name)
        if tag=='link':
            info.external_attr=(stat.S_IFLNK|0o777)<<16
        z.writestr(info,'../test')
PY
function finish {
  for f in "$doc"/{ready,archive-check,frame-*,returned-*,tabletop-*,blue,purple,pixel,ElfHub-last-error.txt}; do
    if [[ -f "$f" ]]; then cp "$f" results/; fi
  done
  if [[ -f results/engine.log ]]; then tail -60 results/engine.log; fi
  if [[ -f results/layout.log ]]; then tail -30 results/layout.log; fi
}
trap finish EXIT
function expect {
  for i in {1..90}; do
    if [[ -s "$doc/$1" ]]; then cat "$doc/$1"; echo; return 0; fi
    if [[ "$1" == frame-* && -s "$doc/returned-${1#frame-}" ]]; then
      cat "$doc/returned-${1#frame-}"
      return 1
    fi
    sleep 0.5
  done
  echo "Timeout waiting for $1"
  xcrun simctl io "$device" screenshot --display=1 results/timeout.png || true
  return 1
}
xcrun simctl launch --terminate-running-process --stdout="$PWD/results/layout.log" --stderr="$PWD/results/engine.log" "$device" "$bundle" --exercise
expect ready
cat "$doc/archive-check"
ctl="$PWD/build/devicehubctl"
function snap {
  sleep 2
  xcrun simctl io "$device" screenshot --display="$1" "results/$2.png"
}
function poseShot {
  "$ctl" "$device" hinge "$1" 1
  snap "$2" "$3"
}
function tabletop {
  if "$ctl" "$device" rotate; then
    sleep 2
    if [[ -s "$doc/tabletop-$1" ]]; then
      cat "$doc/tabletop-$1"
      snap 3 "$1-table"
    else
      echo "::warning::No measured horizontal hinge for $1"
    fi
    "$ctl" "$device" rotate 3 || true
    sleep 2
  else
    echo "::warning::DeviceHub rotation unavailable for $1"
  fi
}
open -a DeviceHub --args -CurrentDeviceUDID "$device" || true
sleep 4
poseShot 0 1 library-outer
poseShot 180 3 library-open
poseShot 118 3 library-book
tabletop library
poseShot 0 1 library-closed
failed=0
for game in biniku yuno; do
  touch "$doc/play-$game"
  if ! expect "frame-$game"; then
    touch "$doc/stop-$game"
    failed=1
    continue
  fi
  poseShot 180 3 "$game-open"
  poseShot 118 3 "$game-book"
  grep 'folded: true' "$doc/frame-$game" || failed=1
  if [[ "$game" = yuno ]]; then
    expect blue
    echo "AI5 rendered blue successfully."
    touch "$doc/tap"
    expect purple
    echo "AI5 rendered purple after bridge input."
    snap 3 ai5-after-tap
  fi
  tabletop "$game"
  poseShot 0 1 "$game-closed"
  grep 'folded: false' "$doc/frame-$game" || failed=1
  touch "$doc/stop-$game"
  expect "returned-$game"
  grep -Fxq ok "$doc/returned-$game" || failed=1
done
poseShot 180 3 returned
test "$failed" = 0
echo "Both native sessions returned to the library."
grep -Fxq ok "$doc/archive-check"
