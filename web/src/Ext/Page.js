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

// The token this tab is known by in every room: made once and kept.
//
// It is the tab's, in sessionStorage, not the browser's: two tabs are
// two people, so a second tab opened on the invite link joins as someone new
// rather than as the first tab's member (a PM's tab would make a second PM).
// A reload keeps it, and so does a closed tab the browser reopens.
function token(succeed, fail) {
  var key = "agile-ballpark-token";
  var t = null;
  try { t = sessionStorage.getItem(key); } catch (e) {}
  if (!t) {
    t = crypto.randomUUID ? crypto.randomUUID() : String(Math.random()).slice(2) + String(Date.now());
    try { sessionStorage.setItem(key, t); } catch (e) {}
  }
  succeed(t);
}

// The name this tab joined with, or for a new tab the name last used in this
// browser, or "". Like the token, it is the tab's once used, so a reload of one
// tab does not rejoin under the name another tab used last.
function savedName(succeed, fail) {
  var name = "";
  try { name = sessionStorage.getItem("agile-ballpark-name") || localStorage.getItem("agile-ballpark-name") || ""; } catch (e) {}
  succeed(name);
}

function saveName(name, succeed, fail) {
  try {
    sessionStorage.setItem("agile-ballpark-name", name);
    localStorage.setItem("agile-ballpark-name", name);
  } catch (e) {}
  succeed({});
}

// The language chosen in this browser: a code, or "" for the browser's own.
function savedLanguage(succeed, fail) {
  var code = "";
  try { code = localStorage.getItem("agile-ballpark-language") || ""; } catch (e) {}
  succeed(code);
}

function saveLanguage(code, succeed, fail) {
  try {
    if (code) localStorage.setItem("agile-ballpark-language", code);
    else localStorage.removeItem("agile-ballpark-language");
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
  try { theme = localStorage.getItem("agile-ballpark-theme") || "auto"; } catch (e) {}
  succeed(theme);
}

function setTheme(theme, succeed, fail) {
  try { localStorage.setItem("agile-ballpark-theme", theme); } catch (e) {}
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
