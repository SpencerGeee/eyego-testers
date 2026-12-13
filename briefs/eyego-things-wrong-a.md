# Run: things-wrong-a. Offers and cancellations before boarding (part 1 of 2; part b covers 8-14)

Goal: every unhappy path leaves both phones in a correct, consistent, recoverable state. After each
scenario check BOTH phones: no ghost trip card, no stuck spinner, driver back in the dispatch pool,
rider can book again, history shows what really happened, money moved only if it should.
Do one quick normal booking first (sign in, go online, book, accept, complete) so you know the
happy path works on this build, then:

## Scenarios
1. **Rider cancels while searching** (before any driver accepts). Driver phone: the offer must disappear.
2. **Driver passes on the offer.** Rider: what happens (keeps searching? "no drivers"? stuck?).
3. **Driver lets the offer time out** (do nothing until the countdown ends). Then is the same
   rider's next request offered to this driver again? Report what you see.
4. **Rider cancels after accept, driver en route.** Reason picker, any cancellation fee shown and
   whether it is fair, driver phone told immediately, both screens back to home.
5. **Driver cancels after accept.** Reason picker; rider informed clearly; does the rider get
   re-dispatched or sent home? Driver back online?
6. **Rider no-show.** Driver arrives and waits; find the no-show/wait timer and use it. Rider phone:
   what is shown? Any fee?
7. **Wrong PIN, repeatedly.** The boarding PIN is opt-in: on the rider turn on Profile → Safety →
   "Verify my ride" FIRST, then book. The rider screen shows a 4-digit code; on the driver enter 3+
   wrong PINs: lockout? message? Then the right PIN: does it still work? Also try the rider's
   "Board this bus" with wrong 4-character codes (error shown? lockout after 5?).

Timing on this build: an offer stays on the driver for 4 minutes and a search lasts 20 minutes, so
a slow host still has time to Pass or let one lapse. Pass is two taps: tap Pass, then tap it again
IMMEDIATELY in the same turn (`tap X Y` twice, no screenshot between) or the confirm lapses.
Scenarios 4, 5 and 7 have never been reached in four runs: do them before retrying anything.

Use leftover budget to retry anything that left a phone in a weird state.
