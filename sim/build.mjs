// Builds the simulator page into sim/dist/:
//   index.html, luawasm.js + lua51.wasm, engine.js, app.js, bundle.js (add-on + sim Lua + data),
//   art/sheet*.png and the client fonts.
// usage: node sim/build.mjs            (from the repo root or anywhere)
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, "..");
// The core, then the parts it loads when a character needs them.
const FOLDERS = ["ClassEverything", "ClassEverything_Mage", "ClassEverything_Gathering", "ClassEverything_Windows", "ClassEverything_Fights",
	...["Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Warlock", "Druid"].map((c) => "ClassEverything_" + c)];
const dist = path.join(here, "dist");
fs.rmSync(dist, { recursive: true, force: true });
fs.mkdirSync(path.join(dist, "art"), { recursive: true });

const read = (p) => fs.readFileSync(p, "utf8");
// Game data as a Lua table (generated from sim/data/*.json).
execFileSync("python3", [path.join(here, "tools", "json2lua.py"), here, path.join(here, "build", "data.lua")], { stdio: "inherit" });
if (!fs.existsSync(path.join(here, "art", "sheet0.png"))) console.warn("sim/art is missing: run python3 sim/tools/art.py <scratch> . to fetch the client art (the page still works, with placeholders)");
// Add-on files in TOC order.
const tocOf = (f) => read(path.join(root, f, f + ".toc"));
const versionOf = (f) => (tocOf(f).match(/^## Version:\s*(.+)$/m) || [, "dev"])[1].trim();
const version = versionOf(FOLDERS[0]);
const addon = [];
for (const f of FOLDERS) {
	if (versionOf(f) !== version) throw new Error(`${f}.toc says ${versionOf(f)}, the core ${version}`);
	for (const line of tocOf(f).split(/\r?\n/)) {
		const m = line.match(/^([\w]+\.lua)\s*$/);
		if (m) addon.push([`${f}/${m[1]}`, read(path.join(root, f, m[1]))]);
	}
}
// Extra scenario files (lua/scen_*.lua, sorted) load right after scenarios.lua.
const extra = fs.readdirSync(path.join(here, "lua")).filter((f) => /^scen_.+\.lua$/.test(f)).sort().map((f) => f.slice(0, -4));
const simFiles = ["ui", "framexml", "world", "api", "classes", "blizzui", "scenarios", ...extra, "checks", "sim"]
	.map((n) => [n + ".lua", read(path.join(here, "lua", n + ".lua"))]);
const art = JSON.parse(read(path.join(here, "data", "art.json")));
// The sheets on disk must be the ones the map was made with, or every icon
// is cut from the wrong place.
for (let i = 0; i < art.sheets; i++) {
	const p = path.join(here, "art", `sheet${i}.png`);
	if (!fs.existsSync(p)) continue;
	const sum = createHash("sha256").update(fs.readFileSync(p)).digest("hex");
	if (sum !== art.sha?.[i]) throw new Error(`sim/art/sheet${i}.png does not belong to sim/data/art.json: run python3 sim/tools/art.py <scratch> . (or delete sim/art for placeholders)`);
}
const bundle = {
	version,
	built: new Date().toISOString(),
	data: read(path.join(here, "build", "data.lua")),
	sim: simFiles,
	addon,
	atlasNames: read(path.join(here, "data", "atlasnames.txt")),
	art: art.map,
	sheets: art.sheets,
};
// JSON inside a script: "<" escaped so no "</script>" can end it early.
fs.writeFileSync(path.join(dist, "bundle.js"), "window.SIMBUNDLE=" + JSON.stringify(bundle).replace(/</g, "\\u003c") + ";\n");
for (const f of ["luawasm.js", "engine.js", "app.js", "index.html"]) fs.copyFileSync(path.join(here, "web", f), path.join(dist, f));
// Lua 5.1.5 as WebAssembly (rebuild with sim/tools/luawasm/build.sh).
fs.copyFileSync(path.join(here, "vendor", "lua51.wasm"), path.join(dist, "lua51.wasm"));
for (const f of fs.existsSync(path.join(here, "art")) ? fs.readdirSync(path.join(here, "art")) : []) {
	if (/\.(png|ttf)$/.test(f)) fs.copyFileSync(path.join(here, "art", f), path.join(dist, "art", f));
}
let total = 0;
for (const f of fs.readdirSync(dist, { recursive: true })) {
	const p = path.join(dist, f);
	if (fs.statSync(p).isFile()) total += fs.statSync(p).size;
}
console.log(`built sim/dist: add-on ${version}, ${addon.length} files, ${(total / 1048576).toFixed(1)} MB`);
