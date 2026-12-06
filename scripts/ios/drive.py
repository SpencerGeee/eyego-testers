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
    subprocess.run(["xcrun", "simctl", "location", udid, "set", f"{la1 + (la2 - la1) * t:.6f},{lo1 + (lo2 - lo1) * t:.6f}"], check=False)
    time.sleep(2)
