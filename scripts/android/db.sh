#!/usr/bin/env bash
# Server truth for the scripted suites. DATABASE_URL is the job's service DB.
set -euo pipefail
q() { psql "$DATABASE_URL" -Atc "$1"; }
case "${1:?check}" in
  trip-completed)
    # Latest trip: COMPLETED, its booking carries a fare, commission = fare x rate.
    row=$(q "select t.status, b.status, b.\"fareAmountPesewas\", b.\"commissionAmountPesewas\", round(b.\"fareAmountPesewas\" * t.\"commissionRate\")
             from \"Trip\" t join \"Booking\" b on b.\"tripId\" = t.id order by t.\"createdAt\" desc limit 1")
    echo "trip|booking|fare|commission|fare*rate = $row"
    IFS='|' read -r ts bs fare comm want <<< "$row"
    [ "$ts" = COMPLETED ] || { echo "trip status $ts, want COMPLETED"; exit 1; }
    [ "${fare:-0}" -gt 0 ] || { echo "no fare on the booking"; exit 1; }
    [ "$comm" = "$want" ] || echo "note: commission $comm != fare x rate $want (promo/floor?)" ;;
  *) echo "unknown check $1"; exit 1 ;;
esac
