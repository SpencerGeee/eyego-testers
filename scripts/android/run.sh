#!/usr/bin/env bash
# Runs a suite: maestro/suites/<suite>.txt, one step per line: "<rider|driver> <flow.yaml>".
# Steps run in order, each on its phone; a failed step fails the suite (rest still run,
# so one break does not hide the next). Debug output (screens + hierarchy) per step.
set -uo pipefail
suite=${1:?suite}
out="results/$RUN"; mkdir -p "$out"
fail=0; n=0
while read -r who flow; do
  [ -z "$who" ] || [ "${who:0:1}" = "#" ] && continue
  n=$((n + 1)); dev=emulator-5554; [ "$who" = driver ] && dev=emulator-5556
  step="$(printf %02d $n)-$who-$(basename "$flow" .yaml)"
  if maestro --device "$dev" test "maestro/$flow" --debug-output "$out/$step" --format junit --output "$out/$step.xml" > "$out/$step.log" 2>&1; then
    echo "PASS $step"
  else
    echo "FAIL $step (results/$RUN/$step.log)"; tail -15 "$out/$step.log"; fail=1
  fi
done < "maestro/suites/$suite.txt"
# What each phone shows at the end: the map for writing the next flows.
for who in rider driver; do
  dev=emulator-5554; [ "$who" = driver ] && dev=emulator-5556
  maestro --device "$dev" hierarchy > "$out/end-$who-hierarchy.json" 2>/dev/null || true
  adb -s "$dev" exec-out screencap -p > "$out/end-$who.png" || true
done
[ "$fail" = 0 ] && echo "SUITE $suite GREEN ($n steps)" || echo "SUITE $suite FAILED"
exit $fail
