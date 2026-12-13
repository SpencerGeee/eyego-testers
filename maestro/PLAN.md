# EyeGo scripted test plan (Maestro, Android emulators)

The same ground the AI-agent briefs covered (briefs/eyego-*.md), as flows that run in
seconds, cost no Claude usage and give the same answer every run. A suite is GREEN only
when every flow passes AND every end check holds on BOTH phones.

Rider = emulator-5554 (Accra Mall 5.6220,-0.1735). Driver = emulator-5556 (seeded,
240000001, white HiAce, Economy, 5.6150,-0.1650). OFFER_TTL 90 s.

## The "both phones" end check (after every scenario, `common/both-clean.yaml`)
- Rider: Home with "Where to", no trip card, no spinner; can open where-to again.
- Driver: Home, online, no trip/offer card; back in the dispatch pool (API: GET /driver/me).
- History shows what really happened (Completed / Cancelled / Expired, "Not charged" when unfulfilled).
- Money moved only when it should: rider fare == driver fare; driver net = fare - commission.

Shared checks use the API too (scripts/android/api.mjs): trip status, cancelledBy, fee,
ledger rows. The screen can lie; the server is the source of truth.

## Suites, in run order (advance only on a full green)

### 0. smoke  [DONE: sign-ins]
1. driver/signin: phone, on-screen OTP, terms "I agree", Home, go online.
2. rider/signup: phone, OTP, name, skip profile, intro, Home.

### 1. core-ride (one full ride, every screen on the way)
1. setup: driver Home before online (empty states, earnings card), go online.
2. where-to: search a street, a landmark, a misspelling, empty search (message, no crash); pick Osu.
3. choose-ride: every tier card has a price + ETA; Comfort/Premium not offered to an Economy van; fare breakdown opens.
4. request: Economy, cash. Rider "Finding your driver" + Cancel visible. Driver offer card: pickup, fare, countdown, Pass, swipe to accept.
5. accept + en route: driver accepts; rider sees driver name, plate, ETA; GPS drive (geo fix steps) moves the van on the rider map.
6. chat: rider sends 2 messages, driver replies; order and unread badge right on both.
7. arrive + board: "I'm at the pickup" only near the pickup; free-wait timer on both; board (no PIN).
8. in progress: drive to destination; rider live trip, ETA, SOS button.
9. complete + pay: driver completes; fare identical on both phones; receipt; rating both ways.
10. history: rider Activity + trip detail; driver Trips + detail; same numbers.
11. second ride + wallet: driver wallet top-up shows the new balance.
12. relaunch: both apps relaunched at Home: still signed in, driver still online.

### 2. things-wrong-a (offers and cancellations before boarding)
0. quick happy ride (core-ride 4-9 compressed).
1. rider cancels while searching: cancel dialog "free"; offer disappears from the driver; both clean.
2. driver passes: Pass twice; server logs a DECLINE (not a time-out); ride not re-offered to this driver; rider keeps searching or "no drivers"; not stuck.
3. offer times out: wait OFFER_TTL; same ride re-offered after the cooldown; after 3 lapses the driver is auto-paused with a banner and Resume.
4. rider cancels after accept: reason picker; fee shown (and fair per policy); driver told at once; both clean.
5. driver cancels after accept: reason picker; rider told clearly; rider re-dispatched or sent Home; driver back online.
6. rider no-show: driver arrives, waits out the timer, marks no-show; rider sees it; fee per policy.
7. wrong PIN: rider turns on Profile > Safety > Verify my ride; driver enters 3+ wrong PINs (lockout + message), then the right PIN works; rider "Board this bus" with wrong codes (error, lockout after 5).

### 3. things-wrong-b (mid-trip trouble, safety, reports, bad input)
8. rider cancels mid-trip ("End trip here"): fare for the distance done; both clean.
9. SOS: rider SOS (every option, add contact, I'm safe); driver NOT alarmed; driver SOS + I'm safe; rider not alarmed; both appear in Help.
10. report + dispute: rider fare dispute (status visible), driver report on passenger, lost item both directions.
11. app killed mid-trip: relaunch rider en route, then driver in trip: each comes back to the live trip.
12. offline: going offline mid-trip allowed with a clear dialog, trip continues; offline with an offer showing removes the offer.
13. bad input: destination = pickup (refused), "Lagos" (outside Ghana, refused), empty search, 200-char + emoji chat, emoji names, double-tap Request (one ride only), double-tap Accept, rapid back taps.
14. location jumps: teleport the driver far mid en-route (Kumasi) and the rider while searching; ETA/maps sane; mock-location flagged ONCE.

### 4. group (seats, group bookings, scheduled, reserved)
1. driver creates a trip (start/end/stops).
2. rider finds it (browse) and books 2 seats; seat count drops.
3. invite/join link: second rider joins from the link.
4. driver adds a walk-up passenger and boards everyone (party boarding).
5. join a moving bus: segment price lower than full route.
6. run the trip: pick-up/drop-off at each stop; rider sees progress.
7. seat edges: more seats than left (refused); cancel 1 of 2 seats (one seat freed).
8. scheduled ride for tomorrow 07:30: listed, editable, cancellable.
9. reserve: every option, confirm, find it again, cancel.
10. hold expiry: stop on payment; the hold lapses and the seats come back.

## After all suites are green: the AI agent explores (eyego-android.yml, agent: true)
The agent runs on the same emulators, only when every flow above passed in that run,
on Sonnet, with the turn cap. Its brief: use the apps like real riders and drivers in
Accra, try what the flows do not, and report only what the flows cannot see (copy,
confusing screens, layout, odd states). Not regression: that is this plan's job.
