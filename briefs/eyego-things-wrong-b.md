# Run: things-wrong-b. Mid-trip trouble, safety, reports and bad input (part 2 of 2; part a covers 1-7)

Goal: every unhappy path leaves both phones in a correct, consistent, recoverable state. After each
scenario check BOTH phones: no ghost trip card, no stuck spinner, driver back in the dispatch pool,
rider can book again, history shows what really happened, money moved only if it should.
Sign in on both phones and go online. Each mid-trip scenario needs a live trip: book, accept and
board (no PIN unless the scenario asks), then:

## Scenarios
8. **Rider cancels mid-trip** (after boarding) if the app allows it; otherwise note that it does not.
9. **SOS.** Rider SOS mid-trip: every option on the screen, emergency contacts flow (add a contact
   if asked), what the driver phone sees (should NOT alarm the driver in a way that endangers the
   rider). Driver-side safety/SOS screen too. Cancel the SOS: is it really cleared?
10. **Report and dispute.** After a completed trip: rider dispute (fare wrong), driver report on a
    passenger, lost item flow from both sides. Do they submit, and is there a visible status after?
11. **App killed mid-trip.** `relaunch` the rider app during en route, then the driver app during
    the trip. Each must come back to the live trip, not home, with the right state.
12. **Driver goes offline with an offer showing / mid-trip.** Is going offline blocked mid-trip?
13. **Bad input everywhere.** Destination = pickup, a destination outside Ghana (e.g. type "Lagos"),
    an empty search, a 200-character chat message, emoji in names and chat, double-tapping Request
    and Accept (duplicate trips?), rapid back taps during transitions.
14. **Location jumps.** Teleport the driver far away (5.6037,-0.1870 then 6.6885,-1.6244 Kumasi)
    mid en-route. Teleport the rider while searching. What do ETAs and maps show?

Timing on this build: an offer stays on the driver for 4 minutes and a search lasts 20 minutes, so
a slow host still has time to go offline with an offer showing. Scenarios 12 (offer showing), 13
and 14 were never finished: do them before retrying anything.

Use leftover budget to retry anything that left a phone in a weird state.
