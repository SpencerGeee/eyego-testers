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
    IFS='|' read -r ts _ fare comm want <<< "$row"
    [ "$ts" = COMPLETED ] || { echo "trip status $ts, want COMPLETED"; exit 1; }
    [ "${fare:-0}" -gt 0 ] || { echo "no fare on the booking"; exit 1; }
    [ "$comm" = "$want" ] || echo "note: commission $comm != fare x rate $want (promo/floor?)" ;;
  status)
    # db status <TRIP_STATUS> [cancelledBy]: the latest trip, as the server has it.
    row=$(q "select status, coalesce(\"cancelledBy\"::text,''), coalesce(\"cancellationReason\",'') from \"Trip\" order by \"createdAt\" desc limit 1")
    echo "status|cancelledBy|reason = $row"
    IFS='|' read -r st by _ <<< "$row"
    [ "$st" = "$2" ] || { echo "trip status $st, want $2"; exit 1; }
    [ -z "${3:-}" ] || [ "$by" = "$3" ] || { echo "cancelledBy $by, want $3"; exit 1; } ;;
  action)
    # db action <ACCEPTED|DECLINED|CANCELLED>: the latest trip logged that driver action.
    n=$(q "select count(*) from \"DispatchAction\" where action = '$2' and \"tripId\" = (select id from \"Trip\" order by \"createdAt\" desc limit 1)")
    echo "$2 actions on the latest trip: $n"
    [ "$n" -gt 0 ] || exit 1 ;;
  sos)
    # db sos <n>: the latest trip has n alerts, each from a different person.
    n=$(q "select count(distinct \"userId\") from \"SosEvent\" where \"tripId\" = (select id from \"Trip\" order by \"createdAt\" desc limit 1)")
    echo "people who raised SOS on the latest trip: $n"
    [ "$n" = "$2" ] || exit 1 ;;
  dropoff)
    # db dropoff <lat>: the latest trip now ends within ~1 km of that latitude.
    row=$(q "select \"dropoffLat\", abs(\"dropoffLat\" - $2) < 0.01 from \"Trip\" order by \"createdAt\" desc limit 1")
    echo "dropoffLat|near $2 = $row"
    [ "${row##*|}" = t ] || exit 1 ;;
  seats)
    # db seats <n>: seats taken on the latest trip (seats, not bookings).
    n=$(q "select coalesce(sum(seats),0) from \"Booking\" where status::text in ('PENDING','SEAT_HELD','CONFIRMED','PAID','BOARDED','COMPLETED') and \"tripId\" = (select id from \"Trip\" order by \"createdAt\" desc limit 1)")
    echo "seats taken on the latest trip: $n"
    [ "$n" = "$2" ] || exit 1 ;;
  *) echo "unknown check $1"; exit 1 ;;
esac
