// Every translation has the keys English has, and every key the page names
// is in English. A key the page names that no file has would show as itself.
import { readFileSync, readdirSync } from "node:fs";
const dir = new URL("../web/static/locales/", import.meta.url);
const flat = (o, p = "") => Object.entries(o).flatMap(([k, v]) => (typeof v === "object" ? flat(v, p + k + ".") : [p + k]));
const files = Object.fromEntries(readdirSync(dir).filter((f) => f.endsWith(".json")).map((f) => [f, new Set(flat(JSON.parse(readFileSync(new URL(f, dir)))))]));
const en = files["en.json"];
let bad = 0;
for (const [f, keys] of Object.entries(files)) {
  for (const k of en) if (!keys.has(k)) { console.log(`${f}: missing ${k}`); bad++; }
  for (const k of keys) if (!en.has(k)) { console.log(`${f}: ${k} is not in en.json`); bad++; }
}
const src = ["Main.geng", "I18n.geng"].map((f) => readFileSync(new URL(`../web/src/${f}`, import.meta.url), "utf8")).join("\n");
const prefixes = new Set([...en].map((k) => k.split(".")[0]));
for (const [, key] of src.matchAll(/"([a-z]+\.[a-zA-Z.]+)"/g)) {
  if (!prefixes.has(key.split(".")[0]) || key.endsWith(".")) continue;
  if (!en.has(key) && !en.has(key + "_one")) { console.log(`web/src names ${key}, which en.json does not have`); bad++; }
}
console.log(bad ? `locales: ${bad} problems` : `locales: ${Object.keys(files).length} files, ${en.size} keys, all present`);
process.exit(bad ? 1 : 0);
