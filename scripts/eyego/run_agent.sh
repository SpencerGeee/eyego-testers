#!/usr/bin/env bash
# Two simulators (rider + driver), both apps installed, one Claude agent.
# Needs: RUN, MODEL, EYEGO_TMP, apps unzipped in app/rider and app/driver, API up.
set -uo pipefail
mkdir -p "results/$RUN/rider" "results/$RUN/driver"
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
# Low render quality: two Metal map surfaces on a 3-core, 7 GB runner swapped
# 0.6-1.9 GB for the whole of run 48448317364 (load 350-430, 6 scenarios lost).
defaults write com.apple.iphonesimulator GraphicsQualityOverride -int 10

boot() {  # boot <who> <model> <lat,lng>
  local who=$1 udid prefs
  udid=$(python3 scripts/ios/create_sim.py "$2" 18 | grep '^UDID=' | cut -d= -f2)
  echo "$udid" > "$EYEGO_TMP/udid_$who"
  # Prefs go into the device's plists BEFORE its first boot: no second reboot
  # (each boot of a fresh sim costs minutes on the 3-core runner).
  prefs=~/Library/Developer/CoreSimulator/Devices/$udid/data/Library/Preferences
  mkdir -p "$prefs"
  d() { local f=$1; shift; [ "$f" = -g ] && f=.GlobalPreferences; defaults write "$prefs/$f" "$@"; }
  d -g AppleLanguages -array en-GH en; d -g AppleLocale -string en_GH
  d -g AppleKeyboards -array "en_US@sw=QWERTY;hw=US"
  for k in KeyboardAutocapitalization KeyboardAutocorrection KeyboardPrediction KeyboardCheckSpelling; do d com.apple.Preferences $k -bool NO; done
  for k in DidShowContinuousPathIntroduction KeyboardDidShowProductivityTutorial DidShowGestureKeyboardIntroduction; do
    d com.apple.Preferences $k -bool YES; d com.apple.keyboard.preferences $k -bool YES
  done
  # Optional Reduce Motion on the rider (REDUCE_MOTION_RIDER=1), e.g. to test the
  # reduced-motion paths. Off by default: the real app runs full motion.
  [ "$who" = rider ] && [ "${REDUCE_MOTION_RIDER:-0}" = 1 ] && d com.apple.Accessibility ReduceMotionEnabled -bool YES
  # Driver: ON by default. The offer card's per-frame SVG drains starved the app's
  # main thread, so every axe swipe/describe-ui on a live offer took 90 s+ and no
  # offer was ever accepted (run 46960622790). Under Reduce Motion they step once
  # a second (EyeGo stepped-drain fix). REDUCE_MOTION_DRIVER=0 to test full motion.
  [ "$who" = driver ] && [ "${REDUCE_MOTION_DRIVER:-1}" = 1 ] && d com.apple.Accessibility ReduceMotionEnabled -bool YES
  echo "$who: created $(date +%T)"
  xcrun simctl boot "$udid" && xcrun simctl bootstatus "$udid" -b >/dev/null
  # A fresh sim's Spotlight/Siri/analysis daemons crash-loop (TypeToSiriWidgetExtension,
  # searchd); every crash wakes ReportCrash + spindump: load average 800, a 19-min
  # launch (smoke 45154229227). None of them matter to the apps under test.
  local l
  for l in $(xcrun simctl spawn "$udid" launchctl list 2>/dev/null | awk '{print $3}' |
             grep -Ei 'searchd|spotlight|siri|assistant|suggest|duetexpert|photoanalysis|mediaanalysis|spindump|ReportCrash|knowledge|biome|intelligence'); do
    xcrun simctl spawn "$udid" launchctl bootout "system/$l" >/dev/null 2>&1 &   # background: each spawn costs seconds under load
  done
  echo "$who: booted $(date +%T), load $(sysctl -n vm.loadavg)"
  # Unsigned build (ad-hoc signing hung simctl launch in 3 of 4 runs): no Keychain
  # on the simulator, so SecureStore cannot persist a session across relaunches.
  xcrun simctl install "$udid" "$(find "app/$who" -maxdepth 2 -name '*.app' -type d | head -1)" || { echo "install $who failed"; exit 1; }
  echo "$who: installed $(date +%T)"
  # No log stream: --level debug meant two CPU-bound streams (100 MB each) on a
  # 3-core runner. JS crashes land in the stderr capture of every launch.
  bash scripts/eyego/phone.sh "$who" gps "$3"
  # Scripted: Maestro opens the app, after it has granted the permissions (opened
  # here first, the location prompt was already up: 50285882827).
  [ -n "${BOOT_ONLY:-}" ] && return
  bash scripts/eyego/phone.sh "$who" relaunch | tee -a "results/$RUN/launch.txt"
  echo "$who: launched $(date +%T)"
}
# Accra. Rider at Accra Mall, driver ~1.2 km away on the Spintex road side.
# Both at once: a fresh simulator takes ~8 min to boot twice on the runner.
sudo mdutil -a -i off >/dev/null 2>&1 || true   # host Spotlight indexing every new sim file
boot rider "iPhone SE (3rd generation)" 5.6220,-0.1735 & r=$!
# Driver on a 2x 6.1" phone: the 3x iPhone 16 Pro rendered ~2x the pixels of
# every frame and screenshot on a memory-starved runner (run 48448317364).
# DRIVER_DEVICE="iPhone 16 Pro" to test the big 3x layout.
boot driver "${DRIVER_DEVICE:-iPhone 11}" 5.6150,-0.1650 & d=$!
wait "$r" "$d"
echo "both phones up at $(date +%T)"; sysctl -n vm.swapusage; memory_pressure | tail -1
# eyego-ios.yml: scripted flows, no agent.
[ -n "${BOOT_ONLY:-}" ] && exit 0
sleep 10
for w in rider driver; do bash scripts/eyego/phone.sh $w screen 00 >/dev/null 2>&1 || true; done  # size memos

collect_crashes() {
  # Driver CoreLocation, read ONCE after the run: a live --level debug stream with
  # eventMessage CONTAINS starved the runner (run 47910801911 timed out, lost all
  # results). Tells app bug (fixes reach the app, JS drops them) from simulator
  # feed (no fixes after drive).
  # Only the 20 min after the first `drive`: `--last 4h` never finished on the
  # loaded runner (run 47968181986, collect killed at 8 min, no log at all).
  local t0
  t0=$(awk '$2 == "drive" {print $1; exit}' "results/$RUN/driver-gps.log" 2>/dev/null)
  if [ -n "$t0" ]; then
    xcrun simctl spawn "$(cat "$EYEGO_TMP/udid_driver")" log show --info --style compact \
      --start "$(date +%F) $t0" --end "$(date -j -v+20M -f '%Y-%m-%d %H:%M:%S' "$(date +%F) $t0" '+%Y-%m-%d %H:%M:%S')" \
      --predicate '(process == "EyeGoDriver" AND (subsystem CONTAINS[c] "locat" OR category CONTAINS[c] "locat" OR eventMessage CONTAINS[c] "locat")) OR process == "locationd"' \
      2>&1 | tail -n 50000 > "results/$RUN/driver-corelocation.log" || true
  fi
  mkdir -p "results/$RUN/crashes"
  find ~/Library/Logs/DiagnosticReports -name '*.ips' -newer "$EYEGO_TMP/udid_rider" -exec cp {} "results/$RUN/crashes/" \; 2>/dev/null
  echo "crash reports: $(ls "results/$RUN/crashes" | wc -l)"
}

# smoke: launch both apps, look, collect logs. No agent, no Claude usage.
if [ "$RUN" = smoke ]; then
  sleep 50
  # Rider: page through the onboarding by hand, then check it is still alive.
  for _ in 1 2 3 4 5; do bash scripts/eyego/phone.sh rider swipe 330 330 40 330 >/dev/null 2>&1; sleep 3; done
  for w in rider driver; do
    xcrun simctl spawn "$(cat "$EYEGO_TMP/udid_$w")" launchctl list | grep -q "com.eyego.$w" \
      && echo "$w: alive after ~70 s" | tee -a "results/$RUN/launch.txt" \
      || echo "$w: DEAD after ~70 s" | tee -a "results/$RUN/launch.txt"
    bash scripts/eyego/phone.sh $w screen 01 >/dev/null 2>&1 || echo "screen $w 01 failed"
    bash scripts/eyego/phone.sh $w relaunch | tee -a "results/$RUN/launch.txt"; sleep 15
    bash scripts/eyego/phone.sh $w screen 02 >/dev/null 2>&1 || echo "screen $w 02 failed"
  done
  # Speed bench: core-ride saw 2-20 min per agent screenshot. Time each tool piece.
  t() { local s; s=$(date +%s); "$@" >/dev/null 2>&1; echo "$(( $(date +%s) - s ))s"; }
  bench() {
    for w in rider driver; do
      u=$(cat "$EYEGO_TMP/udid_$w")
      echo "$1 $w: screen $(t bash scripts/eyego/phone.sh $w screen 90) | shot $(t xcrun simctl io "$u" screenshot /tmp/b.png) | describe $(t axe describe-ui --udid "$u") | tap $(t axe tap -x 5 -y 5 --udid "$u") | launchctl $(t xcrun simctl spawn "$u" launchctl list)"
    done
    uptime; top -l 2 -n 6 -o cpu -stats command,cpu,mem | tail -7
  }
  bench "first" | tee -a "results/$RUN/launch.txt"
  sleep 60
  bench "after-60s" | tee -a "results/$RUN/launch.txt"
  collect_crashes; exit 0
fi

# Runner health every 5 min: run 45194827633 went from ~10 s to 50-120 s per phone
# command after ~1 h, with nothing on record to say why.
( while :; do
    { date +%T; sysctl -n vm.loadavg vm.swapusage; memory_pressure | tail -1
      top -l 1 -n 8 -o mem -stats command,cpu,mem | tail -9
      # Run 48800193401: load 400-900 all run, every %CPU above read 0 (one top
      # sample has no CPU). Second sample = real CPU; R-state count = who queues.
      top -l 2 -n 10 -o cpu -stats command,cpu,th | tail -11
      echo "procs $(ps -A | wc -l) | runnable by command:"; ps -Ao state=,comm= | awk '$1 ~ /^R/ {sub(/.*\//,"",$2); c[$2]++} END {for (k in c) print c[k], k}' | sort -rn | head -8
      echo; } >> "results/$RUN/load.txt" 2>&1
    sleep 300
  done ) &
# The agent stops on its own at AGENT_MIN, so collect_crashes still runs with the
# sims up (run 47968181986: the step cap killed it, no CoreLocation log). A stream
# quiet for 30 min is a stuck agent (that run: silent 03:08 -> 05:20, steps 9-12
# never done): kill it and start a fresh one that resumes from progress.md.
# stream-json, so the transcript survives a kill (json was written only at exit).
# Token guard: an agent on an overloaded host burns the user's Claude usage at
# 2-30 min per action and still ends partial (run 48800193401: load 400-900, ~46%
# of a week's usage). Gate on what the agent feels: one driver screenshot + element
# list. vm.loadavg on these VMs is junk (run 49139127693: "5-min" load 983 -> <150 in
# 60 s). Up to 20 min for it to get under GATE_SECS; if never, no agent, no Claude
# usage. GATE_SECS=0 turns it off.
gate=${GATE_SECS:-45}
if [ "$gate" -gt 0 ]; then
  for _ in $(seq 1 20); do
    s=$(date +%s); bash scripts/eyego/phone.sh driver screen 00 >/dev/null 2>&1; took=$(( $(date +%s) - s ))
    [ "$took" -lt "$gate" ] && break
    echo "$(date +%T) screenshot ${took}s >= ${gate}s, waiting" | tee -a "results/$RUN/launch.txt"; sleep 30
  done
  echo "gate: screenshot ${took}s, load $(sysctl -n vm.loadavg)" | tee -a "results/$RUN/launch.txt"
  if [ "$took" -ge "$gate" ]; then
    echo "HOST TOO SLOW: screenshot ${took}s >= ${gate}s after 20 tries. Agent NOT started (no Claude usage). Re-run the job." | tee -a "results/$RUN/launch.txt"
    collect_crashes; exit 1
  fi
fi
deadline=$(( $(date +%s) + ${AGENT_MIN:-255} * 60 ))
out="results/$RUN/agent-output.json"
prompt="Read briefs/eyego-common.md, then briefs/eyego-$RUN.md, and do the whole mission. RUN=$RUN. Both simulators are booted and both apps are open. Use only scripts/eyego/phone.sh. RUN is already exported and results/$RUN exists: run every phone command exactly as 'bash scripts/eyego/phone.sh rider|driver ...', one per Bash call, with no env prefix (no RUN=...), no cd, no mkdir, no && or ; chaining, or the shell refuses it (run 49139127693 gave up after 3 refusals)."
for attempt in 1 2 3; do
  echo "agent attempt $attempt at $(date +%T)" | tee -a "$out"
  claude -p "$prompt" --model "${MODEL:-opus}" --max-turns "${MAX_TURNS:-700}" --output-format stream-json --verbose \
    --allowedTools "Bash(bash scripts/eyego/phone.sh:*),Bash(sleep:*),Bash(ls:*),Bash(cat:*),Read,Write,Edit" \
    < /dev/null >> "$out" 2>> "results/$RUN/agent-errors.txt" &
  pid=$! why=""
  while kill -0 "$pid" 2>/dev/null; do
    sleep 60
    now=$(date +%s)
    if [ "$now" -ge "$deadline" ]; then why=deadline
    elif [ $(( now - $(stat -f %m "$out") )) -gt 1800 ]; then why="no output for 30 min"; fi
    [ -n "$why" ] && { echo "watchdog: stopping agent ($why) at $(date +%T)" | tee -a "$out"; pkill -P "$pid"; kill "$pid"; break; }
  done
  wait "$pid"; echo "Agent attempt $attempt ended (exit $?${why:+, $why}): $(ls results/$RUN/rider | wc -l) rider + $(ls results/$RUN/driver | wc -l) driver files"
  # Resume only a stuck agent with time left; one that finished on its own is done.
  [ "$why" = "no output for 30 min" ] && [ $(( deadline - $(date +%s) )) -gt 1200 ] || break
  prompt="Read briefs/eyego-common.md, then briefs/eyego-$RUN.md. RUN=$RUN. A previous agent did part of this mission and got stuck. Read results/$RUN/progress.md and results/$RUN/findings.json first: do NOT redo [x] scenarios, carry on from the first [~] or [ ] one. Keep every existing finding (append, next id) and keep screenshot numbers above the highest already in results/$RUN/rider and results/$RUN/driver. Both apps may be in any state: look first. Use only scripts/eyego/phone.sh."
done
collect_crashes
# Free the runner for encrypt/upload: booted sims kept even post-checkout at 9 min.
xcrun simctl shutdown all 2>/dev/null || true
