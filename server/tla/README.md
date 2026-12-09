# The server's rooms, as a TLA+ model

`Rooms.tla` models how pages make and join rooms: `Socket.hello`'s steps
(count the rooms, start one under a free code, join it), each room's members,
its idle timer, a crash and the supervisor's restart, and a page closing at
any step. The steps of different pages interleave, as they do on the BEAM.

`MC.cfg` checks three pages, three codes, a limit of one room and one crash.
`Fixed = FALSE` is the code as it was; `Fixed = TRUE` is the code with the
three changes below. `run.sh` checks each property alone, as it was and fixed,
and holds the answers to the table below (32 s); TLC comes from the same
nixpkgs pin as puritty's. By hand, deadlock off (a run where every page has
finished is not a fault):

    tlc -deadlock -config MC.cfg Rooms.tla

| property | as it was | fixed |
|---|---|---|
| `RoomsBounded`: no more rooms than `SALOON_MAX_ROOMS` | violated, 7 states | holds |
| `InARoom`: a page in a room is in one that runs | holds | holds |
| `EmptyRoomsEnd`: every room left empty ends | violated, 9 states | holds |
| `SpecsEnd`: a room that ends leaves nothing in its supervisor | violated, 11 states | holds |

The fixed model has 433,297 distinct states, and TLC takes a few seconds on
them.

## What it found

**Two pages can make rooms past the limit.** `openRoom` counts the rooms open
(`Registry.count`) and starts one if there are fewer than the limit. Two
pages can both count, both see room for one more, and both start. The trace
is two creates, both counting before either starts. Now `withinLimit` counts
again after the start, with the new room among them, and stops it
(`Supervisor.terminateChild`) and refuses the page with `saloon-full` if
there are too many. Both pages may then be refused, where one would have
done; that is the cheaper error. The model's invariant counts only rooms
whose maker's second count let them be. A room whose page closed between the
start and that count is over the limit until its idle timer ends it.

**A room nobody joins never ends.** The idle timer was set only when the
last member left (`idleCheck` on `Gone`). A room whose PM's page closed
between the start and the join never had a member, so it never set the
timer, and it ran until the server stopped. A room the supervisor started
again after a crash came back empty and in the same state. The trace is a
create whose page closes after the start; the crash gives a second trace.
Now `init` ends with `idleCheck`, so every room starts its timer as it
starts. A join before the timer fires makes the timer's `emptied` stale,
which was already how a member coming back was handled.

**Every room that ended stayed in its supervisor.** A room is a `Transient`
child of the dynamic supervisor `rooms`, and OTP keeps a `Transient` child's
spec after it ends normally (`which_children` lists it as `undefined`). So
every room the saloon ever opened was kept until the server stopped, and its
code was refused as `already_present` if it was drawn again (`makeRoom`
then drew another). Writing the model found this, because `Open` had to say
which codes are free; a two-line OTP run confirmed it. Now a room that
idles out calls `forget` first. A process not linked to the room waits for
the room to go down, then deletes its spec, trying again while the supervisor
still has it as running. A room stopped over the limit goes through
`terminateChild`, which deletes its spec too.

## What was checked by hand

`bin/check` passes, including the end-to-end test that the saloon refuses a
room past its limit. With the timeout made 3 seconds for one run, two rooms
each joined and left by their page closed 3 seconds later, and each `forget`
left the supervisor's children empty. That run did not hit a room that
nobody joined. The model covers that case: a page has to close between the
start and the join, and the end-to-end test has no way to time that.

## What it leaves out

- The vote: deadlines, reveal and the PM. `shared/tests` explores the
  room's own state machine; this model is only rooms coming and going.
- The take-over of a member by another tab, and the room's member limit.
- A crash's restart limit (`intensity`): past it the `rooms-tree` restarts
  the registry and the rooms together (`restForOne`), which the model does
  not let happen.
