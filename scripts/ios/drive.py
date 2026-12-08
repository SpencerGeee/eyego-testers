"""Move a simulator's GPS from A to B at road speed: one `simctl location set` every 2 s.

`simctl location start` (route playback) reached the driver app as one fix per
process in every EyeGo run; a plain `set` is delivered as a real position change.
Usage: drive.py UDID FROM_LAT,LNG TO_LAT,LNG SPEED_MPS
"""
import math, subprocess, sys, time

udid, a, b, speed = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
(la1, lo1), (la2, lo2) = (map(float, p.split(",")) for p in (a, b))
dist = 6371000 * math.hypot(math.radians(la2 - la1), math.radians(lo2 - lo1) * math.cos(math.radians(la1)))
steps = max(1, round(dist / speed / 2))
for i in range(1, steps + 1):
    t = i / steps
    here = f"{la1 + (la2 - la1) * t:.6f},{lo1 + (lo2 - lo1) * t:.6f}"
    # clear first: each bare set APPENDS to locationd's simulation list and replays
    # its first entry, so every fix stayed at the boot point (run 48041360857
    # driver-corelocation.log: 181 sets, 181 byte-identical "next location").
    subprocess.run(["xcrun", "simctl", "location", udid, "clear"], check=False)
    rc = subprocess.run(["xcrun", "simctl", "location", udid, "set", here], check=False).returncode
    # Ground truth for the server's [loc] lines: when the sim really got each step.
    print(time.strftime("%H:%M:%S"), "drive", here, f"rc={rc}", flush=True)
    time.sleep(2)
