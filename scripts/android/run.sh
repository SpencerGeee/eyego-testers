#!/usr/bin/env bash
# Both platforms: PLATFORM=ios runs the same suites on two simulators (eyego-ios.yml).
# Runs a suite: maestro/suites/<suite>.txt, one step per line:
#   rider|driver <flow.yaml>        Maestro flow on that phone
#   swipe rider|driver <label re> [secs]   drag a SwipeToConfirm by its label (scripts/android/swipe.mjs)
#   swipe? ...                      same, but fine if it never shows (e.g. the app auto-arrived)
#   tap2 rider|driver <label re>    tap it twice, 2 s apart (Pass -> Sure?)
#   gps rider|driver <lat> <lng>    move that phone
#   db <check> [args]               server truth (scripts/android/db.sh)
#   pin                             read the latest booking's ride code; flows get ${PIN} and a wrong ${BADPIN}
#   sleep <secs>
# Steps run in order; a failed step fails the suite and STOPS it (later steps
# depend on the ride state). Debug output (screens + hierarchy) per flow.
set -uo pipefail
suite=${1:?suite}
out="results/$RUN"; mkdir -p "$out"
ios() { [ "${PLATFORM:-android}" = ios ]; }
dev() { if ios; then cat "$EYEGO_TMP/udid_$1"; elif [ "$1" = driver ]; then echo emulator-5556; else echo emulator-5554; fi; }
flows=maestro
if ios; then
  # A fresh simulator is already clean, and clearState reinstalls the app there.
  flows="$EYEGO_TMP/maestro"; rm -rf "$flows"; cp -R maestro "$flows"
  # hideKeyboard swipes mid-screen there and can move a sheet: use the Done bar.
  # Opening a link asks "Open in EyeGo?" first.
  perl -pi -e 's/clearState: true, //; s/^(\s*)- hideKeyboard\s*$/$1- tapOn: { text: "Done", optional: true }\n/; s/^(- openLink:.*)$/$1\n- tapOn: { text: "Open", optional: true }/' "$flows"/*/*.yaml
fi
n=0; fail=0; PIN=""; BADPIN=""
# Live GPS: a real phone keeps reporting; one fix at boot was missed by the app
# ("We don't have a pin for your pickup yet", core-ride 49155931174). Re-send each
# phone's current point every 3 s; `gps` steps just change the point.
echo "5.6220 -0.1735" > "$out/.gps-rider"; echo "5.6150 -0.1650" > "$out/.gps-driver"
ios || ( while :; do for w in rider driver; do read -r la ln < "$out/.gps-$w"; adb -s "$(dev $w)" emu geo fix "$ln" "$la" >/dev/null 2>&1 < /dev/null; done; sleep 3; done ) &
ios || { gps_pid=$!; trap 'kill $gps_pid 2>/dev/null' EXIT; }
# An emulator process can die mid-run with nothing in its log (core-ride 49329173653,
# 49406847682, 49410279622; never on things-wrong-a). Userdata survives a cold boot, so
# boot it again (installed + signed in) and retry that step once.
revive() {
  ios && return 1
  local who=$1 s; s=$(dev "$1")
  timeout 10 adb -s "$s" get-state >/dev/null 2>&1 && return 1
  echo "REVIVE $who ($s gone) $(date +%T)"
  nohup emulator -avd "$who" -port "${s#emulator-}" -no-window -no-audio -no-boot-anim -no-snapshot -gpu "$( [ "$who" = rider ] && echo "${RIDER_GPU:-swangle_indirect}" || echo swiftshader_indirect)" -camera-back none >> "$out/$who-emulator.log" 2>&1 < /dev/null &
  timeout 300 adb -s "$s" wait-for-device
  for _ in $(seq 1 150); do [ "$(adb -s "$s" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 2; done
  for k in window_animation_scale transition_animation_scale animator_duration_scale; do adb -s "$s" shell settings put global $k 0; done; adb -s "$s" shell settings put global hide_error_dialogs 1
  echo "revived $who $(date +%T)"; return 0
}
run_step() {
  case "$kind" in
    rider|driver)
      maestro --device "$(dev "$kind")" test -e PIN="$PIN" -e BADPIN="$BADPIN" "$flows/$a" --debug-output "$out/$step" --format junit --output "$out/$step.xml" > "$out/$step.log" 2>&1 ;;
    swipe|swipe\?) # label may have spaces; a trailing number is the timeout. swipe? = only if it shows up
      local secs=90 label=$rest last=${rest##* }
      [[ "$last" =~ ^[0-9]+$ ]] && { secs=$last; label=${rest% *}; }
      APP_ID="com.eyego.$a" node scripts/android/swipe.mjs "$(dev "$a")" "$label" "$secs" > "$out/$step.log" 2>&1 || [ "$kind" = "swipe?" ] ;;
    tap2) # tap2 rider|driver <label re>: two adb taps 2 s apart (arm + confirm controls)
      APP_ID="com.eyego.$a" SHOT="$out/$step" node scripts/android/swipe.mjs "$(dev "$a")" "$rest" 60 2 > "$out/$step.log" 2>&1 ;;
    gps)
      if ios; then bash scripts/eyego/phone.sh "$a" gps "${rest/ /,}" > "$out/$step.log" 2>&1; return; fi
      echo "$rest" > "$out/.gps-$a"; echo "gps $a -> $rest" > "$out/$step.log" ;;
    db) bash scripts/android/db.sh "$a" $rest > "$out/$step.log" 2>&1 ;;
    pin)
      PIN=$(psql "$DATABASE_URL" -Atc "select \"boardingPin\" from \"Booking\" order by \"createdAt\" desc limit 1")
      [[ "$PIN" =~ ^[0-9]{4}$ ]] || { echo "latest booking has no ride code ('$PIN')" > "$out/$step.log"; return 1; }
      BADPIN=$(printf %04d $(( (10#$PIN + 1) % 10000 ))); echo "pin $PIN, wrong $BADPIN" > "$out/$step.log" ;;
    sleep) sleep "$a" ;;
    *) echo "unknown step kind: $kind" > "$out/$step.log"; return 1 ;;
  esac
}
while read -r -u 3 kind a rest; do   # fd 3: adb/maestro must not eat the suite from stdin
  [ -z "$kind" ] || [ "${kind:0:1}" = "#" ] && continue
  n=$((n + 1)); step="$(printf %02d $n)-${kind/\?/-opt}-$(basename "${a:-x}" .yaml)"   # no "?" in file names
  run_step; ok=$?
  if [ "$ok" != 0 ]; then
    revived=0; for w in rider driver; do revive $w && revived=1; done
    [ "$revived" = 1 ] && { mv "$out/$step.log" "$out/$step.before-revive.log" 2>/dev/null; run_step; ok=$?; }
  fi
  if [ "$ok" = 0 ]; then echo "PASS $step $( [[ "$kind" =~ ^(swipe|swipe\?|tap2|db)$ ]] && tail -2 "$out/$step.log" | tr "\n" " ")"
  else echo "FAIL $step"; tail -15 "$out/$step.log"; fail=1; break; fi
done 3< "maestro/suites/$suite.txt"
# What each phone shows at the end: the map for writing the next flows.
for who in rider driver; do
  maestro --device "$(dev $who)" hierarchy > "$out/end-$who-hierarchy.json" 2>/dev/null || true
  if ios; then xcrun simctl io "$(dev $who)" screenshot "$out/end-$who.png" >/dev/null 2>&1 || true
  else adb -s "$(dev $who)" exec-out screencap -p > "$out/end-$who.png" || true; fi
done
[ "$fail" = 0 ] && echo "SUITE $suite GREEN ($n steps)" || echo "SUITE $suite FAILED at step $n"
exit $fail
