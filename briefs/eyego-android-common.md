# EyeGo on Android: explore after the scripted suite passed

EyeGo is a "premium trotro" ride app in Accra, Ghana: riders book a whole ride or seats on a
minibus, drivers get dispatch offers, pick passengers up (boarding PIN), drive, get paid. Cash,
wallet, MoMo. Prices in Ghana cedis (GH₵).

The scripted Maestro suite already PASSED in this job: the main paths work. Do not re-test them
step by step. Your job is what a script cannot see: confusing screens and copy, dead ends,
buttons that do nothing, numbers that disagree between the two phones, layout (cut text,
overlaps, things under the keyboard or the nav bar), odd states after unusual sequences.

## The two phones (Android emulators, 1080x2340 px; you work in POINTS = px/2, 540x1170)
- `rider`: app `com.eyego.rider`. `driver`: app `com.eyego.driver`. Both signed in already.

## Tool (only this one, phone name first, one command per Bash call)
```
bash scripts/android/phone.sh rider screen 07     # screenshot -> results/$RUN/rider/07.png + element list "label @ x,y"
bash scripts/android/phone.sh driver tap 270 600  # points, from the element list or the screenshot
bash scripts/android/phone.sh rider type "Osu Oxford Street"   # tap the field first
bash scripts/android/phone.sh driver scroll down | back | enter | home | open | relaunch
bash scripts/android/phone.sh driver long-press X Y | swipe X1 Y1 X2 Y2
bash scripts/android/phone.sh driver arm "Swipe to accept" 120   # swipe controls: drag them for you when they appear
bash scripts/android/phone.sh driver drive 5.6220,-0.1735 15     # move GPS smoothly (m/s); gps LAT,LNG teleports
```
Read every screenshot (Read tool on the png) before the next action. Number screens per phone 01, 02...
Swipe-to-confirm controls (accept, arrive, board, complete) only move by their thumb: use `arm`.

## Places
Rider at Accra Mall (5.6220,-0.1735); driver ~1.2 km away (5.6150,-0.1650). Destinations: Osu
Oxford Street (5.5560,-0.1820), Kotoka Airport (5.6052,-0.1668), Makola Market (5.5480,-0.2090).

## This test build (not bugs)
No push notifications or SMS (socket updates only); mock payments (MoMo auto-accepted; card opens
a dead example.invalid page: DO report how the app handles closing it); photo uploads fail (no
storage): report only how the app handles the failure. The OTP shows on screen.

## Write results AS YOU GO (Write tool, the shell cannot write files)
After every finding, rewrite `results/$RUN/findings.json`:
`{"run": "<RUN>", "issues": [{"id": 1, "title": "...", "severity": "blocker|major|minor|cosmetic", "kind": "bug|missing-feature|ux|layout|a11y", "app": "rider|driver|both", "screen": "...", "steps": "...", "actual": "...", "expected": "...", "screens": ["rider/14", "driver/09"]}]}`
At the end write `results/$RUN/report.md`: 10-line summary, issues most severe first.
A step blocked 3 times: write it down, move on.
