#!/usr/bin/env bash
# Model-check Rooms.tla and Vote.tla (README.md): each property alone, so
# each failure has its own trace, as built and with Fixed (Rooms) or
# unlocked (Vote), held to what README.md's tables say. TLC comes from
# the nixpkgs pin puritty's harness/tla/run.sh uses.
# A run's whole output is in $TMPDIR/saloon-tla/.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tla=$(nix --extra-experimental-features 'nix-command flakes' build --no-link --print-out-paths \
    github:NixOS/nixpkgs/c80073788adf88abfdc443465311f00e7a231600#tlaplus)
work=${TMPDIR:-/tmp}/saloon-tla
mkdir -p "$work"
status=0
# property, its kind, and whether it holds as built
while read -r prop kind built; do
    for v in built fixed; do
        dir=$work/$prop.$v
        rm -rf "$dir" && mkdir -p "$dir"
        cp "$here/Rooms.tla" "$dir/"
        fixed=FALSE; [ $v = fixed ] && fixed=TRUE
        sed "s/^INVARIANTS.*//; s/^PROPERTIES.*/$kind $prop/; s/Fixed = FALSE/Fixed = $fixed/" \
            "$here/MC.cfg" >"$dir/MC.cfg"
        out=$work/$prop.$v.out
        # -deadlock: every page done is the end, not a fault
        (cd "$dir" && "$tla/bin/tlc" -deadlock -workers auto -metadir "$dir/states" \
            -config MC.cfg Rooms.tla) >"$out" 2>&1 || true
        if grep -q "No error has been found" "$out"; then got=holds
        elif grep -q "violated" "$out"; then got=violated
        else got=error; fi
        want=holds; [ $v = built ] && want=$built
        states=$(grep -o "[0-9]* distinct states found" "$out" | tail -1 | cut -d' ' -f1)
        mark=ok; [ "$got" = "$want" ] || { mark=FAIL; status=1; }
        printf '%-4s %-14s %-5s %-8s (%s states)\n' "$mark" "$prop" "$v" "$got" "${states:-?}"
    done
done <<'T'
RoomsBounded INVARIANTS violated
InARoom INVARIANTS holds
EmptyRoomsEnd PROPERTIES violated
SpecsEnd PROPERTIES violated
T
# Vote.tla: each invariant alone, as built (Locked) and with the PM free to
# say whether they vote at any time (unlocked), which must break what it says
while read -r prop unlocked; do
    for v in locked unlocked; do
        dir=$work/vote-$prop.$v
        rm -rf "$dir" && mkdir -p "$dir"
        cp "$here/Vote.tla" "$dir/"
        locked=TRUE; [ $v = unlocked ] && locked=FALSE
        sed "s/^INVARIANTS.*/INVARIANTS TypeOK $prop/; s/Locked = TRUE/Locked = $locked/" \
            "$here/Vote.cfg" >"$dir/Vote.cfg"
        out=$work/vote-$prop.$v.out
        (cd "$dir" && "$tla/bin/tlc" -deadlock -workers auto -metadir "$dir/states" \
            -config Vote.cfg Vote.tla) >"$out" 2>&1 || true
        if grep -q "No error has been found" "$out"; then got=holds
        elif grep -q "violated" "$out"; then got=violated
        else got=error; fi
        want=holds; [ $v = unlocked ] && want=$unlocked
        states=$(grep -o "[0-9]* distinct states found" "$out" | tail -1 | cut -d' ' -f1)
        mark=ok; [ "$got" = "$want" ] || { mark=FAIL; status=1; }
        printf '%-4s %-20s %-8s %-8s (%s states)\n' "$mark" "$prop" "$v" "$got" "${states:-?}"
    done
done <<'T'
VotesFromVoters violated
RevealedOnceAllVoted violated
NoVotesBeforeGo holds
T
exit $status
