-------------------------------- MODULE Rooms --------------------------------
(***************************************************************************)
(* The Story Point Saloon's server, as its pages make and join rooms        *)
(* (server/src/Saloon/Server/Socket.geng, Room.geng, Tree.geng).            *)
(*                                                                         *)
(* A page's first message makes a room or joins one by its code. Making    *)
(* one counts the rooms open (Registry.count), starts a room process under *)
(* a free code (Supervisor.startChild, which registers it), and joins it   *)
(* as its PM. Each is a step of its own, and the steps of different pages  *)
(* interleave. A room holds its members' pages; when the last goes, it     *)
(* sets a timer (Process.sendAfter to itself) and stops when the timer     *)
(* fires if it is still empty. A room may crash: its supervisor starts it  *)
(* again empty, a new process, so a timer set by the old one reaches       *)
(* nothing. A page may close at any step.                                  *)
(*                                                                         *)
(* A room is a child of the dynamic supervisor `rooms`, under its code:    *)
(* Transient, so a crash starts it again, and an end does not; OTP keeps   *)
(* the child's spec after a normal end, and a spec there makes its code    *)
(* taken (`already_present`).                                              *)
(*                                                                         *)
(* Fixed = FALSE is the code as built; TRUE, with server/tla/README.md's   *)
(* three changes: a room starts its idle timer as it starts; making a room *)
(* counts again after starting it, and stops it if over the limit; and a   *)
(* room that ends has its spec deleted.                                    *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets

CONSTANTS
    Pages,       \* the pages, each a WebSocket's handler
    Codes,       \* the room codes there can be
    MaxRooms,    \* SALOON_MAX_ROOMS
    MaxCrashes,  \* how many times rooms may crash, to bound the search
    Fixed

VARIABLES
    pg,          \* each page: its place, what it came to do, its room's code
    run,         \* each code: whether a room runs under it (registered)
    members,     \* each code: the pages in its room
    emptied,     \* each code: the room's count of times it became empty
    timers,      \* each code: the idle timers set by its process, not fired
    specs,       \* the codes with a child spec in `rooms`
    checked,     \* each code: whether its maker's count let it be (Fixed)
    crashes

vars == << pg, run, members, emptied, timers, specs, checked, crashes >>

None == "none"
Running == { c \in Codes : run[c] }

Init ==
    /\ pg \in [Pages -> [pc : {"hello"}, want : {"create", "join"}, code : {None}]]
    /\ run = [c \in Codes |-> FALSE]
    /\ members = [c \in Codes |-> {}]
    /\ emptied = [c \in Codes |-> 0]
    /\ timers = [c \in Codes |-> {}]
    /\ specs = {}
    /\ checked = [c \in Codes |-> FALSE]
    /\ crashes = 0

At(p, place) == pg' = [pg EXCEPT ![p].pc = place]
Refused(p) == At(p, "refused")

\* the room's own state, as a process of it starts: empty; Fixed, its idle
\* timer set (Room.spec's init)
Fresh(c) ==
    /\ members' = [members EXCEPT ![c] = {}]
    /\ emptied' = [emptied EXCEPT ![c] = IF Fixed THEN 1 ELSE 0]
    /\ timers' = [timers EXCEPT ![c] = IF Fixed THEN {1} ELSE {}]

\* a room's process ends: unregistered; its spec kept, as OTP keeps a
\* Transient child's after a normal end, or (Fixed) deleted once it is down
Ended(c) ==
    /\ run' = [run EXCEPT ![c] = FALSE]
    /\ specs' = IF Fixed THEN specs \ {c} ELSE specs

-----------------------------------------------------------------------------
(* Socket.hello                                                            *)

Hello(p) ==
    /\ pg[p].pc = "hello"
    /\ IF pg[p].want = "create"
       THEN At(p, "count")
       ELSE \* Registry.whereis of a code the page was given
            \/ \E c \in Running : pg' = [pg EXCEPT ![p].pc = "enter", ![p].code = c]
            \/ /\ Running = {}
               /\ Refused(p)  \* no-room
    /\ UNCHANGED << run, members, emptied, timers, specs, checked, crashes >>

\* openRoom: Registry.count against the limit, before starting
Count(p) ==
    /\ pg[p].pc = "count"
    /\ IF Cardinality(Running) >= MaxRooms
       THEN Refused(p)  \* saloon-full
       ELSE At(p, "open")
    /\ UNCHANGED << run, members, emptied, timers, specs, checked, crashes >>

\* makeRoom: Supervisor.startChild under a code drawn; a code with a spec is
\* drawn again, a few times (the model draws among the free ones)
Open(p) ==
    /\ pg[p].pc = "open"
    /\ IF \E c \in Codes : c \notin specs
       THEN \E c \in Codes \ specs :
              /\ run' = [run EXCEPT ![c] = TRUE]
              /\ specs' = specs \cup {c}
              /\ Fresh(c)
              /\ checked' = [checked EXCEPT ![c] = ~Fixed]
              /\ pg' = [pg EXCEPT ![p].pc = IF Fixed THEN "check" ELSE "enter",
                                  ![p].code = c]
       ELSE /\ Refused(p)  \* no free room code
            /\ UNCHANGED << run, members, emptied, timers, specs, checked >>
    /\ UNCHANGED crashes

\* Fixed: Registry.count again, the room just started among them
Check(p) ==
    /\ pg[p].pc = "check"
    /\ LET c == pg[p].code IN
       IF Cardinality(Running) > MaxRooms
       THEN /\ At(p, "stop")
            /\ UNCHANGED checked
       ELSE /\ At(p, "enter")
            /\ checked' = [checked EXCEPT ![c] = TRUE]
    /\ UNCHANGED << run, members, emptied, timers, specs, crashes >>

\* Fixed: over the limit, its room stopped (Supervisor.terminateChild, which
\* deletes the spec) and the page refused; a page that joined it meanwhile
\* loses its connection
Stop(p) ==
    /\ pg[p].pc = "stop"
    /\ LET c == pg[p].code IN
       /\ run' = [run EXCEPT ![c] = FALSE]
       /\ specs' = specs \ {c}
       /\ members' = [members EXCEPT ![c] = {}]
       /\ timers' = [timers EXCEPT ![c] = {}]
       /\ pg' = [q \in Pages |->
                   IF q = p THEN [pg[q] EXCEPT !.pc = "refused"]
                   ELSE IF q \in members[c] THEN [pg[q] EXCEPT !.pc = "closed"]
                   ELSE pg[q]]
    /\ UNCHANGED << emptied, checked, crashes >>

\* enter: Room.join, a call; a room not running does not answer
Enter(p) ==
    /\ pg[p].pc = "enter"
    /\ LET c == pg[p].code IN
       IF run[c]
       THEN /\ members' = [members EXCEPT ![c] = @ \cup {p}]
            /\ At(p, "in")
       ELSE /\ Refused(p)
            /\ UNCHANGED members
    /\ UNCHANGED << run, emptied, timers, specs, checked, crashes >>

\* The page closes, at any step; a member's room hears it go (monitor), and
\* the room that became empty sets its idle timer (idleCheck)
Close(p) ==
    /\ pg[p].pc \notin {"closed", "refused"}
    /\ At(p, "closed")
    /\ LET c == pg[p].code IN
       IF pg[p].pc = "in" /\ p \in members[c]
       THEN /\ members' = [members EXCEPT ![c] = @ \ {p}]
            /\ IF members[c] = {p}
               THEN /\ emptied' = [emptied EXCEPT ![c] = @ + 1]
                    /\ timers' = [timers EXCEPT ![c] = @ \cup {emptied[c] + 1}]
               ELSE UNCHANGED << emptied, timers >>
       ELSE UNCHANGED << members, emptied, timers >>
    /\ UNCHANGED << run, specs, checked, crashes >>

-----------------------------------------------------------------------------
(* The rooms                                                               *)

\* An idle timer fires: the room stops if it has stayed empty since
Fire(c, e) ==
    /\ e \in timers[c]
    /\ timers' = [timers EXCEPT ![c] = @ \ {e}]
    /\ IF run[c] /\ e = emptied[c] /\ members[c] = {}
       THEN Ended(c)
       ELSE UNCHANGED << run, specs >>
    /\ UNCHANGED << pg, members, emptied, checked, crashes >>

\* A room crashes and its supervisor starts it again (Transient): empty,
\* its pages' connections closed, its old timers reaching no one
Crash(c) ==
    /\ run[c]
    /\ crashes < MaxCrashes
    /\ crashes' = crashes + 1
    /\ Fresh(c)
    /\ pg' = [q \in Pages |->
                IF q \in members[c] THEN [pg[q] EXCEPT !.pc = "closed"] ELSE pg[q]]
    /\ UNCHANGED << run, specs, checked >>

PageStep(p) == Hello(p) \/ Count(p) \/ Open(p) \/ Check(p) \/ Stop(p) \/ Enter(p)

Next ==
    \/ \E p \in Pages : PageStep(p) \/ Close(p)
    \/ \E c \in Codes : Crash(c) \/ \E e \in timers[c] : Fire(c, e)

\* A page goes on with what it came to do, and a timer set fires.
Fairness ==
    /\ \A p \in Pages : WF_vars(PageStep(p))
    /\ \A c \in Codes : WF_vars(\E e \in timers[c] : Fire(c, e))

Spec == Init /\ [][Next]_vars /\ Fairness

-----------------------------------------------------------------------------
(* What should hold                                                        *)

\* No more rooms run than SALOON_MAX_ROOMS, of those whose maker's count let
\* them be. As built every room is one; fixed, a room started over the limit
\* is not until it is stopped, or, its page gone first, until it idles out.
RoomsBounded ==
    Cardinality({ c \in Running : checked[c] }) <= MaxRooms

\* A page that is in a room is in a room that runs
InARoom ==
    \A p \in Pages : pg[p].pc = "in" => run[pg[p].code] /\ p \in members[pg[p].code]

\* Every room that ends up empty ends: no process is left holding a room
\* nobody is in (the leak)
EmptyRoomsEnd ==
    <>[](\A c \in Codes : run[c] => members[c] /= {})

\* Every room that ends leaves nothing in its supervisor
SpecsEnd ==
    <>[](specs = Running)
=============================================================================
