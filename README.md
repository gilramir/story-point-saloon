# Story Point Saloon

Story-point estimation for a software team, live in the browser, at a
saloon's card table. The PM opens a room and shares its link, explains each
story, and says go. Each engineer picks a card, and nobody sees anyone
else's card until the last engineer has voted. Then the PM records the
estimate the team agreed on and moves to the next story. At the end, the PM
copies the session's summary as Markdown or downloads it as CSV.

It is running at <https://saloon.hangil.app/>: open a room there and share
its link.

![The last engineer's view: Ann's and Bo's cards dealt face down on the felt, a cactus and a fire tossed across the table, the clock at 0:02, and "They're waiting for you" over a hand of cards from cool teal to hot red](docs/voting.png)

It is also an example of [Geng](https://geng-lang.org): one
program whose rules are written once and compiled twice, for the BEAM (the
server) and for JavaScript (the page).

> **Geng has not had its first release yet.** Until it does, building this
> needs a geng-lang checkout with its compiler built (see
> [Building](#building)). After the release, the dependencies will come from
> git by version and the installed `geng` will build it.

## What it does

- **Decks:** Fibonacci (0, 1, 2, 3, 5, 8, 13, 21), t-shirt sizes (XS to XXL)
  and powers of two. Every deck also has `?` ("I can't say") and `☕` ("I need
  a break").
- **Roles:** the PM who made the room, engineers who vote, and observers who
  watch. The PM can vote too, as a lead engineer who runs the session
  does: they say so before a vote starts ("You vote: Yes, with the team"),
  and then they get cards and the reveal waits for them as for anyone.
- **Explain first, then vote.** Each story starts with the PM explaining
  it, and nobody can vote until the PM presses **Go!**. Every page then
  counts "3, 2, 1, Draw!", and the server takes no vote before the draw, so
  nobody gets a head start. Then a clock runs on everyone's page, so the room
  can see how long the vote is taking.
- **Last call.** Before a vote, the PM can give it a time limit (30 seconds,
  or 1, 2, 3 or 5 minutes). The clock then counts down, turns red in the last 15 seconds,
  and at zero the server counts the votes as they stand.
- **Hidden votes.** Before the reveal, the others' votes never leave the
  server: each page is sent only whether someone has voted, never the card.
  An engineer can change their vote until the reveal.
- **Everyone sees the voting happen.** When someone votes, a card back is
  dealt in front of their name. A bar fills as votes come in, with who is
  still to vote ("2 of 3 voted. Waiting for Cy."). An engineer who hasn't
  voted is prompted, more urgently once everyone else has: "Everyone else
  has voted. They're waiting for you." The browser tab's title counts too,
  "(2/3 voted) Story Point Saloon", for whoever is looking at another tab.
- **The reveal** happens when the last connected voter votes, or when the
  PM presses "Stop and count the votes", so someone who has walked away
  doesn't hold up the room. The clock stops, and shows how long the vote
  took.
- **The PM** labels each story (optional, e.g. `PROJ-142 Login page`), says
  go, stops the vote, asks for a re-vote (which goes back to explaining),
  records the agreed estimate, and switches the deck, and says whether they
  vote too, before a vote starts.
- **After the reveal,** everyone sees the spread (lowest to highest, in the
  deck's order, so it works for t-shirt sizes too), how many chose each card,
  whether everyone agreed, and who did not vote. When everyone agrees, the
  house buys a round: a sign and some confetti.
- **The showdown.** When the lowest and highest cards are three or more
  places apart in the deck (3 and 13, or S and XL), the reveal puts the two
  ends face to face and asks the low card, then the high card, to explain
  before the team settles. That is how planning poker is meant to work.
- **The summary:** the stories estimated so far, with the agreed estimate
  and everyone's vote for each, shown on the page (**View**), copied as a
  Markdown table (to paste into a ticket, wiki or chat) or downloaded as CSV.
  Each story says how long its vote took (in seconds in the CSV, for a spreadsheet to
  add up), and the Markdown totals the points of the numbered decks and the
  time spent voting.
- **The saloon.** The page is a wall of pine planks, the cards are dealt on
  green felt, and each card's colour runs from cool teal for the deck's
  lowest estimate to hot red for its highest, so a spread shows at a glance.
  It is always night in the saloon, with the lamps lit. Everyone
  wears a hat in a colour they pick, and the PM wears the sheriff's star.
- **Wanted.** Twenty seconds into a vote that is waiting on just one
  engineer, a wanted poster goes up with their name, and a tumbleweed rolls
  across the table.
- **Reactions.** Anyone can toss one of eighteen across the table, from 🤠
  and 🥃 to 🐌, 🪓 and 💩. The server
  passes on one a second from each person, and keeps none of them.
- **Saloon awards** with the stories: the fastest draw (first to vote most
  often), in tune with the table (most often on the agreed estimate) and the
  showdown regular. Nobody's cards are shown.
- **Sounds,** off until someone turns them on at the foot of the page: a card
  dealt, spurs on Go, the draw, a piano chord on the reveal, a cheer when
  everyone agrees, and a bell for the last one to vote. They are made with
  the Web Audio API, so the page loads no sound files.
- **Reconnecting:** each browser keeps a token, so a reload, a dropped
  connection or the room's link opened again comes back as the same person,
  with their role and their vote; a PM who closed the tab is the PM again.
- **One tab per person.** Opening a room you are already in from another tab
  is refused, with a button to move there; the first tab then says it has
  left. To try a room alone, use a second browser or a private window.
- **Names are unique** in a room, whatever their case, so the summary's votes
  are told apart.
- **No accounts and no database.** A room lives in the server's memory and
  closes 30 minutes after the last person leaves.
- **English, Spanish and German.** The page speaks the first of the browser's
  preferred languages that it has, and English otherwise; anyone can pick
  another at the foot of the page, and the browser keeps the choice. The
  summary is written in the language of whoever copies it.

![The PM's view after a wide vote: Ann's 1 against Bo's and Cy's 13, and the showdown that asks Ann to explain first](docs/revealed.png)

## How it is built

```
shared/   the rules, a Geng package for any platform: compiled into both
          the server and the page
server/   the BEAM application: an OTP supervision tree, a process per room,
          and cowboy for HTTP and WebSockets
web/      the page: a Geng browser program
test/     the end-to-end test
bin/      build, run and test scripts
deploy/   kustomize manifests, and a systemd unit and Caddyfile for a server
```

### The processes

On the BEAM, the application's supervision tree holds the rooms, one
process each, started when a PM makes one and found by its code in a
registry. Cowboy, started by the `web` worker, gives each open page a
process of its own for its WebSocket.

```mermaid
flowchart TB
  subgraph saloon["OTP application saloon"]
    tree["Saloon.Server.Tree<br/>supervisor, one for one"]
    roomsTree["rooms-tree<br/>supervisor, rest for one"]
    registry[("rooms-by-code<br/>registry")]
    rooms["rooms<br/>dynamic supervisor"]
    roomA["room K7MX3Q<br/>Saloon.Server.Room"]
    roomB["room P4WZ8D<br/>Saloon.Server.Room"]
    web["web<br/>worker, Saloon.Server.Web"]
    tree --> roomsTree
    tree --> web
    roomsTree --> registry
    roomsTree --> rooms
    rooms --> roomA
    rooms --> roomB
  end
  subgraph cowboyApp["OTP application cowboy"]
    listener["the listener on port 8080"]
    sockets["a WebSocket process per open page<br/>saloon_web.erl"]
    listener --> sockets
  end
  web -. "starts" .-> listener
```

Each page talks only to its own WebSocket process, and that process only to
its room. The room holds the one copy of its state, and every change to it
goes through `Saloon.Room`'s pure functions, in the room's process, one
message at a time. The room monitors each WebSocket process, so a closed tab
counts as gone, and each WebSocket process monitors its room, so a room that
crashes closes the page's connection, and the page joins again.

```mermaid
flowchart LR
  annTab["Ann's browser tab<br/>Main.geng: model, update, view<br/>Page.js"]
  boTab["Bo's browser tab<br/>Main.geng: model, update, view<br/>Page.js"]
  subgraph beam["The BEAM"]
    annSock["Ann's<br/>WebSocket process"]
    boSock["Bo's<br/>WebSocket process"]
    room["room K7MX3Q<br/>a gen_server<br/>holding a Saloon.Room"]
    registry[("rooms-by-code")]
  end
  annTab <== "JSON text over /ws" ==> annSock
  boTab <== "JSON text over /ws" ==> boSock
  annSock <-- "join, actions, tosses /<br/>the room as Ann may see it" --> room
  boSock <-- "join, actions, tosses /<br/>the room as Bo may see it" --> room
  annSock -. "finds the room by its code" .-> registry
```

The page and the server are compiled from the same `shared/` package, so
`Saloon.Protocol`'s JSON is read by the code that wrote it, at both ends.
Here is one vote. The room sends each member the room as that member may
see it, so Ann's card never leaves the server until the reveal, except to
Ann:

```mermaid
sequenceDiagram
  participant AP as Ann's page
  participant AS as Ann's WebSocket process
  participant R as The room's process
  participant BS as Bo's WebSocket process
  participant BP as Bo's page
  AP->>AS: {"type": "vote", "card": "8"}
  AS->>R: cast: Ann's message
  Note over R: Saloon.Room.act, pure:<br/>records the vote, and reveals<br/>if Ann was the last to vote
  R->>AS: the room as Ann sees it: her 8
  R->>BS: the room as Bo sees it: Ann voted, no card
  AS->>AP: {"type": "state", ...}
  BS->>BP: {"type": "state", ...}
```

### The code

**`shared/`** is pure Geng, with no effects, so its unit tests run without
a network:

- `Saloon.Deck`: the decks.
- `Saloon.Room`: the room and every rule: who may do what, when the vote
  starts and when it is revealed, what is recorded. Time comes in as an
  argument, the room's clock in whole seconds, so the rules stay pure and
  their tests need no clock. `Room.viewFor` is the only way a room is
  sent anywhere, and it shows the card only to its voter until the reveal.
- `Saloon.Summary`: the tally, the showdown, the awards, the Markdown and
  the CSV.
- `Saloon.Protocol`: the JSON messages between page and server. Both ends
  are compiled from the same module, so they cannot disagree.

**`server/`** is a Geng application on the BEAM:

- `Saloon.Server.Tree` is the supervision tree. It holds a registry of rooms
  by code and a dynamic supervisor for the rooms, so codes cost no atoms.
- `Saloon.Server.Room` is a room's process, a `gen_server` whose callbacks
  are Geng. It monitors each connection and stops after 30 minutes empty.
  The decisions themselves are all `Saloon.Room`'s.
- `Saloon.Server.Socket` is what the WebSocket handler calls. It makes and
  finds rooms.
- `src/Ext/saloon_web.erl` holds the only Erlang, about 75 lines: cowboy's
  routes, the WebSocket handler, and the random room codes.

**Refinement types.** Three facts are written into types, and the compiler
proves each one when the program is built. They cost nothing at run time.

- *Every deck has at least one estimate.* `Deck.estimates` answers
  `(r : Array String where Array.length r > 0)`, proved of each deck. So
  `Deck.lowest` reads the first card with `Array.getProven 0` and needs no
  `Maybe` and no made-up default.
- *A name is 1 to 40 characters.* `Room.Name` is
  `(name : String where 1 <= String.count name && String.count name <= 40)`,
  and a member's `name` is a `Name`. `Protocol.cleanName` is where a typed
  string becomes one, and its two length tests are what the compiler reads to
  prove it. A name that reaches the room's process in a message is a plain
  `String` again, so `Saloon.Server.Room` must check it before
  `Room.join` will take it. Leave the check out and the server does not
  compile.
- *No more have voted than are present to vote.* `Room.Progress` is a
  record whose invariant, `voted <= engineers`, every value keeps (the
  field counts the engineers, and the PM when they vote). The
  compiler proves it where `Room.progress` builds one: those who voted are a
  `keepIf` of those present, and core's `keepIf` promises a result no longer
  than its input. `Room.remaining` then answers a `Nat` (an `Int` never
  below 0) with no test, and the page's "waiting for you" prompt has no
  negative case to handle.

**`web/`** is a `Browser.element` program in Geng. `src/Address.geng` reads
and writes the room in the page's address with `Browser.Navigation`.
Its title, its page's language and the clipboard are `Browser.Document`
and `Browser.Clipboard`. `src/Ext/Page.js` holds the few browser features
the `browser` package doesn't have yet: local storage, the browser's
languages, file downloads and the sounds.

**Translations** are i18next JSON files, one per language, in
`web/static/locales/`, read with
[gren-i18next](https://github.com/gilramir/gren-i18next). The page loads
English and the reader's language, and a key a translation lacks falls back
to English. Neither end sends words to the other: the server refuses with a
code (`pm-only`, `no-room`, `name-too-long`), which the page translates, so
the server never needs to know the reader's language.

**To add a language,** copy `web/static/locales/en.json` to the language's
code (`fr.json`), translate the values, keeping each `{{placeholder}}`, and
add a line to `languages` in `web/src/I18n.geng`. Plurals are the keys
ending in `_one` and `_other`. `bin/check` fails when a file is missing a
key English has, or when the page names a key English lacks.

## Building

You need [devbox](https://www.jetify.com/devbox), which provides Erlang/OTP
27, rebar3 and node 22, and a geng-lang checkout at `~/prj/geng-lang`, or
wherever `GENG_LANG` says, with its compiler built (`devbox run build` there).

```sh
devbox shell
bin/build-web       # the page: web/out/
bin/build-server    # the server: server/out/saloon.otp/ (rebar3 fetches cowboy)
bin/run             # http://localhost:8080/
```

`SALOON_PORT` changes the port, and `SALOON_ADDRESS` the address it listens on
(`127.0.0.1` to take connections from this machine only).

A link to it shared in chat or on a social site shows `web/static/preview.png`,
which `bin/make-preview` draws from `web/preview/preview.html` with the page's
own stylesheet.

## Running in a container

```sh
bin/build-image                    # the page, the server, then the image
podman run --rm -p 8080:8080 story-point-saloon
```

The `Containerfile` puts what the build makes on an Erlang/OTP 27 image. It
runs as any user, on a read-only root filesystem, so it suits OpenShift's
restricted policy. `deploy/kustomize/` has a base for Kubernetes and an
example overlay for OpenShift; [its README](deploy/kustomize/README.md) says
how a site uses them.
`deploy/vps/` runs it on a small server of your own: a systemd service
by podman, and Caddy for HTTPS ([its README](deploy/vps/README.md)). It
also lists the limits the server keeps, on rooms, people, stories,
connections and message size, each set by an environment variable.

## Testing

```sh
bin/test            # the shared package's unit tests, on node
bin/check           # the unit tests, the translations' keys, both builds,
                    # and the end-to-end test
```

The end-to-end test (`test/end-to-end.mjs`) starts the server, plays a PM, two
engineers and an observer over WebSockets, and checks, among other things,
that a hidden vote does not appear in any text sent to anyone but its voter.
It does not wait out a time limit, which would take a minute; `Room.expire`'s
unit tests check the rule.

Because `Saloon.Room` is pure, one of the unit tests tries it in every order
(`shared/tests/src/RoomExplored.geng`, with geng-lang's `Geng.Explore`). A PM,
Ann from two tabs and Bo join, take over, close their pages, vote, take votes
back, reveal, re-vote, record and set a time limit, and the PM says they
vote too and votes, while the room's clock moves and the limit runs out.
After every step it checks what `Saloon.Room` promises: one member per
person, unique names, only the room's PM is PM, no card seen before the
reveal, no vote from someone who does not vote, and the votes revealed once
every connected voter has voted. That is about 20 seconds of the unit tests.

It found a vote that waited for nobody. Ann votes, then she and Bo both lose
their connections, then Ann comes back. Every connected engineer had voted,
but a join did not count the votes, so the round waited until the PM
revealed. A join now counts them, as a leave does.

## License

BSD 3-Clause; see [LICENSE](LICENSE). The display face, Rye, is Sorkin Type
Co's, under the SIL Open Font License
([web/static/fonts/Rye-OFL.txt](web/static/fonts/Rye-OFL.txt)).
