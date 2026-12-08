#!/bin/bash
# Which way of moving a simulator's GPS actually moves what CoreLocation streams?
# Every EyeGo run froze the driver at its first simulated point (route `start`,
# bare `set`, clear+`set` all failed: 48077077300 = 165 identical "next location").
# One fresh sim per method (no carry-over), Maps open as the location client,
# then count what locationd emitted. No app, no agent: ~15 min.
set -u
OUT=${1:-results/gps-probe}; mkdir -p "$OUT"
PTS=("5.6150,-0.1650" "5.6120,-0.1680" "5.6090,-0.1710" "5.6060,-0.1740" "5.6030,-0.1770" "5.6000,-0.1800")

fresh() {  # -> UDID of a booted sim with Maps open and allowed location
  local u; u=$(xcrun simctl create "probe-$1" "iPhone 16 Pro")
  # Unredact ll in "@ClxSimulated ... ll, <lat>, <lng>" (48133821126: all <private>,
  # `log config --mode private_data:on` is refused). Subsystem profile, before boot.
  local lg=~/Library/Developer/CoreSimulator/Devices/$u/data/Library/Preferences/Logging/Subsystems
  mkdir -p "$lg"
  for s in com.apple.locationd.Position com.apple.locationd.Core; do
    plutil -create xml1 "$lg/$s.plist"
    plutil -insert DEFAULT-OPTIONS -dictionary "$lg/$s.plist"
    plutil -insert DEFAULT-OPTIONS.Enable-Private-Data -bool YES "$lg/$s.plist"
  done
  xcrun simctl boot "$u"; xcrun simctl bootstatus "$u" -b >/dev/null
  xcrun simctl spawn "$u" log config --mode "private_data:on" 2>&1 | head -2 >&2 || true
  xcrun simctl privacy "$u" grant location-always com.apple.Maps >/dev/null 2>&1 || true
  xcrun simctl location "$u" set "${PTS[0]}"     # the "boot point", as the harness does
  xcrun simctl launch "$u" com.apple.Maps >/dev/null; sleep 8
  echo "$u"
}

step() {  # method udid point
  case $1 in
    plainset) xcrun simctl location "$2" set "$3" ;;
    clearset) xcrun simctl location "$2" clear; xcrun simctl location "$2" set "$3" ;;
    kickset)  xcrun simctl spawn "$2" launchctl kickstart -k system/com.apple.locationd; sleep 3
              xcrun simctl location "$2" set "$3" ;;
  esac
}

report() {  # method udid start
  local log="$OUT/$1.log"
  xcrun simctl spawn "$2" log show --info --style compact --start "$3" \
    --predicate 'process == "locationd" AND (eventMessage CONTAINS "next location" OR eventMessage CONTAINS "@ClxSimulated")' \
    > "$log" 2>&1 || true
  # "next location" blobs and deltaDistance are blind (48133821126: set never logs a
  # blob, deltaDistance is 0.0 on every simulated fix). Only distinct ll counts.
  local fixes lls
  fixes=$(grep -c "@ClxSimulated" "$log")
  lls=$(grep "@ClxSimulated" "$log" | grep -o "ll, [^,]*, [^,]*" | sort -u | wc -l | tr -d ' ')
  echo "$1: fixes=$fixes  distinct ll=$lls" | tee -a "$OUT/SUMMARY.txt"
  grep "@ClxSimulated" "$log" | grep -o "ll, [^,]*, [^,]*" | uniq | head -8 | sed 's/^/    /' | tee -a "$OUT/SUMMARY.txt"
  xcrun simctl io "$2" screenshot "$OUT/$1-end.png" >/dev/null 2>&1 || true  # Maps puck, if ll stays redacted
  xcrun simctl shutdown "$2"; xcrun simctl delete "$2"
}

for m in plainset clearset kickset start; do
  u=$(fresh "$m" | tail -1); t0=$(date '+%Y-%m-%d %H:%M:%S')
  xcrun simctl io "$u" screenshot "$OUT/$m-start.png" >/dev/null 2>&1 || true
  if [ "$m" = start ]; then
    xcrun simctl location "$u" clear
    xcrun simctl location "$u" start --speed=40 "${PTS[@]:1}"; sleep 40
  else
    for p in "${PTS[@]:1}"; do step "$m" "$u" "$p"; sleep 5; done
  fi
  report "$m" "$u" "$t0"
done
echo "A method works if distinct ll > 1 and ll walks south-west. ll still <private>: compare *-start.png vs *-end.png." | tee -a "$OUT/SUMMARY.txt"
