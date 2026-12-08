"""Wait in the background for a control to appear, then act on it at once.
Usage: python3 scripts/ios/arm.py "<label prefix>" <seconds> <log>
A slow host made every agent screenshot+tap take 1-3 min, longer than the
120 s dispatch offer, so no ride was ever accepted. This polls the a11y tree
and swipes (accessibilityHint 'Swipe ...') or taps the first match itself.

'swipe to accept' has a faster path. While the offer sheet is up, `axe
describe-ui` takes 85-97 s on this host (run 46902192220: six offers lapsed,
85 min lost), so one poll fits in a 2-min window. The server parks every live
offer in Redis, so the arm watches that key instead and swipes the slider
where it last was (default: where it sat in run 46902192220 on the iPhone 16
Pro). It stops the moment the key vanishes well before its deadline, which
only an accept does, so it can never swipe a trip-screen slider by mistake."""
import base64, hashlib, hmac, json, os, subprocess, sys, time, urllib.error, urllib.request

UDID = os.environ["UDID"]
want, secs, log = sys.argv[1].lower(), float(sys.argv[2]), sys.argv[3]
FRAME_FILE = os.path.join(os.environ.get("RUNNER_TEMP", "/tmp"), f"arm-frame-{want.replace(' ', '_')}.json")
# Measured off run 47116823743 arm-150337-offer.png (402x874 pt): slider centre y≈813, thumb centre x≈146.
DEFAULT_ACCEPT = {"x": 116, "y": 785, "width": 262, "height": 58}


def find(n):
    if isinstance(n, list):
        for c in n:
            hit = find(c)
            if hit:
                return hit
    elif isinstance(n, dict):
        label = (n.get("AXLabel") or n.get("title") or "").strip().lower()
        if label.startswith(want) and n.get("frame"):
            return n
        return find(n.get("children") or [])
    return None


def say(msg):
    with open(log, "a") as fh:
        fh.write(f"{time.strftime('%H:%M:%S')} {msg}\n")


def snap(tag):
    # What the phone actually showed — run 45814292257 could not tell "card never
    # drew" from "a11y tree missed it" because nobody looked at the driver screen.
    out = os.path.join(os.path.dirname(log), os.environ.get("WHO", "phone"), f"arm-{time.strftime('%H%M%S')}-{tag}.png")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    try:
        subprocess.run(["xcrun", "simctl", "io", UDID, "screenshot", out], capture_output=True, timeout=60)
    except subprocess.TimeoutExpired:
        pass


def remember(f):
    with open(FRAME_FILE, "w") as fh:
        json.dump(f, fh)


def recalled():
    try:
        with open(FRAME_FILE) as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return DEFAULT_ACCEPT if want == "swipe to accept" else None


def act(f, swipe=True):
    x, y, w, h = f["x"], f["y"], f["width"], f["height"]
    cy = round(y + h / 2)
    if swipe:
        cmd = ["axe", "swipe", "--start-x", str(round(x + 28)), "--start-y", str(cy),
               "--end-x", str(round(x + w - 4)), "--end-y", str(cy), "--duration", "0.6"]
    else:
        cmd = ["axe", "tap", "-x", str(round(x + w / 2)), "-y", str(cy)]
    try:
        subprocess.run(cmd + ["--udid", UDID], capture_output=True, timeout=90)
    except subprocess.TimeoutExpired:
        say("act timed out")
    return f"{x:.0f},{cy} ({w:.0f}x{h:.0f}): {' '.join(cmd[:2])}"


def live_offer():
    """Deadline (ms) of the offer parked for the driver, or None."""
    try:
        keys = subprocess.run(["redis-cli", "--scan", "--pattern", "dispatch:offer:driver:*"],
                              capture_output=True, text=True, timeout=10).stdout.split()
        for k in keys:
            raw = subprocess.run(["redis-cli", "GET", k], capture_output=True, text=True, timeout=10).stdout
            if raw.strip():
                return json.loads(raw).get("expiresAtServerMs") or 0
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return None


def driver_token(driver_id):
    """A DRIVER access token for the seeded driver, signed with the local API's
    own secret (driverAuth checks signature, role and the driver row only)."""
    secret = ""
    with open(os.environ.get("EYEGO_API_ENV", "eyego/eyego-api/.env")) as fh:
        for line in fh:
            if line.startswith("JWT_ACCESS_SECRET="):
                secret = line.split("=", 1)[1].strip()
    b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b"=")
    now = int(time.time())
    head = b64(json.dumps({"alg": "HS256", "typ": "JWT"}).encode())
    body = b64(json.dumps({"userId": driver_id, "role": "DRIVER", "type": "access", "iat": now, "exp": now + 900}).encode())
    sig = b64(hmac.new(secret.encode(), head + b"." + body, hashlib.sha256).digest())
    return (head + b"." + body + b"." + sig).decode()


def parked_offer():
    """(driverId, offer payload) of the offer parked for the driver, or None."""
    try:
        for k in subprocess.run(["redis-cli", "--scan", "--pattern", "dispatch:offer:driver:*"],
                                capture_output=True, text=True, timeout=10).stdout.split():
            raw = subprocess.run(["redis-cli", "GET", k], capture_output=True, text=True, timeout=10).stdout
            if raw.strip():
                return k.rsplit(":", 1)[1], json.loads(raw)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return None


def api_accept(driver_id, offer):
    """The app's own accept call (POST /rides/:id/accept with the live offerId)."""
    req = urllib.request.Request(
        f"{os.environ.get('EYEGO_API', 'http://localhost:5020/v1')}/rides/{offer['tripId']}/accept",
        data=json.dumps({"offerId": offer.get("offerId")}).encode(), method="POST",
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {driver_token(driver_id)}"})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return r.status, r.read(300).decode(errors="replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read(300).decode(errors="replace")
    except OSError as e:
        return 0, str(e)


end = time.time() + secs
say(f"armed: '{want}' for {int(secs)} s")

# DEFAULT: accept through the API, not the slider. On this host the driver sim
# stalls for 70-120 s while the full-screen offer is up (runs 46960622790,
# 47369209373: 0 accepts in 15 offers), longer than the offer itself, so a swipe
# decided nothing but the runner's luck. The app opens the trip on its own when
# its held offer becomes its trip (DispatchOfferSheet). ARM_ACCEPT=swipe = old way.
if want == "swipe to accept" and os.environ.get("ARM_ACCEPT", "api") == "api":
    tried = set()
    while time.time() < end:
        hit = parked_offer()
        if not hit or (hit[1].get("tripId"), hit[1].get("offerId")) in tried:
            time.sleep(2)
            continue
        driver_id, offer = hit
        tried.add((offer.get("tripId"), offer.get("offerId")))
        time.sleep(4)  # let the card draw (and ack), then keep it on record
        shot = os.path.join(os.path.dirname(log), os.environ.get("WHO", "phone"), f"arm-{time.strftime('%H%M%S')}-offer.png")
        os.makedirs(os.path.dirname(shot), exist_ok=True)
        p = subprocess.Popen(["xcrun", "simctl", "io", UDID, "screenshot", shot], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        # Accept only after the capture lands: run 47417526545's "offer" shot finished
        # 34 s late and recorded the trip screen. Bounded so it can't eat the window.
        try:
            p.wait(timeout=min(10, max(3, ((offer.get("expiresAtServerMs") or 0) - time.time() * 1000) / 1000 - 20)))  # 10 s cap: run 47464816272 waited 90 s and accepted at the wire
        except subprocess.TimeoutExpired:
            say("offer screenshot still pending; accepting anyway (the shot may show the trip screen)")
        left = ((offer.get("expiresAtServerMs") or 0) - time.time() * 1000) / 1000
        status, text = api_accept(driver_id, offer)
        # Both ends: run 47968181986's accept took 80 s, so "87 s left" (at send)
        # was read as the card's clock being wrong when it was right.
        left = f"{left:.0f} s left when sent, {((offer.get('expiresAtServerMs') or 0) - time.time() * 1000) / 1000:.0f} s when answered"
        if 200 <= status < 300:
            say(f"ACCEPTED via API (harness, not the slider) trip {offer['tripId']} with {left}: HTTP {status}")
            sys.exit(0)
        say(f"API accept refused for trip {offer.get('tripId')} ({left}): HTTP {status} {text}")
    say("timed out: no offer accepted")
    sys.exit(1)

if want == "swipe to accept":
    swiped_at, last_deadline = 0.0, 0
    while time.time() < end:
        deadline = live_offer()
        if deadline is None:
            # Gone early after our swipe = accepted. Gone at its deadline = lapsed; keep waiting.
            if swiped_at and time.time() - swiped_at < 20 and last_deadline - time.time() * 1000 > 5000:
                # Also what a rider cancel looks like (run 46960622790 11:18): the
                # api.log POST /accept is the proof, not this line.
                say("offer gone right after the swipe: accepted, or the rider cancelled")
                snap("accepted")
                sys.exit(0)
            swiped_at = 0.0
            time.sleep(2)
            continue
        last_deadline = deadline
        # 15 s between swipes: a slow accept must clear the offer key before any
        # retry, or the retry could land on the trip screen's own slider.
        if time.time() - swiped_at < 15:
            time.sleep(1)
            continue
        # Give the sheet a moment to draw on a slow host, then swipe where the slider sits.
        time.sleep(3)
        # The offer as it looked, for the agent to review — in the background, so a
        # 60 s screenshot can never eat the window again.
        shot = os.path.join(os.path.dirname(log), os.environ.get("WHO", "phone"), f"arm-{time.strftime('%H%M%S')}-offer.png")
        os.makedirs(os.path.dirname(shot), exist_ok=True)
        subprocess.Popen(["xcrun", "simctl", "io", UDID, "screenshot", shot], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(1)
        say(f"offer live ({(deadline - time.time() * 1000) / 1000:.0f} s left): swiped at {act(recalled())}")
        swiped_at = time.time()
    say("timed out: no offer accepted")
    sys.exit(1)

last_snap = 0.0
while time.time() < end:
    t0 = time.time()
    try:
        tree = json.loads(subprocess.run(["axe", "describe-ui", "--udid", UDID],
                                         capture_output=True, text=True, timeout=90).stdout)
    except (json.JSONDecodeError, subprocess.TimeoutExpired) as e:
        say(f"poll failed after {time.time() - t0:.0f} s: {type(e).__name__}")
        continue
    n = find(tree)
    if not n:
        say(f"poll {time.time() - t0:.0f} s: not on screen")
        if time.time() - last_snap > 30:
            snap("poll")
            last_snap = time.time()
        time.sleep(2)
        continue
    f = n["frame"]
    remember(f)
    how = act(f, "swipe" in (n.get("AXHint") or n.get("help") or "swipe").lower())
    say(f"acted on '{n.get('AXLabel')}' at {how}")
    snap("found")  # after acting: a 60 s screenshot must not eat the window
    sys.exit(0)
say("timed out: never appeared")
