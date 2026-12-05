// Render preview.html, with the page's stylesheet in it, to
// web/static/preview.png at 1200 × 630. Run by bin/make-preview.
import { createRequire } from "node:module";
import { readFileSync, writeFileSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
const here = dirname(fileURLToPath(import.meta.url));
const require = createRequire(join(process.env.GENG_LANG, "harness/browser-runner/package.json"));
const { chromium } = require("playwright");
const page = readFileSync(join(here, "../static/index.html"), "utf8");
const style = page.match(/<style>([\s\S]*?)<\/style>/)[1];
const composed = join(here, ".preview.html");
writeFileSync(composed, readFileSync(join(here, "preview.html"), "utf8").replace("/*APP-STYLE*/", () => style));
const browser = await chromium.launch();
try {
  const tab = await browser.newPage({ viewport: { width: 1200, height: 630 } });
  await tab.goto(pathToFileURL(composed).href);
  await tab.evaluate(() => document.fonts.ready);
  if (!(await tab.evaluate(() => document.fonts.check("92px Rye")))) throw new Error("the Rye font did not load");
  await tab.screenshot({ path: join(here, "../static/preview.png") });
} finally {
  await browser.close();
  rmSync(composed, { force: true });
}
console.log("web/static/preview.png");
