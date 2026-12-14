#!/usr/bin/env bash
# Runs a suite: maestro/suites/<suite>.txt, one step per line:
#   rider|driver <flow.yaml>        Maestro flow on that phone
#   swipe rider|driver <label re> [secs]   drag a SwipeToConfirm by its label (scripts/android/swipe.mjs)
#   tap2 rider|driver <label re>    tap it twice, 1 s apart (Pass -> Sure?)
#   gps rider|driver <lat> <lng>    move that phone
#   db <check> [args]               server truth (scripts/android/db.sh)
#   sleep <secs>
# Steps run in order; a failed step fails the suite and STOPS it (later steps
# depend on the ride state). Debug output (screens + hierarchy) per flow.
set -uo pipefail
suite=${1:?suite}
out="results/$RUN"; mkdir -p "$out"
dev() { [ "$1" = driver ] && echo emulator-5556 || echo emulator-5554; }
n=0; fail=0
# Live GPS: a real phone keeps reporting; one fix at boot was missed by the app
# ("We don't have a pin for your pickup yet", core-ride 49155931174). Re-send each
# phone's current point every 3 s; `gps` steps just change the point.
echo "5.6220 -0.1735" > "$out/.gps-rider"; echo "5.6150 -0.1650" > "$out/.gps-driver"
( while :; do for w in rider driver; do read -r la ln < "$out/.gps-$w"; adb -s "$(dev $w)" emu geo fix "$ln" "$la" >/dev/null 2>&1 < /dev/null; done; sleep 3; done ) &
gps_pid=$!; trap 'kill $gps_pid 2>/dev/null' EXIT
while read -r -u 3 kind a rest; do   # fd 3: adb/maestro must not eat the suite from stdin
  [ -z "$kind" ] || [ "${kind:0:1}" = "#" ] && continue
  n=$((n + 1)); step="$(printf %02d $n)-$kind-$(basename "${a:-x}" .yaml)"
  case "$kind" in
    rider|driver)
      step="$(printf %02d $n)-$kind-$(basename "$a" .yaml)"
      maestro --device "$(dev "$kind")" test "maestro/$a" --debug-output "$out/$step" --format junit --output "$out/$step.xml" > "$out/$step.log" 2>&1
      ok=$? ;;
    swipe) # label may have spaces; a trailing number is the timeout
      secs=90; label=$rest; last=${rest##* }
      [[ "$last" =~ ^[0-9]+$ ]] && { secs=$last; label=${rest% *}; }
      node scripts/android/swipe.mjs "$(dev "$a")" "$label" "$secs" > "$out/$step.log" 2>&1; ok=$? ;;
    tap2) # tap2 rider|driver <label re>: two quick adb taps (arm + confirm controls)
      node scripts/android/swipe.mjs "$(dev "$a")" "$rest" 60 2 > "$out/$step.log" 2>&1; ok=$? ;;
    gps) echo "$rest" > "$out/.gps-$a"; echo "gps $a -> $rest" > "$out/$step.log"; ok=0 ;;
    db) bash scripts/android/db.sh "$a" $rest > "$out/$step.log" 2>&1; ok=$? ;;
    sleep) sleep "$a"; ok=0 ;;
    *) echo "unknown step kind: $kind" > "$out/$step.log"; ok=1 ;;
  esac
  if [ "$ok" = 0 ]; then echo "PASS $step $( [[ "$kind" =~ ^(swipe|tap2|db)$ ]] && tail -1 "$out/$step.log")"
  else echo "FAIL $step"; tail -15 "$out/$step.log"; fail=1; break; fi
done 3< "maestro/suites/$suite.txt"
# What each phone shows at the end: the map for writing the next flows.
for who in rider driver; do
  maestro --device "$(dev $who)" hierarchy > "$out/end-$who-hierarchy.json" 2>/dev/null || true
  adb -s "$(dev $who)" exec-out screencap -p > "$out/end-$who.png" || true
done
[ "$fail" = 0 ] && echo "SUITE $suite GREEN ($n steps)" || echo "SUITE $suite FAILED at step $n"
exit $fail
