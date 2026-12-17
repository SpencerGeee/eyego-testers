#!/usr/bin/env bash
# Two headless emulators on the Linux runner (KVM): rider = emulator-5554,
# driver = emulator-5556. Installs the apks from dl/ and sets each phone's GPS.
set -euo pipefail
# Any failure: show the emulator logs in the plain job log (results are encrypted).
# shellcheck disable=SC2154  # f is the loop variable inside the trap
trap 'echo "failed at line $LINENO"; for f in results/$RUN/*-emulator.log; do echo "== $f"; tail -25 "$f"; done' ERR
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules >/dev/null
sudo udevadm control --reload-rules && sudo udevadm trigger --name-match=kvm

IMG="system-images;android-34;google_apis;x86_64"
SDK=$ANDROID_HOME/cmdline-tools/latest/bin
echo "sdk image $(date +%T)"; # Retried: a corrupted download ends a run before it starts (50091007823).
for t in 1 2 3; do (yes 2>/dev/null || true) | "$SDK/sdkmanager" --install "$IMG" emulator platform-tools >/dev/null && break; [ $t = 3 ] && exit 1; sleep 10; done
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH"
echo "$ANDROID_HOME/emulator" >> "$GITHUB_PATH"; echo "$ANDROID_HOME/platform-tools" >> "$GITHUB_PATH"

echo "avds $(date +%T)"
# Runner sets its own AVD home; pin it so config.ini and the emulator agree (run 49150160999).
export ANDROID_AVD_HOME="$HOME/.android/avd"; mkdir -p "$ANDROID_AVD_HOME"; echo "ANDROID_AVD_HOME=$ANDROID_AVD_HOME" >> "$GITHUB_ENV"
for who in rider driver; do
  echo no | "$SDK/avdmanager" create avd -n "$who" -k "$IMG" -d pixel_5 --force >/dev/null
  printf 'hw.ramSize=2048\nhw.keyboard=no\n' >> "$ANDROID_AVD_HOME/$who.avd/config.ini"
done
mkdir -p "results/$RUN"; echo "starting emulators $(date +%T)"; ls -l /dev/kvm
# Rider on ANGLE: under swiftshader_indirect the whole rider emulator died right after
# "Request Economy" (the searching stage) in 5 of 6 core-ride runs, revived ones too.
nohup emulator -avd rider  -port 5554 -no-window -no-audio -no-boot-anim -no-snapshot -gpu "${RIDER_GPU:-swangle_indirect}" -camera-back none > "results/$RUN/rider-emulator.log" 2>&1 &
nohup emulator -avd driver -port 5556 -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect -camera-back none > "results/$RUN/driver-emulator.log" 2>&1 &

for s in emulator-5554 emulator-5556; do
  timeout 300 adb -s "$s" wait-for-device
  for _ in $(seq 1 150); do [ "$(adb -s "$s" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 2; done
  # Animations off: Maestro waits for a still screen, and they only cost time here.
  for k in window_animation_scale transition_animation_scale animator_duration_scale; do adb -s "$s" shell settings put global $k 0; done; adb -s "$s" shell settings put global hide_error_dialogs 1
  # App errors for the WHOLE run: Maestro clears the phone log at every step, so the
  # end-of-run dump only holds the last one (50058492957, 50118320860).
  n=rider; [ "$s" = emulator-5556 ] && n=driver
  nohup adb -s "$s" logcat -v time ReactNativeJS:W AndroidRuntime:E '*:S' > "results/$RUN/$n-js-errors.log" 2>/dev/null &
  echo "$s booted $(date +%T)"
done

echo "installing $(find dl -name '*.apk')"
adb -s emulator-5554 install -r -g "$(find dl -name 'eyego-rider-*.apk' | head -1)"
adb -s emulator-5556 install -r -g "$(find dl -name 'eyego-driver-*.apk' | head -1)"
# Accra: rider at Accra Mall, driver ~1.2 km away (same points as the iOS harness).
adb -s emulator-5554 emu geo fix -0.1735 5.6220
adb -s emulator-5556 emu geo fix -0.1650 5.6150
echo "both emulators ready $(date +%T)"
