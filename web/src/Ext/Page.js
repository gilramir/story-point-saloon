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

// The token this browser is known by in every room: made once and kept.
function token(succeed, fail) {
  var key = "agile-ballpark-token";
  var t = null;
  try { t = localStorage.getItem(key); } catch (e) {}
  if (!t) {
    t = crypto.randomUUID ? crypto.randomUUID() : String(Math.random()).slice(2) + String(Date.now());
    try { localStorage.setItem(key, t); } catch (e) {}
  }
  succeed(t);
}

// The name last used in this browser, or "".
function savedName(succeed, fail) {
  var name = "";
  try { name = localStorage.getItem("agile-ballpark-name") || ""; } catch (e) {}
  succeed(name);
}

function saveName(name, succeed, fail) {
  try { localStorage.setItem("agile-ballpark-name", name); } catch (e) {}
  succeed({});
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
