# The server's rooms and a room's vote, as TLA+ models

`Rooms.tla` models how pages make and join rooms: `Socket.hello`'s steps
(count the rooms, start one under a free code, join it), each room's members,
its idle timer, a crash and the supervisor's restart, and a page closing at
any step. The steps of different pages interleave, as they do on the BEAM.

`MC.cfg` checks three pages, three codes, a limit of one room and one crash.
`Fixed = FALSE` is the code as it was; `Fixed = TRUE` is the code with the
three changes below. `run.sh` checks each property alone, as it was and fixed,
and holds the answers to the table below, and to `Vote.tla`'s (further
down); the whole run takes 35 s. TLC comes from the same nixpkgs pin as
puritty's. By hand, deadlock off (a run where every page has finished is
not a fault):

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

## The vote, and the PM who votes too

`Vote.tla` models one room's vote as the room's process runs it: each
page's action, join and close goes through that one process, so the room
takes them one at a time, in whatever order the pages send them. A round is
explained, then voted on, then revealed. Engineers vote and observers do
not. The PM votes once they have said they will (`pmVotes`). The votes are
revealed when the last connected voter votes, which a vote, a join or a
close can bring about, or when the PM stops the vote. A voter who closes
their page keeps their vote, and the round no longer waits for them.

`Vote.cfg` has the PM, two engineers, an observer, two cards and two
rounds. `Locked = TRUE` is the code as built: the PM says whether they
vote only while the story is explained. `Locked = FALSE` lets them say it at
any time, which is what shows the lock is needed. `run.sh` checks each
invariant alone, both ways; by hand, `tlc -config Vote.cfg Vote.tla` checks
them all as built:

| invariant | as built (locked) | unlocked |
|---|---|---|
| `VotesFromVoters`: while the vote is open, only a voter has a vote | holds | violated, 7 states |
| `RevealedOnceAllVoted`: once every connected voter has voted, the votes are revealed | holds | violated, 7 states |
| `NoVotesBeforeGo`: while the story is explained, nobody has voted | holds | holds |

The model as built has 1,784 distinct states.

**Unlocked, a PM's change of mind breaks both.** The PM says they vote and
votes, then says they do not: the open vote holds a card from someone who is
not voting. Or the PM says they vote, Bo votes, and the PM says they do not:
every connected voter has voted, but nothing counted the votes, and the
round waits for the PM to stop it. Settling the room on the change would
mend the second but not the first, which would also need the PM's vote
taken away. Refusing the change once the vote has started (`AlreadyStarted`,
or `AlreadyRevealed`) avoids both. After the reveal a change would do no
harm, since the PM did vote in that round, which is why `VotesFromVoters`
speaks only of an open vote; the code refuses it there anyway, since the
next round starts with explaining, where the PM can say it.

The model also catches a reveal that does not count the PM: with `Settled`
waiting on the engineers alone, `RevealedOnceAllVoted` is violated in 5
states as built, the PM voting last.

## What was checked by hand

`bin/check` passes, including the end-to-end test that the saloon refuses a
room past its limit. With the timeout made 3 seconds for one run, two rooms
each joined and left by their page closed 3 seconds later, and each `forget`
left the supervisor's children empty. That run did not hit a room that
nobody joined. The model covers that case: a page has to close between the
start and the join, and the end-to-end test has no way to time that.

## What it leaves out

- In `Rooms.tla`, the vote: that is `Vote.tla`'s. In `Vote.tla`, the
  countdown, the time limit and the room's clock, the deck beyond two
  cards, labels, names and tabs. `shared/tests/src/RoomExplored.geng`
  explores those over the real `Saloon.Room`, in every order.
- The take-over of a member by another tab, and the room's member limit.
- A crash's restart limit (`intensity`): past it the `rooms-tree` restarts
  the registry and the rooms together (`restForOne`), which the model does
  not let happen.
