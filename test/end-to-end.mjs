// The whole program, end to end: a server started by bin/check, and pages
// played by WebSockets, as the browser's would be. It checks what the unit
// tests cannot: the BEAM's processes, the Erlang glue, and that what goes
// over the wire is what each person may see.
//
//   node test/end-to-end.mjs PORT

import assert from "node:assert/strict";
import http from "node:http";

const port = process.argv[2] || "8080";
const base = `http://localhost:${port}`;
const wsUrl = `ws://localhost:${port}/ws`;
let failures = 0;
let passed = 0;

async function check(name, body) {
  try {
    await body();
    passed++;
    console.log(`ok    ${name}`);
  } catch (e) {
    failures++;
    console.log(`FAIL  ${name}\n      ${e.message.split("\n").join("\n      ")}`);
  }
}

// A page: its socket, every text it was sent, and the messages not yet
// waited for, so that a message that came before the test asked for it is
// still found.
// A page that says hello. Its tab is its token's unless it says otherwise,
// and a join does not take over unless it says so.
function page(hello) {
  hello = { tab: `${hello.token}-tab`, color: "", ...(hello.type === "join" ? { takeOver: false } : {}), ...hello };
  return new Promise((resolve, reject) => {
    const socket = new WebSocket(wsUrl);
    const p = { socket, texts: [], inbox: [], waiter: null, closed: null };
    socket.onopen = () => {
      socket.send(JSON.stringify(hello));
      resolve(p);
    };
    socket.onerror = () => reject(new Error("socket error"));
    socket.onmessage = (e) => {
      p.texts.push(e.data);
      p.inbox.push(JSON.parse(e.data));
      if (p.waiter) p.waiter();
    };
    socket.onclose = (e) => {
      p.closed = { code: e.code, reason: e.reason };
      if (p.waiter) p.waiter();
    };
  });
}

// The first message in the page's inbox that passes the test, waiting for
// it if need be; it and every message before it are taken out.
function next(p, test, what) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => { p.waiter = null; reject(new Error(`timed out waiting for ${what}`)); }, 3000);
    const look = () => {
      const i = p.inbox.findIndex(test);
      if (i >= 0) {
        const found = p.inbox[i];
        p.inbox.splice(0, i + 1);
        clearTimeout(timer);
        p.waiter = null;
        resolve(found);
      } else if (p.closed) {
        clearTimeout(timer);
        p.waiter = null;
        reject(new Error(`closed ${p.closed.code} ${p.closed.reason} waiting for ${what}`));
      }
    };
    p.waiter = look;
    look();
  });
}

function closed(p) {
  return new Promise((resolve, reject) => {
    if (p.closed) return resolve(p.closed);
    const timer = setTimeout(() => reject(new Error("not closed")), 3000);
    p.socket.addEventListener("close", (e) => { clearTimeout(timer); resolve({ code: e.code, reason: e.reason }); });
  });
}

const send = (p, msg) => p.socket.send(JSON.stringify(msg));
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
// The vote opens three seconds after go (Room.countdown).
const countdown = () => sleep(3100);
const state = (test) => (m) => m.type === "state" && test(m.room);
const named = (room, name) => room.members.find((m) => m.name === name);

await check("the server serves the page, its program and its translations", async () => {
  const html = await (await fetch(base + "/")).text();
  assert.match(html, /<script src="main.js"><\/script>/);
  const js = await fetch(base + "/main.js");
  assert.equal(js.status, 200);
  // a browser asks again each time, so it never runs a program from an
  // earlier build
  assert.equal(js.headers.get("cache-control"), "no-cache");
  assert.equal((await fetch(base + "/")).headers.get("cache-control"), "no-cache");
  for (const code of ["en", "es", "de"]) {
    const words = await (await fetch(`${base}/locales/${code}.json`)).json();
    assert.equal(typeof words.lobby.join, "string");
  }
});

// The page as a proxy in front would ask for it, with these headers.
const pageWith = (headers) => new Promise((ok, bad) => {
  http.get({ host: "localhost", port, path: "/", headers }, (res) => {
    let body = "";
    res.setEncoding("utf8");
    res.on("data", (d) => (body += d));
    res.on("end", () => ok({ status: res.statusCode, body }));
  }).on("error", bad);
});
const ogImage = (html) => (html.match(/<meta property="og:image" content="([^"]*)">/) || [])[1];

await check("a link's preview names its picture by a whole address, from the proxy's headers", async () => {
  const picture = await fetch(base + "/preview.png");
  assert.equal(picture.status, 200);
  assert.equal(picture.headers.get("content-type"), "image/png");
  assert.equal(ogImage((await pageWith({})).body), `http://localhost:${port}/preview.png`);
  assert.equal(ogImage((await pageWith({ host: "saloon.example.com", "x-forwarded-proto": "https" })).body), "https://saloon.example.com/preview.png");
  assert.equal(ogImage((await pageWith({ host: "example.com", "x-forwarded-proto": "https", "x-forwarded-prefix": "/saloon" })).body), "https://example.com/saloon/preview.png");
  // what is not an address is not put in the page
  const odd = await pageWith({ host: "example.com", "x-forwarded-prefix": '/"><script>' });
  assert.equal(ogImage(odd.body), "http://example.com/preview.png");
  assert.doesNotMatch(odd.body, /<script>/);
});

const pm = await page({ type: "create", token: "e2e-pat", name: "Pat", deck: "fibonacci" });
const made = await next(pm, state((r) => r.code.length === 6), "the new room");
const code = made.room.code;

await check("a new room has a six-character code and its maker as PM", async () => {
  assert.match(code, /^[A-HJKMNP-Z2-9]{6}$/);
  assert.deepEqual(made.room.members.map((m) => [m.name, m.role]), [["Pat", "pm"]]);
});

const ann = await page({ type: "join", code: code.toLowerCase(), token: "e2e-ann", name: "Ann", role: "engineer", color: "teal" });
const annIn = await next(ann, state((r) => true), "Ann's room");
const bo = await page({ type: "join", code, token: "e2e-bo", name: "Bo", role: "engineer" });
await next(bo, state((r) => true), "Bo's room");
const oz = await page({ type: "join", code, token: "e2e-oz", name: "Oz", role: "observer" });
const four = await next(pm, state((r) => r.members.length === 4), "four in the room");

await check("joining by code ignores its case, and everyone sees everyone", async () => {
  assert.equal(annIn.room.code, code);
  assert.deepEqual(four.room.members.map((m) => [m.name, m.role]), [["Pat", "pm"], ["Ann", "engineer"], ["Bo", "engineer"], ["Oz", "observer"]]);
});

await check("each member has a hat: the colour asked for, or one by number", async () => {
  const hats = four.room.members.map((m) => m.color);
  assert.equal(hats[1], "teal");
  for (const hat of hats) assert.ok(["red", "orange", "gold", "green", "teal", "blue", "purple", "pink", "white", "black"].includes(hat), hat);
});

await check("a reaction tossed is sent to everyone, once a second, and only the room's own", async () => {
  send(bo, { type: "toss", emoji: "🌵" });
  for (const p of [pm, ann, bo, oz]) {
    const seen = await next(p, (m) => m.type === "tossed", "the cactus");
    assert.deepEqual(seen, { type: "tossed", by: named(four.room, "Bo").id, emoji: "🌵" });
  }
  // a burst: at most one gets through, if the burst crossed into the next
  // second, and a reaction the room does not have never does
  for (let i = 0; i < 5; i++) send(bo, { type: "toss", emoji: "🐎" });
  await sleep(1100);
  send(bo, { type: "toss", emoji: "💣" });
  await sleep(300);
  const through = pm.inbox.filter((m) => m.type === "tossed");
  assert.ok(through.length <= 1 && through.every((m) => m.emoji === "🐎"), JSON.stringify(through));
});

await check("nobody votes until the PM says go, and then the clock runs", async () => {
  assert.deepEqual(four.room.phase, { is: "explaining" });
  send(ann, { type: "vote", card: "5" });
  const early = await next(ann, (m) => m.type === "refused", "an early vote's refusal");
  assert.equal(early.code, "not-started");
  send(ann, { type: "start" });
  assert.equal((await next(ann, (m) => m.type === "refused", "Ann's go refused")).code, "pm-only");
  send(pm, { type: "start" });
  for (const p of [pm, ann, bo, oz]) {
    const seen = await next(p, state((r) => r.phase.is === "voting"), "the vote starting");
    const wait = seen.room.phase.since - seen.room.now;
    assert.ok(wait >= 2 && wait <= 3, `the vote opens in ${wait} seconds`);
    assert.equal(seen.room.phase.limit, 0);
  }
  // during the countdown, a vote is still too early
  send(ann, { type: "vote", card: "5" });
  assert.equal((await next(ann, (m) => m.type === "refused", "a vote in the countdown")).code, "not-started");
  await countdown();
});

await check("a hidden vote reaches only its voter", async () => {
  send(ann, { type: "vote", card: "21" });
  const own = await next(ann, state((r) => named(r, "Ann").voted), "Ann's vote");
  assert.equal(named(own.room, "Ann").card, "21");
  for (const p of [pm, bo, oz]) {
    const seen = await next(p, state((r) => named(r, "Ann").voted), "Ann voted");
    assert.equal(named(seen.room, "Ann").card, undefined);
    const leaked = p.texts.find((t) => t.includes('"21"'));
    assert.equal(leaked, undefined, "the card is in a text this page was sent");
  }
});

await check("only the PM reveals", async () => {
  send(ann, { type: "reveal" });
  const refused = await next(ann, (m) => m.type === "refused", "a refusal");
  assert.equal(refused.code, "pm-only");
});

await check("the last engineer's vote reveals every card to everyone", async () => {
  send(bo, { type: "vote", card: "8" });
  for (const p of [pm, ann, bo, oz]) {
    const seen = await next(p, state((r) => r.phase.is === "revealed"), "the reveal");
    assert.equal(typeof seen.room.phase.took, "number");
    assert.deepEqual([named(seen.room, "Ann").card, named(seen.room, "Bo").card], ["21", "8"]);
  }
});

await check("the PM records the estimate and the next story starts", async () => {
  send(pm, { type: "accept", estimate: "13" });
  const seen = await next(pm, state((r) => r.round === 2), "round 2");
  assert.deepEqual(seen.room.phase, { is: "explaining" });
  const took = seen.room.history[0]?.took;
  assert.ok(Number.isInteger(took) && took >= 0 && took < 60, `the vote took ${took} seconds`);
  const after = seen.room.history[0]?.votes.map((v) => v.after);
  assert.ok(after.every((a) => Number.isInteger(a) && a >= 0 && a <= took), `votes cast after ${after}`);
  assert.deepEqual(seen.room.history, [
    { number: 1, label: "", deck: "fibonacci", agreed: "13", took, votes: [{ name: "Ann", card: "21", after: after[0] }, { name: "Bo", card: "8", after: after[1] }] },
  ]);
});

await check("the PM may stop the vote before everyone has voted", async () => {
  send(pm, { type: "limit", seconds: 45 });
  assert.equal((await next(pm, (m) => m.type === "refused", "a limit not offered")).code, "no-such-limit");
  send(pm, { type: "limit", seconds: 120 });
  await next(pm, state((r) => r.limit === 120), "a two-minute limit");
  send(pm, { type: "start" });
  const opened = await next(bo, state((r) => r.phase.is === "voting"), "round 2's vote");
  assert.equal(opened.room.phase.limit, 120);
  await countdown();
  send(bo, { type: "vote", card: "3" });
  await next(pm, state((r) => named(r, "Bo").voted), "Bo voted");
  send(pm, { type: "reveal" });
  const seen = await next(oz, state((r) => r.phase.is === "revealed"), "the early count");
  assert.deepEqual([named(seen.room, "Ann").voted, named(seen.room, "Bo").card], [false, "3"]);
  send(pm, { type: "revote" });
  await next(pm, state((r) => r.phase.is === "explaining"), "back to explaining");
});

await check("a PM who says they vote too is waited for, and only while the story is explained may they change it", async () => {
  send(pm, { type: "vote", card: "5" });
  assert.equal((await next(pm, (m) => m.type === "refused", "the PM's vote before they said")).code, "engineers-only");
  send(ann, { type: "pmVotes", votes: true });
  assert.equal((await next(ann, (m) => m.type === "refused", "Ann speaking for the PM")).code, "pm-only");
  send(pm, { type: "pmVotes", votes: true });
  await next(oz, state((r) => r.pmVotes === true), "the PM votes too");
  send(pm, { type: "start" });
  await next(pm, state((r) => r.phase.is === "voting"), "round 2's second vote");
  send(pm, { type: "pmVotes", votes: false });
  assert.equal((await next(pm, (m) => m.type === "refused", "a change mid-vote")).code, "already-started");
  await countdown();
  send(ann, { type: "vote", card: "5" });
  send(bo, { type: "vote", card: "8" });
  const waiting = await next(oz, state((r) => named(r, "Ann").voted && named(r, "Bo").voted), "both engineers voted");
  assert.equal(waiting.room.phase.is, "voting");
  send(pm, { type: "vote", card: "13" });
  const seen = await next(oz, state((r) => r.phase.is === "revealed"), "the reveal on the PM's vote");
  assert.deepEqual(["Pat", "Ann", "Bo"].map((n) => named(seen.room, n).card), ["13", "5", "8"]);
  send(pm, { type: "revote" });
  await next(pm, state((r) => r.phase.is === "explaining"), "back to explaining");
  send(pm, { type: "pmVotes", votes: false });
  await next(oz, state((r) => r.pmVotes === false), "the PM no longer votes");
});

await check("someone who reconnects is the same person", async () => {
  ann.socket.close();
  await next(pm, state((r) => !named(r, "Ann").connected), "Ann away");
  const again = await page({ type: "join", code, token: "e2e-ann", tab: "a new tab", name: "Ann", role: "observer" });
  const seen = await next(again, state((r) => true), "Ann back");
  assert.equal(seen.room.you, named(made.room, "Pat").id + 1);
  assert.equal(named(seen.room, "Ann").role, "engineer");
  assert.equal(named(seen.room, "Ann").connected, true);
  again.socket.close();
});

await check("a person is in a room from one tab at a time", async () => {
  const hello = { type: "join", code, token: "e2e-cy", name: "Cy", role: "engineer" };
  const first = await page({ ...hello, tab: "cy-1" });
  await next(first, state((r) => true), "Cy in");
  // a second tab is refused, and the first stays
  const second = await page({ ...hello, tab: "cy-2" });
  assert.deepEqual(await closed(second), { code: 4409, reason: "open-elsewhere" });
  assert.equal(first.closed, null);
  // until it takes over, which closes the first
  const third = await page({ ...hello, tab: "cy-2", takeOver: true });
  await next(third, state((r) => named(r, "Cy")?.connected === true), "Cy took over");
  assert.deepEqual(await closed(first), { code: 4409, reason: "joined-elsewhere" });
  // the same tab joining again is a reload, and takes over without asking
  const reloaded = await page({ ...hello, tab: "cy-2" });
  await next(reloaded, state((r) => true), "Cy reloaded");
  assert.deepEqual(await closed(third), { code: 4409, reason: "joined-elsewhere" });
  reloaded.socket.close();
});

await check("a name someone in the room has is refused, whatever its case", async () => {
  const dan = await page({ type: "join", code, token: "e2e-dan", name: "  bO ", role: "engineer" });
  assert.deepEqual(await closed(dan), { code: 4409, reason: "name-taken" });
});

await check("a room that does not exist closes the connection with why", async () => {
  const lost = await page({ type: "join", code: "ZZZZZZ", token: "e2e-x", name: "X", role: "engineer" });
  const c = await closed(lost);
  assert.equal(c.code, 4404);
  assert.equal(c.reason, "no-room");
});

await check("a name that is empty is refused", async () => {
  const blank = await page({ type: "create", token: "e2e-y", name: "   ", deck: "tshirt" });
  const c = await closed(blank);
  assert.deepEqual(c, { code: 4400, reason: "no-name" });
});

await check("a message larger than the limit closes the connection", async () => {
  const big = await page({ type: "join", code, token: "e2e-big", name: "Big", role: "engineer", padding: "x".repeat(9000) });
  assert.equal((await closed(big)).code, 1009);
});

// The limits the server was started with (bin/check sets small ones); a
// limit not given is the server's default, too large to reach here.
const most = (name) => (process.env[name] ? Number(process.env[name]) : null);

await check("a full room refuses someone new, and lets a member back in", async () => {
  const people = most("SALOON_MAX_PEOPLE");
  if (people === null) return console.log("      (skipped: SALOON_MAX_PEOPLE is not set)");
  let last = null;
  for (let i = 0; ; i++) {
    const p = await page({ type: "join", code, token: `e2e-fill-${i}`, name: `Fill ${i}`, role: "engineer" });
    const first = await Promise.race([next(p, state(() => true), "a seat").catch(() => null), closed(p)]);
    if (first && first.type === "state") { last = first.room; p.socket.close(); continue; }
    assert.deepEqual(p.closed, { code: 4403, reason: "room-full" });
    break;
  }
  assert.equal(last.members.length, people);
  const back = await page({ type: "join", code, token: "e2e-ann", tab: "back again", name: "Ann", role: "engineer" });
  await next(back, state((r) => named(r, "Ann").connected), "Ann back in a full room");
  back.socket.close();
});

await check("the saloon refuses a new room when as many are open as it holds", async () => {
  const rooms = most("SALOON_MAX_ROOMS");
  if (rooms === null) return console.log("      (skipped: SALOON_MAX_ROOMS is not set)");
  // this test's own room is open, so rooms - 1 more can be
  for (let i = 1; i < rooms; i++) {
    const p = await page({ type: "create", token: `e2e-room-${i}`, name: "Pat", deck: "fibonacci" });
    await next(p, state(() => true), `room ${i + 1}`);
  }
  const refused = await page({ type: "create", token: "e2e-one-too-many", name: "Pat", deck: "fibonacci" });
  assert.deepEqual(await closed(refused), { code: 4503, reason: "saloon-full" });
});

for (const p of [pm, bo, oz]) p.socket.close();
console.log(`\n${passed} passed, ${failures} failed`);
process.exit(failures === 0 ? 0 : 1);
