// Runs the simulator page in headless Chromium and checks the add-on.
//
//   node sim/check.mjs                 every scenario
//   node sim/check.mjs pull quests     just these
//   options: --out <dir>   where screenshots and report.json go (default sim/out)
//            --secrets strict|combat|off
//            --live <seconds>   also play "free" in real time and report the frame rate
//            --strict           exit 1 on warnings too (default: errors and failed checks)
// Build first: node sim/build.mjs
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");
const here = path.dirname(fileURLToPath(import.meta.url));
const dist = path.join(here, "dist");
const args = process.argv.slice(2);
const opt = (name, def) => { const i = args.indexOf(name); if (i < 0) return def; const v = args[i + 1]; args.splice(i, 2); return v; };
const flag = (name) => { const i = args.indexOf(name); if (i < 0) return false; args.splice(i, 1); return true; };
const outDir = path.resolve(opt("--out", path.join(here, "out")));
const secrets = opt("--secrets", undefined);
const LIMIT = Number(opt("--seconds", 240));
const live = +opt("--live", 0);
const strict = flag("--strict");
fs.mkdirSync(outDir, { recursive: true });
if (!fs.existsSync(path.join(dist, "index.html"))) { console.error("sim/dist is missing: run node sim/build.mjs first"); process.exit(2); }

// The page as the artifact viewer serves it: wrapped in a document skeleton.
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".png": "image/png", ".ttf": "font/ttf", ".json": "application/json", ".wasm": "application/wasm" };
const server = http.createServer((req, res) => {
	let p = decodeURIComponent(new URL(req.url, "http://x").pathname);
	if (p === "/") p = "/index.html";
	const file = path.join(dist, path.normalize(p).replace(/^(\.\.[/\\])+/, ""));
	if (!file.startsWith(dist) || !fs.existsSync(file)) { res.writeHead(404); res.end(); return; }
	let body = fs.readFileSync(file);
	if (p === "/index.html") body = Buffer.from(`<!doctype html><html><head><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"></head><body>${body}</body></html>`);
	res.writeHead(200, { "content-type": TYPES[path.extname(file)] || "application/octet-stream" });
	res.end(body);
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const url = `http://127.0.0.1:${server.address().port}/`;

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1600, height: 1000 }, deviceScaleFactor: 1 });
const pageErrors = [];
page.on("pageerror", (e) => pageErrors.push(e.message));
page.on("console", (m) => { if (m.type() === "error") pageErrors.push(m.text()); });
const t0 = Date.now();
await page.goto(url);
await page.evaluate(() => window.SIMAPP.ready.then(() => true));
await page.evaluate(() => { try { localStorage.clear(); } catch { } });
const bootMs = Date.now() - t0;
const all = await page.evaluate(() => [...document.querySelectorAll(".sc")].map((b) => b.dataset.key));
const keys = args.length ? args : all;

const report = { built: new Date().toISOString(), bootMs, scenarios: [], pageErrors };
let failed = 0, errors = 0, warnings = 0;
for (const key of keys) {
	if (!all.includes(key)) { console.log(`?    ${key}: no such scenario (have: ${all.join(", ")})`); failed++; continue; }
	const t = Date.now();
	const r = await page.evaluate(([k, s, LIMIT]) => window.SIMAPP.run(k, LIMIT, s ? { secrets: s } : {}), [key, secrets, LIMIT]);
	const shot = path.join(outDir, key + ".png");
	await page.locator("#game").screenshot({ path: shot });
	// Cut off by the clock: the checks after that point never ran.
	if (r.simSeconds >= LIMIT - 0.05) r.results.push({ ok: false, text: `not finished after ${LIMIT} seconds of game time` });
	const fails = r.results.filter((x) => !x.ok);
	const errs = r.checks.filter((c) => c.sev === "error");
	const warns = r.checks.filter((c) => c.sev === "warn");
	failed += fails.length; errors += errs.length; warnings += warns.length;
	const mark = fails.length || errs.length ? "FAIL" : warns.length ? "warn" : "ok  ";
	console.log(`${mark} ${key.padEnd(11)} ${r.results.length - fails.length}/${r.results.length} checks passed, ${errs.length} errors, ${warns.length} warnings  (${r.simSeconds.toFixed(0)} s game time, ${Date.now() - t} ms)`);
	for (const f of fails) console.log(`       failed: ${f.text}`);
	for (const c of [...errs, ...warns]) console.log(`       ${c.sev}: ${c.kind}: ${c.text}${c.rect ? " @" + c.rect : ""}`);
	report.scenarios.push({ key, ...r, screenshot: path.relative(process.cwd(), shot) });
}
if (live > 0) {
	await page.evaluate(() => { const E = window.SIMAPP.engine; E.boot({ scenario: "free" }); E.start(); });
	await page.waitForTimeout(live * 1000);
	const fps = await page.evaluate(() => { const E = window.SIMAPP.engine; return { fps: E.fps, tick: E.tickMs, paint: E.drawMs }; });
	await page.locator("#game").screenshot({ path: path.join(outDir, "live.png") });
	console.log(`live ${live} s: ${fps.fps.toFixed(1)} fps, Lua tick ${fps.tick.toFixed(1)} ms, paint ${fps.paint.toFixed(1)} ms`);
	report.live = fps;
}
await page.screenshot({ path: path.join(outDir, "page.png") });
fs.writeFileSync(path.join(outDir, "report.json"), JSON.stringify(report, null, 1));
for (const e of pageErrors) console.log("page error: " + e);
console.log(`boot ${bootMs} ms; ${keys.length} scenarios; ${failed} failed checks, ${errors} errors, ${warnings} warnings, ${pageErrors.length} page errors; report in ${path.relative(process.cwd(), outDir)}`);
await browser.close();
server.close();
process.exit(failed || errors || pageErrors.length || (strict && warnings) ? 1 : 0);
