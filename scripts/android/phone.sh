#!/usr/bin/env bash
# The agent's hands on the Android emulators (same verbs as scripts/eyego/phone.sh).
# Coordinates are POINTS = device pixels / 2 (screenshots are saved at half size, 540 wide).
#   phone.sh rider|driver screen NN        screenshot + element list -> results/$RUN/<phone>/NN.png
#   phone.sh rider|driver tap X Y | long-press X Y | swipe X1 Y1 X2 Y2 | scroll down|up
#   phone.sh rider|driver back | enter | home | open | relaunch
#   phone.sh rider|driver type "text"     (tap the field first)
#   phone.sh rider|driver gps LAT,LNG     teleport | drive LAT,LNG [m/s]  move smoothly
#   phone.sh rider|driver arm "Swipe to accept" [SECS]   background: drag that swipe control when it appears
set -uo pipefail
WHO=${1:?rider or driver}; shift
case "$WHO" in rider) DEV=emulator-5554; APP=com.eyego.rider ;; driver) DEV=emulator-5556; APP=com.eyego.driver ;; *) echo "first arg: rider or driver"; exit 2 ;; esac
R="results/$RUN"; mkdir -p "$R/$WHO"
a() { timeout 30 adb -s "$DEV" "$@"; }
px() { echo $(( $1 * 2 )); }
cmd=${1:-}; shift || true
case "$cmd" in
  screen)
    f="$R/$WHO/${1:?NN}.png"
    a exec-out screencap -p > "$f.full" && { convert "$f.full" -resize 50% "$f" 2>/dev/null || ffmpeg -loglevel error -y -i "$f.full" -vf scale=iw/2:-1 "$f" || mv "$f.full" "$f"; rm -f "$f.full"; }
    a shell pidof "$APP" >/dev/null || echo "WARNING: $APP is NOT running (crash?). Note it, then: phone.sh $WHO open"
    timeout 60 maestro --device "$DEV" hierarchy 2>/dev/null | node scripts/android/elements.mjs
    echo "screenshot: $f (540 wide; tap in these points)" ;;
  tap) a shell input tap "$(px "$1")" "$(px "$2")"; echo "tapped $1,$2" ;;
  long-press) a shell input swipe "$(px "$1")" "$(px "$2")" "$(px "$1")" "$(px "$2")" 1200; echo "long-pressed $1,$2" ;;
  swipe) a shell input swipe "$(px "$1")" "$(px "$2")" "$(px "$3")" "$(px "$4")" 400; echo "swiped" ;;
  scroll) [ "$1" = down ] && a shell input swipe 540 1700 540 700 400 || a shell input swipe 540 700 540 1700 400; echo "scrolled $1" ;;
  back) a shell input keyevent 4; echo back ;;
  enter) a shell input keyevent 66; echo enter ;;
  home) a shell input keyevent 3; echo home ;;
  type) a shell input text "$(printf '%s' "$1" | sed 's/ /%s/g; s/[()&<>|;*\\"'\''$`]/\\&/g')"; echo "typed" ;;
  open) a shell monkey -p "$APP" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 3; echo "opened $APP" ;;
  relaunch) a shell am force-stop "$APP"; a shell monkey -p "$APP" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 5; echo "relaunched $APP" ;;
  gps) pkill -f "drive.mjs $WHO" 2>/dev/null; echo "${1/,/ }" > "$R/.gps-$WHO"; echo "$(date +%T) gps $1" >> "$R/$WHO-gps.log"; echo "gps: $1" ;;
  drive) pkill -f "drive.mjs $WHO" 2>/dev/null
         nohup node scripts/android/drive.mjs "$WHO" "$R/.gps-$WHO" "$1" "${2:-12}" >> "$R/$WHO-gps.log" 2>&1 &
         echo "driving to $1 (background)" ;;
  arm) nohup node scripts/android/swipe.mjs "$DEV" "${1:?label}" "${2:-300}" >> "$R/$WHO-arm.txt" 2>&1 &
       echo "armed '$1' on $WHO for ${2:-300} s (log: $R/$WHO-arm.txt)" ;;
  *) echo "unknown command: $cmd"; exit 2 ;;
esac
