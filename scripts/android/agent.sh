#!/usr/bin/env bash
# After a GREEN scripted suite: one Claude agent explores both emulators (Sonnet,
# turn cap, wall-clock cap). Regression is the flows' job; this looks for what they can't see.
set -uo pipefail
R="results/$RUN"; mkdir -p "$R/rider" "$R/driver"
dev() { [ "$1" = driver ] && echo emulator-5556 || echo emulator-5554; }
# GPS keeper, as in run.sh: phone.sh gps/drive only change the point in these files.
for w in rider driver; do [ -s "$R/.gps-$w" ] || echo "5.6220 -0.1735" > "$R/.gps-$w"; done
( while :; do for w in rider driver; do read -r la ln < "$R/.gps-$w"; adb -s "$(dev $w)" emu geo fix "$ln" "$la" >/dev/null 2>&1 < /dev/null; done; sleep 3; done ) &
keeper=$!; trap 'kill $keeper 2>/dev/null; pkill -f drive.mjs; pkill -f swipe.mjs' EXIT
prompt="Read briefs/eyego-android-common.md, then briefs/eyego-android-explore.md, and do the whole mission. RUN=$RUN. Both emulators are booted, both apps signed in. Use only scripts/android/phone.sh, exactly as 'bash scripts/android/phone.sh rider|driver ...', one per Bash call, no env prefix, no cd, no && or ; chaining."
timeout "$(( ${AGENT_MIN:-90} * 60 ))" claude -p "$prompt" --model "${MODEL:-sonnet}" --max-turns "${MAX_TURNS:-200}" \
  --output-format stream-json --verbose \
  --allowedTools "Bash(bash scripts/android/phone.sh:*),Bash(sleep:*),Read,Write,Edit" \
  < /dev/null > "$R/agent-output.json" 2> "$R/agent-errors.txt"
echo "agent exit $?: $(ls "$R/rider" | wc -l) rider + $(ls "$R/driver" | wc -l) driver screens; findings: $(grep -o '"id"' "$R/findings.json" 2>/dev/null | wc -l)"
