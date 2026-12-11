-------------------------------- MODULE Vote ---------------------------------
(***************************************************************************)
(* One room's vote (shared/src/Saloon/Room.geng), as the server's room     *)
(* process runs it (server/src/Saloon/Server/Room.geng): every page's      *)
(* action, join and close goes through the one process, so the room sees  *)
(* them one at a time, in any order the pages send them.                   *)
(*                                                                         *)
(* A round is explained, then voted on, then revealed. Engineers vote;     *)
(* observers do not; the PM votes when they have said they will           *)
(* (pmVotes). The votes are revealed when the last connected voter votes   *)
(* (settle, after a vote, a join or a close), or when the PM stops the     *)
(* vote. A voter who closes their page keeps their vote, and the round no  *)
(* longer waits for them.                                                  *)
(*                                                                         *)
(* Locked = TRUE is the code as built: the PM says whether they vote only  *)
(* while the story is explained (SetPmVotes, refused with AlreadyStarted   *)
(* or AlreadyRevealed otherwise). FALSE lets them say it at any time,      *)
(* which is what server/tla/README.md shows the rule is for.               *)
(*                                                                         *)
(* Left out, since RoomExplored covers them over the real code: the        *)
(* countdown, the time limit and the room's clock, the deck and its cards  *)
(* beyond two, labels, names, tabs and take-overs.                         *)
(***************************************************************************)
EXTENDS Naturals

CONSTANTS
    Pm,          \* the PM
    Engineers,   \* the engineers
    Observers,   \* the observers
    Cards,       \* the cards a voter may play
    MaxRounds,   \* rounds recorded, to bound the search
    Locked

VARIABLES
    phase,       \* "explaining", "voting" or "revealed"
    pmVotes,     \* whether the PM said they vote
    votes,       \* each person's card, or None
    connected,   \* the people whose page is connected
    round

vars == << phase, pmVotes, votes, connected, round >>

People == {Pm} \cup Engineers \cup Observers
None == "none"

\* Room.isVoter
IsVoter(p, pv) == p \in Engineers \/ (p = Pm /\ pv)
Voter(p) == IsVoter(p, pmVotes)

\* Room.settle, of the room after a step: the phase it comes to
Settled(ph, v, conn, pv) ==
    LET waiting == { p \in conn : IsVoter(p, pv) } IN
    IF ph = "voting" /\ waiting /= {} /\ \A p \in waiting : v[p] /= None
    THEN "revealed"
    ELSE ph

TypeOK ==
    /\ phase \in {"explaining", "voting", "revealed"}
    /\ pmVotes \in BOOLEAN
    /\ votes \in [People -> Cards \cup {None}]
    /\ connected \subseteq People
    /\ round \in 1..MaxRounds

Init ==
    /\ phase = "explaining"
    /\ pmVotes = FALSE
    /\ votes = [p \in People |-> None]
    /\ connected = {}
    /\ round = 1

NoVotes == [p \in People |-> None]

-----------------------------------------------------------------------------
(* What a connected page asks of the room (Room.act)                       *)

SetPmVotes(b) ==
    /\ Pm \in connected
    /\ Locked => phase = "explaining"
    /\ pmVotes' = b
    /\ UNCHANGED << phase, votes, connected, round >>

Start ==
    /\ Pm \in connected
    /\ phase = "explaining"
    /\ phase' = "voting"
    /\ UNCHANGED << pmVotes, votes, connected, round >>

Vote(p, c) ==
    /\ p \in connected
    /\ Voter(p)
    /\ phase = "voting"
    /\ votes' = [votes EXCEPT ![p] = c]
    /\ phase' = Settled(phase, votes', connected, pmVotes)
    /\ UNCHANGED << pmVotes, connected, round >>

Withdraw(p) ==
    /\ p \in connected
    /\ phase = "voting"
    /\ votes[p] /= None
    /\ votes' = [votes EXCEPT ![p] = None]
    /\ UNCHANGED << phase, pmVotes, connected, round >>

Reveal ==
    /\ Pm \in connected
    /\ phase = "voting"
    /\ phase' = "revealed"
    /\ UNCHANGED << pmVotes, votes, connected, round >>

Revote ==
    /\ Pm \in connected
    /\ phase' = "explaining"
    /\ votes' = NoVotes
    /\ UNCHANGED << pmVotes, connected, round >>

\* Accept: the estimate recorded, with the round's votes, and the next round
Accept ==
    /\ Pm \in connected
    /\ phase = "revealed"
    /\ round < MaxRounds
    /\ phase' = "explaining"
    /\ votes' = NoVotes
    /\ round' = round + 1
    /\ UNCHANGED << pmVotes, connected >>

-----------------------------------------------------------------------------
(* Pages coming and going (Room.join, Room.leave), each settling the room  *)

Join(p) ==
    /\ p \notin connected
    /\ connected' = connected \cup {p}
    /\ phase' = Settled(phase, votes, connected', pmVotes)
    /\ UNCHANGED << pmVotes, votes, round >>

Leave(p) ==
    /\ p \in connected
    /\ connected' = connected \ {p}
    /\ phase' = Settled(phase, votes, connected', pmVotes)
    /\ UNCHANGED << pmVotes, votes, round >>

Next ==
    \/ \E b \in BOOLEAN : SetPmVotes(b)
    \/ Start \/ Reveal \/ Revote \/ Accept
    \/ \E p \in People :
          \/ Withdraw(p) \/ Join(p) \/ Leave(p)
          \/ \E c \in Cards : Vote(p, c)

Spec == Init /\ [][Next]_vars

-----------------------------------------------------------------------------
(* What should hold                                                        *)

\* While the vote is open, only a voter has a vote: an observer never, the
\* PM only while they vote. (After the reveal, a PM who then says they no
\* longer vote did vote in that round, and their card is recorded with it.)
VotesFromVoters ==
    phase = "voting" => \A p \in People : votes[p] /= None => Voter(p)

\* The vote waits for nobody: once every connected voter has voted, and
\* there is one, the votes are revealed
RevealedOnceAllVoted ==
    LET waiting == { p \in connected : Voter(p) } IN
    phase = "voting" /\ waiting /= {} => \E p \in waiting : votes[p] = None

\* While the story is explained nobody has voted
NoVotesBeforeGo ==
    phase = "explaining" => votes = NoVotes
=============================================================================
