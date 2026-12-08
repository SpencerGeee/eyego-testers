#!/bin/bash
# Which way of moving a simulator's GPS actually reaches a CLLocationManager delegate?
# Every EyeGo run froze the driver's watch frames at the first simulated point while
# getLastKnownPositionAsync was real (48077077300). locationd's own log redacts ll
# (48133821126, 48147678625), so a tiny app (gpsprobe/) prints public coords instead.
# One fresh sim per method, no EyeGo app, no agent.
set -u
OUT=${1:-results/gps-probe}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
HERE=$(cd "$(dirname "$0")" && pwd)
PTS=("5.6150,-0.1650" "5.6120,-0.1680" "5.6090,-0.1710" "5.6060,-0.1740" "5.6030,-0.1770" "5.6000,-0.1800")
BID=com.eyego.gpsprobe

APP="$OUT/GPSProbe.app"; mkdir -p "$APP"; cp "$HERE/gpsprobe/Info.plist" "$APP/"
xcrun -sdk iphonesimulator swiftc -target "$(uname -m)-apple-ios17.0-simulator" \
  "$HERE/gpsprobe/main.swift" -o "$APP/GPSProbe" || { echo "probe app failed to build" | tee "$OUT/SUMMARY.txt"; exit 1; }

fresh() {  # -> UDID of a booted sim with the probe app running, boot point set
  local u; u=$(xcrun simctl create "probe-$1" "iPhone 16 Pro")
  xcrun simctl boot "$u"; xcrun simctl bootstatus "$u" -b >/dev/null
  xcrun simctl install "$u" "$APP"
  xcrun simctl privacy "$u" grant location-always "$BID" >/dev/null 2>&1 || true
  xcrun simctl location "$u" set "${PTS[0]}"     # the "boot point", as the harness does
  xcrun simctl launch --stdout="$OUT/$1.out" --stderr="$OUT/$1.err" "$u" "$BID" >/dev/null; sleep 10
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
  grep "GPSPROBE" "$OUT/$1.out" > "$log" 2>/dev/null           # print() lines, in order
  [ -s "$log" ] || grep "GPSPROBE" "$OUT/$1.err" > "$log" 2>/dev/null   # NSLog to stderr
  [ -s "$log" ] || xcrun simctl spawn "$2" log show --style compact --start "$3" \
    --predicate 'process == "GPSProbe" AND eventMessage CONTAINS "GPSPROBE"' > "$log" 2>&1
  local d c
  d=$(grep -o "delegate#[0-9]* [-0-9.]*,[-0-9.]*" "$log" | awk '{print $2}' | sort -u | wc -l | tr -d ' ')
  c=$(grep -o "cached [-0-9.]*,[-0-9.]*" "$log" | awk '{print $2}' | sort -u | wc -l | tr -d ' ')
  echo "$1: delegate fixes=$(grep -c 'delegate#' "$log") distinct=$d | cached distinct=$c | auth: $(grep -o 'auth [0-9]' "$log" | tail -1) errors=$(grep -c 'GPSPROBE error' "$log")" | tee -a "$OUT/SUMMARY.txt"
  echo "  delegate sequence:" | tee -a "$OUT/SUMMARY.txt"
  grep -o "delegate#[0-9]* [-0-9.]*,[-0-9.]*\|restart" "$log" | awk '{print $NF}' | uniq -c | head -20 | sed 's/^/   /' | tee -a "$OUT/SUMMARY.txt"
  echo "  cached sequence:" | tee -a "$OUT/SUMMARY.txt"
  grep -o "cached [-0-9.]*,[-0-9.]*" "$log" | awk '{print $2}' | uniq -c | head -10 | sed 's/^/   /' | tee -a "$OUT/SUMMARY.txt"
  xcrun simctl shutdown "$2"; xcrun simctl delete "$2"
}

for m in plainset clearset kickset start; do
  u=$(fresh "$m" | tail -1); t0=$(date '+%Y-%m-%d %H:%M:%S')
  if [ "$m" = start ]; then
    xcrun simctl location "$u" clear
    xcrun simctl location "$u" start --speed=40 "${PTS[@]:1}"; sleep 60
  else
    for p in "${PTS[@]:1}"; do step "$m" "$u" "$p"; sleep 12; done
  fi
  report "$m" "$u" "$t0"
done
echo "A method works if delegate coords walk 5.615,-0.165 -> 5.600,-0.180. Delegate stuck but cached moving = replay in the delegate path (EyeGo's symptom)." | tee -a "$OUT/SUMMARY.txt"
