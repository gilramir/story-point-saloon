// What the page asks the browser for, that the `browser` package does not
// have: the room in the address, a token that stays with this browser, the
// clipboard, and a file to download.

// The room code in the address (?room=CODE), or "".
function roomInAddress(succeed, fail) {
  succeed(new URLSearchParams(location.search).get("room") || "");
}

// Put the room in the address, so the address is the invitation and a reload
// comes back to the room.
function showRoom(code, succeed, fail) {
  var url = new URL(location.href);
  url.searchParams.set("room", code);
  history.replaceState(null, "", url);
  succeed({});
}

// The address that invites someone to the room.
function inviteLink(code, succeed, fail) {
  var url = new URL(location.href);
  url.search = "";
  url.searchParams.set("room", code);
  succeed(url.toString());
}

// The WebSocket beside the page, on the server that served it.
function socketUrl(succeed, fail) {
  var scheme = location.protocol === "https:" ? "wss:" : "ws:";
  var dir = location.pathname.replace(/[^/]*$/, "");
  succeed(scheme + "//" + location.host + dir + "ws");
}

// The token this browser is known by in every room: made once and kept, so a
// reload, a closed tab or the room's link opened again is the same person (a
// PM opening the link again is the PM).
function token(succeed, fail) {
  succeed(kept(localStorage, "story-point-saloon-token"));
}

// The id of this tab, which a reload keeps and a new tab does not. The room
// lets a person in from one tab at a time, and tells a reload, which takes
// the old connection's place, from a second tab, which must ask to.
function tab(succeed, fail) {
  succeed(kept(sessionStorage, "story-point-saloon-tab"));
}

function kept(storage, key) {
  var t = null;
  try { t = storage.getItem(key); } catch (e) {}
  if (!t) {
    t = crypto.randomUUID ? crypto.randomUUID() : String(Math.random()).slice(2) + String(Date.now());
    try { storage.setItem(key, t); } catch (e) {}
  }
  return t;
}

// The name last used in this browser, or "".
function savedName(succeed, fail) {
  var name = "";
  try { name = localStorage.getItem("story-point-saloon-name") || ""; } catch (e) {}
  succeed(name);
}

function saveName(name, succeed, fail) {
  try { localStorage.setItem("story-point-saloon-name", name); } catch (e) {}
  succeed({});
}

// The language chosen in this browser: a code, or "" for the browser's own.
function savedLanguage(succeed, fail) {
  var code = "";
  try { code = localStorage.getItem("story-point-saloon-language") || ""; } catch (e) {}
  succeed(code);
}

function saveLanguage(code, succeed, fail) {
  try {
    if (code) localStorage.setItem("story-point-saloon-language", code);
    else localStorage.removeItem("story-point-saloon-language");
  } catch (e) {}
  succeed({});
}

// The browser's preferred languages, most preferred first ("es-MX", "en").
function browserLanguages(succeed, fail) {
  var list = navigator.languages && navigator.languages.length ? navigator.languages : [navigator.language || "en"];
  succeed(Array.prototype.slice.call(list));
}

// The language the page is shown in, for the browser and screen readers.
function showLanguage(code, succeed, fail) {
  document.documentElement.lang = code;
  succeed({});
}

// The theme chosen in this browser: "auto", "light" or "dark". index.html
// reads it too, before the page is drawn, so it never flashes the wrong one.
function savedTheme(succeed, fail) {
  var theme = "auto";
  try { theme = localStorage.getItem("story-point-saloon-theme") || "auto"; } catch (e) {}
  succeed(theme);
}

function setTheme(theme, succeed, fail) {
  try { localStorage.setItem("story-point-saloon-theme", theme); } catch (e) {}
  if (theme === "light" || theme === "dark") document.documentElement.setAttribute("data-theme", theme);
  else document.documentElement.removeAttribute("data-theme");
  succeed({});
}

// A text file beside the page: a translation.
function fetchText(url, succeed, fail) {
  fetch(url).then(function (response) {
    if (!response.ok) { fail(url + ": " + response.status); return; }
    return response.text().then(succeed);
  }, function (e) { fail(url + ": " + e.message); });
}

// The tab's title.
function setTitle(title, succeed, fail) {
  document.title = title;
  succeed({});
}

// Copy text to the clipboard: true when it was copied. The clipboard needs
// a secure page (https or localhost); elsewhere this falls back to the old
// way, a selected text area.
function copy(text, succeed, fail) {
  function fallback() {
    var area = document.createElement("textarea");
    area.value = text;
    area.style.position = "fixed";
    area.style.opacity = "0";
    document.body.appendChild(area);
    area.select();
    var ok = false;
    try { ok = document.execCommand("copy"); } catch (e) {}
    document.body.removeChild(area);
    succeed(ok);
  }
  if (navigator.clipboard && window.isSecureContext) {
    navigator.clipboard.writeText(text).then(function () { succeed(true); }, fallback);
  } else {
    fallback();
  }
}

// Offer text as a file to download.
function download(name, mime, text, succeed, fail) {
  var url = URL.createObjectURL(new Blob([text], { type: mime }));
  var a = document.createElement("a");
  a.href = url;
  a.download = name;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  setTimeout(function () { URL.revokeObjectURL(url); }, 1000);
  succeed({});
}

// The hat colour chosen in this browser, or "" for one by number.
function savedHat(succeed, fail) {
  var color = "";
  try { color = localStorage.getItem("story-point-saloon-hat") || ""; } catch (e) {}
  succeed(color);
}

function saveHat(color, succeed, fail) {
  try { localStorage.setItem("story-point-saloon-hat", color); } catch (e) {}
  succeed({});
}

// Whether the page makes sounds: off until the reader turns it on.
function savedSound(succeed, fail) {
  var on = false;
  try { on = localStorage.getItem("story-point-saloon-sound") === "on"; } catch (e) {}
  succeed(on);
}

function saveSound(on, succeed, fail) {
  try { localStorage.setItem("story-point-saloon-sound", on ? "on" : "off"); } catch (e) {}
  succeed({});
}

// The saloon's sounds, made with the Web Audio API rather than loaded:
// a card dealt, spurs when the PM says go, the draw, a piano chord when the
// cards turn over, a cheer when everyone agrees, and a bell for the last one.
var audio = null;

function play(name, succeed, fail) {
  try {
    if (!audio) audio = new (window.AudioContext || window.webkitAudioContext)();
    if (audio.state === "suspended") audio.resume();
    (sounds[name] || function () {})(audio, audio.currentTime + 0.02);
  } catch (e) {}
  succeed({});
}

function tone(ctx, at, freq, length, type, volume) {
  var osc = ctx.createOscillator(), gain = ctx.createGain();
  osc.type = type || "sine";
  osc.frequency.setValueAtTime(freq, at);
  gain.gain.setValueAtTime(0.0001, at);
  gain.gain.exponentialRampToValueAtTime(volume || 0.2, at + 0.01);
  gain.gain.exponentialRampToValueAtTime(0.0001, at + length);
  osc.connect(gain).connect(ctx.destination);
  osc.start(at);
  osc.stop(at + length + 0.05);
}

function noise(ctx, at, length, filterFreq, volume) {
  var frames = Math.floor(ctx.sampleRate * length);
  var buffer = ctx.createBuffer(1, frames, ctx.sampleRate), data = buffer.getChannelData(0);
  for (var i = 0; i < frames; i++) data[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / frames, 3);
  var src = ctx.createBufferSource(), filter = ctx.createBiquadFilter(), gain = ctx.createGain();
  src.buffer = buffer;
  filter.type = "bandpass";
  filter.frequency.value = filterFreq;
  gain.gain.value = volume;
  src.connect(filter).connect(gain).connect(ctx.destination);
  src.start(at);
}

var sounds = {
  deal: function (ctx, at) { noise(ctx, at, 0.09, 2500, 0.6); },
  spurs: function (ctx, at) {
    [0, 0.12, 0.42, 0.54].forEach(function (d) {
      tone(ctx, at + d, 2800, 0.25, "triangle", 0.06);
      tone(ctx, at + d, 4200, 0.18, "sine", 0.04);
    });
  },
  draw: function (ctx, at) { noise(ctx, at, 0.35, 900, 1.2); tone(ctx, at, 110, 0.3, "triangle", 0.25); },
  reveal: function (ctx, at) {
    [261.6, 329.6, 392.0, 523.3].forEach(function (f, i) { tone(ctx, at + i * 0.05, f, 1.2, "triangle", 0.12); });
  },
  cheers: function (ctx, at) {
    [392.0, 523.3, 659.3, 784.0].forEach(function (f, i) { tone(ctx, at + i * 0.11, f, 0.5, "square", 0.05); });
    noise(ctx, at + 0.45, 0.8, 1800, 0.25);
  },
  bell: function (ctx, at) { tone(ctx, at, 1320, 1.4, "sine", 0.2); tone(ctx, at, 2640, 0.8, "sine", 0.06); }
};
