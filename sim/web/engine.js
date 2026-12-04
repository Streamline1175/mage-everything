// Mage Everything simulator: runs the add-on's real Lua files in Fengari
// (Lua in JavaScript), paints the UI they build on a canvas, and draws a
// small game world behind it.
//
// SimEngine.create({ canvas, bundle, art, onLog, onChat, onFrame }) -> engine
//   engine.boot({ scenario, secrets, saved, providers })   start (or restart)
//   engine.call(name, ...args)                              SIMAPI.<name>(...)
//   engine.reload()                                         /reload (keeps saved variables)
(function () {
	"use strict";
	const { lua, lauxlib, lualib, to_luastring, to_jsstring } = fengari;
	const W = 1600, H = 900;
	const RS = "\x1e", US = "\x1f";
	// Draw records carry integers: pixels in tenths, colours / alpha / coords in thousandths.
	const N = (v) => v / 10, C = (v) => v / 1000;
	const clipOf = (s) => s ? s.split(",").map((v) => v / 10) : null;

	// ---------------------------------------------------------------- Lua glue
	function jsstr(L, i) {
		const t = lua.lua_type(L, i);
		if (t === lua.LUA_TSTRING) return to_jsstring(lua.lua_tostring(L, i), undefined, undefined, true);
		if (t === lua.LUA_TNUMBER) return String(lua.lua_tonumber(L, i));
		if (t === lua.LUA_TBOOLEAN) return lua.lua_toboolean(L, i) ? "true" : "false";
		if (t === lua.LUA_TNIL || t === lua.LUA_TNONE) return null;
		return to_jsstring(lauxlib.luaL_tolstring(L, i)), lua.lua_pop(L, 1), "<" + lua.lua_typename(L, t) + ">";
	}
	function tojs(L, i) {
		const t = lua.lua_type(L, i);
		if (t === lua.LUA_TNUMBER) return lua.lua_tonumber(L, i);
		if (t === lua.LUA_TBOOLEAN) return lua.lua_toboolean(L, i);
		if (t === lua.LUA_TNIL || t === lua.LUA_TNONE) return null;
		if (t === lua.LUA_TSTRING) return to_jsstring(lua.lua_tostring(L, i), undefined, undefined, true);
		return "<" + to_jsstring(lua.lua_typename(L, t)) + ">";
	}
	function push(L, v) {
		if (v === null || v === undefined) lua.lua_pushnil(L);
		else if (typeof v === "number") lua.lua_pushnumber(L, v);
		else if (typeof v === "boolean") lua.lua_pushboolean(L, v);
		else lua.lua_pushstring(L, to_luastring(String(v)));
	}

	// Lua 5.1 behaviour on top of Fengari's 5.3 core.
	const SHIM = `
local _format, _floor, _ceil, _tostring = string.format, math.floor, math.ceil, tostring
loadstring = loadstring or load
unpack = unpack or table.unpack
table.getn = table.getn or function(t) return #t end
math.mod = math.mod or math.fmod
math.pow = math.pow or function(a, b) return a ^ b end
string.gfind = string.gfind or string.gmatch
math.type = nil
utf8 = nil
-- 5.1 casts the number for %d / %x / %c (truncating); 5.3 errors on fractions.
local needs = setmetatable({}, { __mode = "k" })
string.format = function(fmt, ...)
	local n = select("#", ...)
	if n == 0 or type(fmt) ~= "string" then return _format(fmt, ...) end
	local nd = needs[fmt]
	if nd == nil then nd = fmt:find("%%[-+ #0]*%d*%.?%d*[dixXocu]") ~= nil; needs[fmt] = nd end
	if not nd then return _format(fmt, ...) end
	local args = { ... }
	local i = 0
	for flags, conv in fmt:gmatch("%%([-+ #0]*%d*%.?%d*)([%a%%])") do
		if conv ~= "%" then
			i = i + 1
			local v = args[i]
			if (conv == "d" or conv == "i" or conv == "x" or conv == "X" or conv == "o" or conv == "c" or conv == "u") then
				if type(v) == "string" then v = tonumber(v) or v end
				if type(v) == "number" and v == v and v ~= 1/0 and v ~= -1/0 then args[i] = v >= 0 and _floor(v) or _ceil(v) end
			end
		end
	end
	return _format(fmt, unpack(args, 1, n))
end
tostring = function(v)
	if v == 1/0 then return "inf" elseif v == -1/0 then return "-inf" elseif v ~= v then return "nan" end
	return _tostring(v)
end
SIMHOST = {
	log = function(kind, text) SIMHOST_JSLOG(kind, _tostring(text)) end,
	error = function(e) SIMHOST_JSERROR(_tostring(e)) end,
	reload = function() SIMHOST_JSRELOAD() end,
}
`;

	// ---------------------------------------------------------------- fonts
	const FONT_FAMILY = { "frizqt__": "WowFriz", "arialn": "WowArialN", "skurri": "WowSkurri", "morpheus": "WowMorpheus" };
	function family(font) {
		const f = String(font || "").toLowerCase();
		for (const k in FONT_FAMILY) if (f.includes(k)) return FONT_FAMILY[k];
		return "WowFriz";
	}
	function cssFont(font, size, flags) { return `${Math.max(1, size).toFixed(2)}px ${family(font)}, "Arial Narrow", sans-serif`; }

	// What the client draws of a string: colour codes and link markup out,
	// textures as a square, escapes resolved.
	function plain(t) {
		t = String(t);
		if (t.indexOf("|") < 0) return t;
		return t.replace(/\|c[0-9a-fA-F]{8}/g, "").replace(/\|r/g, "").replace(/\|H.*?\|h/g, "").replace(/\|h/g, "")
			.replace(/\|T.*?\|t/g, "■").replace(/\|A.*?\|a/g, "■").replace(/\|n/g, "\n").replace(/\|\|/g, "|");
	}

	// ---------------------------------------------------------------- engine
	function create(opts) {
		const canvas = opts.canvas;
		const ctx = canvas.getContext("2d");
		const meas = document.createElement("canvas").getContext("2d");
		const bundle = opts.bundle;
		const art = opts.art || { map: {}, images: [] };
		const atlasNames = new Map();
		for (const line of (bundle.atlasNames || "").split("\n")) {
			const p = line.split("|");
			if (p.length === 3) atlasNames.set(p[0], [+p[1], +p[2]]);
		}
		const E = {
			L: null, ready: false, paused: false, saved: null, opts: {}, chatSeen: 0,
			missingArt: new Map(), world: [], drawList: "", fps: 0, tickMs: 0, drawMs: 0,
			highlight: null, mouse: { x: 0, y: 0 }, hoverGuid: null,
		};

		// Text measuring, shared by Lua (layout) and the painter, cached.
		const wcache = new Map();
		function textWidth(font, size, text) {
			const key = family(font) + "|" + size + "|" + text;
			let w = wcache.get(key);
			if (w === undefined) {
				meas.font = cssFont(font, size);
				w = meas.measureText(text).width;
				if (wcache.size > 20000) wcache.clear();
				wcache.set(key, w);
			}
			return w;
		}
		function wrapLines(font, size, text, width) {
			const out = [];
			for (const para of String(text).split("\n")) {
				if (width <= 0) { out.push(para); continue; }
				const words = para.split(/(\s+)/);
				let cur = "";
				for (const w of words) {
					if (w === "") continue;
					const next = cur + w;
					if (cur !== "" && !/^\s+$/.test(w) && textWidth(font, size, next.trimEnd()) > width + 0.5) {
						out.push(cur.trimEnd());
						cur = w;
						// A single word wider than the box breaks by letters.
						while (textWidth(font, size, cur) > width + 0.5 && cur.length > 1) {
							let k = cur.length - 1;
							while (k > 1 && textWidth(font, size, cur.slice(0, k)) > width) k--;
							out.push(cur.slice(0, k));
							cur = cur.slice(k);
						}
					} else cur = next;
				}
				out.push(cur.trimEnd());
			}
			return out;
		}

		function jsfn(fn) {
			return function (L) {
				const n = lua.lua_gettop(L);
				const args = [];
				for (let i = 1; i <= n; i++) args.push(tojs(L, i));
				let r;
				try { r = fn(...args); } catch (e) { console.error(e); r = undefined; }
				if (Array.isArray(r)) { r.forEach(v => push(L, v)); return r.length; }
				if (r === undefined) return 0;
				push(L, r);
				return 1;
			};
		}
		function setGlobal(name, fn) {
			lua.lua_pushjsfunction(E.L, jsfn(fn));
			lua.lua_setglobal(E.L, to_luastring(name));
		}
		function run(src, name) {
			const L = E.L;
			if (lauxlib.luaL_loadbuffer(L, to_luastring(src), null, to_luastring("@" + name)) !== 0) {
				const err = jsstr(L, -1); lua.lua_pop(L, 1);
				throw new Error(name + ": " + err);
			}
			if (lua.lua_pcall(L, 0, 0, 0) !== 0) {
				const err = jsstr(L, -1); lua.lua_pop(L, 1);
				throw new Error(name + ": " + err);
			}
		}

		// SIMAPI.<name>(...) -> array of results (strings, numbers, booleans).
		E.call = function (name, ...args) {
			const L = E.L;
			if (!L) return [];
			const top = lua.lua_gettop(L);
			lua.lua_getglobal(L, to_luastring("SIMAPI"));
			lua.lua_getfield(L, -1, to_luastring(name));
			if (lua.lua_type(L, -1) !== lua.LUA_TFUNCTION) { lua.lua_settop(L, top); throw new Error("no SIMAPI." + name); }
			for (const a of args) push(L, a);
			const st = lua.lua_pcall(L, args.length, lua.LUA_MULTRET, 0);
			const res = [];
			if (st !== 0) {
				const err = jsstr(L, -1);
				lua.lua_settop(L, top);
				log("error", "SIMAPI." + name + ": " + err);
				return res;
			}
			for (let i = top + 2; i <= lua.lua_gettop(L); i++) res.push(tojs(L, i));
			lua.lua_settop(L, top);
			return res;
		};
		E.call1 = (name, ...a) => E.call(name, ...a)[0];
		E.eval = (code) => E.call1("Eval", code);

		function log(kind, text) { if (opts.onLog) opts.onLog(kind, text); }

		// Starts a fresh Lua world and boots the add-on into it.
		E.boot = function (o) {
			o = Object.assign({}, E.opts, o || {});
			E.opts = o;
			const t0 = performance.now();
			E.ready = false;
			E.L = lauxlib.luaL_newstate();
			lualib.luaL_openlibs(E.L);
			setGlobal("SIMHOST_JSLOG", (k, t) => log(k, t));
			setGlobal("SIMHOST_JSERROR", (e) => log("lua-error", e));
			setGlobal("SIMHOST_JSRELOAD", () => setTimeout(() => E.reload(), 0));
			setGlobal("SIMHOST_MEASURE", (font, size, text) => textWidth(font, size, text));
			setGlobal("SIMHOST_LINES", (font, size, text, width) => wrapLines(font, size, text, width).length);
			setGlobal("SIMHOST_ATLAS", (name) => { const a = atlasNames.get(String(name)); return a ? [a[0], a[1]] : [null]; });
			run(SHIM, "shim");
			run(bundle.data, "data.lua");
			for (const [name, src] of bundle.sim.slice(0, 4)) run(src, "sim/" + name);
			run("SIMWORLD.installAPI()", "install");
			for (const [name, src] of bundle.sim.slice(4)) run(src, "sim/" + name);
			run("SIMUI.SetMeasure(SIMHOST_MEASURE, SIMHOST_LINES)", "measure");
			// The add-on's files, in TOC order, as one Lua table of {name, source}.
			const L = E.L;
			lua.lua_getglobal(L, to_luastring("SIMAPI"));
			lua.lua_getfield(L, -1, to_luastring("Boot"));
			lua.lua_createtable(L, 0, 6);
			lua.lua_createtable(L, bundle.addon.length, 0);
			bundle.addon.forEach(([name, src], i) => {
				lua.lua_createtable(L, 2, 0);
				push(L, name); lua.lua_rawseti(L, -2, 1);
				push(L, src); lua.lua_rawseti(L, -2, 2);
				lua.lua_rawseti(L, -2, i + 1);
			});
			lua.lua_setfield(L, -2, to_luastring("files"));
			const field = (k, v) => { if (v !== undefined && v !== null) { push(L, v); lua.lua_setfield(L, -2, to_luastring(k)); } };
			field("scenario", o.scenario || "free");
			field("secrets", o.secrets);
			field("saved", o.saved);
			field("version", bundle.version);
			field("reload", o.reload ? true : null);
			if (o.providers) {
				lua.lua_createtable(L, 0, 4);
				for (const k in o.providers) { push(L, !!o.providers[k]); lua.lua_setfield(L, -2, to_luastring(k)); }
				lua.lua_setfield(L, -2, to_luastring("providers"));
			}
			if (lua.lua_pcall(L, 1, 1, 0) !== 0) log("error", "Boot: " + jsstr(L, -1));
			lua.lua_settop(L, 0);
			E.chatSeen = 0;
			E.ready = true;
			log("sim", `booted in ${Math.round(performance.now() - t0)} ms`);
			return E;
		};
		// /reload: saved variables survive, everything else starts again.
		E.reload = function () {
			const saved = E.call1("SaveVariables");
			E.saved = saved;
			if (opts.onSave) opts.onSave(saved);
			E.boot({ saved, reload: true, scenario: "free" });
		};

		// ------------------------------------------------------------ painter
		function artFor(file) {
			let k = String(file).trim();
			const m = k.match(/^(?:fileid:)?(\d+)$/i);
			if (m) k = "fid:" + m[1];
			else if (k.toLowerCase().startsWith("atlas:")) k = k.toLowerCase();
			else k = k.toLowerCase().replace(/\\/g, "/").replace(/\.(blp|tga|png)$/, "");
			const a = art.map[k];
			if (!a) { E.missingArt.set(k, (E.missingArt.get(k) || 0) + 1); return null; }
			return a;
		}
		const tintCache = new Map();
		function tinted(a, sx, sy, sw, sh, r, g, b, desat) {
			const key = `${a[0]}|${sx}|${sy}|${sw}|${sh}|${r.toFixed(2)}|${g.toFixed(2)}|${b.toFixed(2)}|${desat}`;
			let c = tintCache.get(key);
			if (c) return c;
			c = document.createElement("canvas");
			c.width = Math.max(1, Math.round(sw)); c.height = Math.max(1, Math.round(sh));
			const x = c.getContext("2d");
			if (desat) x.filter = "grayscale(1)";
			x.drawImage(art.images[a[0]], sx, sy, sw, sh, 0, 0, c.width, c.height);
			x.filter = "none";
			if (r < 0.999 || g < 0.999 || b < 0.999) {
				x.globalCompositeOperation = "multiply";
				x.fillStyle = `rgb(${r * 255},${g * 255},${b * 255})`;
				x.fillRect(0, 0, c.width, c.height);
				x.globalCompositeOperation = "destination-in";
				x.drawImage(art.images[a[0]], sx, sy, sw, sh, 0, 0, c.width, c.height);
			}
			if (tintCache.size > 600) tintCache.delete(tintCache.keys().next().value);
			tintCache.set(key, c);
			return c;
		}
		function withClip(clip, fn) {
			if (!clip) return fn();
			const c = clip;
			ctx.save();
			ctx.beginPath(); ctx.rect(c[0], c[1], c[2], c[3]); ctx.clip();
			fn();
			ctx.restore();
		}
		const BLEND = { ADD: "lighter", MOD: "multiply", ALPHAKEY: "source-over", BLEND: "source-over", DISABLE: "source-over" };
		function paintTexture(f) {
			const x = N(f[1]), y = N(f[2]), w = N(f[3]), h = N(f[4]), alpha = C(f[5]), kind = f[6], data = f[7], circle = f[8] === "1", clip = clipOf(f[9]);
			withClip(clip, () => {
				ctx.save();
				if (circle) { ctx.beginPath(); ctx.ellipse(x + w / 2, y + h / 2, w / 2, h / 2, 0, 0, Math.PI * 2); ctx.clip(); }
				if (kind === "c") {
					const c = data.split(",").map(C);
					ctx.globalAlpha = alpha * c[3];
					ctx.fillStyle = `rgb(${c[0] * 255},${c[1] * 255},${c[2] * 255})`;
					ctx.fillRect(x, y, w, h);
				} else if (kind === "g") {
					const g = data.split(",");
					const v = g.slice(1).map(C);
					const grad = g[0] === "HORIZONTAL" ? ctx.createLinearGradient(x, 0, x + w, 0) : ctx.createLinearGradient(0, y + h, 0, y);
					grad.addColorStop(0, `rgba(${v[0] * 255},${v[1] * 255},${v[2] * 255},${v[3]})`);
					grad.addColorStop(1, `rgba(${v[4] * 255},${v[5] * 255},${v[6] * 255},${v[7]})`);
					ctx.globalAlpha = alpha;
					ctx.fillStyle = grad;
					ctx.fillRect(x, y, w, h);
				} else if (kind === "f") {
					const p = data.split(",");
					const a = artFor(p[0]);
					const l = C(p[1]), r = C(p[2]), t = C(p[3]), b = C(p[4]);
					const vr = C(p[5]), vg = C(p[6]), vb = C(p[7]), va = C(p[8]), blend = p[9], desat = p[10] === "1", rot = C(p[11]);
					ctx.globalAlpha = alpha * va;
					ctx.globalCompositeOperation = BLEND[blend] || "source-over";
					if (!a && p[0].startsWith("sim:")) {
						paintSimTexture(p[0], x, y, w, h, vr, vg, vb);
					} else if (!a) {
						// No art for this file: a faint tinted box, so layout stays visible.
						ctx.globalAlpha = alpha * va * 0.35;
						ctx.fillStyle = `rgb(${vr * 160},${vg * 160},${vb * 160})`;
						ctx.fillRect(x, y, w, h);
					} else {
						const cl = (v) => Math.min(1, Math.max(0, v));
						const sx = a[1] + cl(Math.min(l, r)) * a[3], sy = a[2] + cl(Math.min(t, b)) * a[4];
						const sw = Math.max(0.5, Math.abs(cl(r) - cl(l)) * a[3]), sh = Math.max(0.5, Math.abs(cl(b) - cl(t)) * a[4]);
						const plainColor = vr > 0.999 && vg > 0.999 && vb > 0.999 && !desat;
						const src = plainColor ? null : tinted(a, sx, sy, sw, sh, vr, vg, vb, desat);
						ctx.translate(x + w / 2, y + h / 2);
						if (rot) ctx.rotate(-rot);
						ctx.scale(l > r ? -1 : 1, t > b ? -1 : 1);
						if (src) ctx.drawImage(src, -w / 2, -h / 2, w, h);
						else ctx.drawImage(art.images[a[0]], sx, sy, sw, sh, -w / 2, -h / 2, w, h);
					}
				}
				ctx.restore();
			});
		}

		// The sim's own stand-ins for art the client draws in C (minimap, rings).
		function paintSimTexture(name, x, y, w, h, r, g, b) {
			const cx = x + w / 2, cy = y + h / 2;
			if (name === "sim:minimap") {
				const gr = ctx.createRadialGradient(cx - w * 0.15, cy - h * 0.2, 2, cx, cy, w / 2);
				gr.addColorStop(0, "#6f8a4a"); gr.addColorStop(0.7, "#4a6532"); gr.addColorStop(1, "#2c3f1f");
				ctx.fillStyle = gr;
				ctx.beginPath(); ctx.ellipse(cx, cy, w / 2, h / 2, 0, 0, Math.PI * 2); ctx.fill();
				ctx.strokeStyle = "rgba(210,190,140,0.55)"; ctx.lineWidth = 2;
				ctx.beginPath(); ctx.moveTo(x + w * 0.1, cy + h * 0.2); ctx.quadraticCurveTo(cx, cy - h * 0.1, x + w * 0.92, cy - h * 0.25); ctx.stroke();
				ctx.fillStyle = "rgba(60,110,170,0.8)";
				ctx.beginPath(); ctx.ellipse(x + w * 0.72, y + h * 0.72, w * 0.14, h * 0.09, 0.4, 0, Math.PI * 2); ctx.fill();
				ctx.fillStyle = "#ffd94a";
				ctx.beginPath(); ctx.moveTo(cx, cy - 6); ctx.lineTo(cx + 4, cy + 4); ctx.lineTo(cx, cy + 2); ctx.lineTo(cx - 4, cy + 4); ctx.closePath(); ctx.fill();
			} else if (name === "sim:ring") {
				ctx.strokeStyle = `rgb(${r * 200 + 40},${g * 180 + 40},${b * 120 + 30})`;
				ctx.lineWidth = Math.max(2, w * 0.08);
				ctx.beginPath(); ctx.ellipse(cx, cy, w / 2 - ctx.lineWidth / 2, h / 2 - ctx.lineWidth / 2, 0, 0, Math.PI * 2); ctx.stroke();
			}
		}

		// Rich text: |cAARRGGBB colours, |r, |T textures |t, |A atlases |a, links.
		function runsOf(text, base) {
			const runs = [];
			let color = base, i = 0, buf = "";
			const flush = () => { if (buf) { runs.push({ t: buf, c: color }); buf = ""; } };
			while (i < text.length) {
				const ch = text[i];
				if (ch === "|" && i + 1 < text.length) {
					const n = text[i + 1];
					if (n === "c" && /^[0-9a-fA-F]{8}$/.test(text.substr(i + 2, 8))) {
						flush(); const hx = text.substr(i + 4, 6); color = "#" + hx; i += 10; continue;
					}
					if (n === "r") { flush(); color = base; i += 2; continue; }
					if (n === "H") { const e = text.indexOf("|h", i + 2); if (e >= 0) { i = e + 2; continue; } }
					if (n === "h") { i += 2; continue; }
					if (n === "n") { buf += "\n"; i += 2; continue; }
					if (n === "|") { buf += "|"; i += 2; continue; }
					if (n === "T" || n === "A") {
						const end = text.indexOf(n === "T" ? "|t" : "|a", i + 2);
						if (end >= 0) {
							flush();
							const spec = text.slice(i + 2, end).split(":");
							runs.push({ icon: n === "A" ? "atlas:" + spec[0] : spec[0], h: +spec[1] || 0, w: +spec[2] || +spec[1] || 0, coords: spec.length >= 9 ? spec.slice(5, 9).map(Number) : null, sw: +spec[5] || 0, shh: +spec[6] || 0 });
							i = end + 2; continue;
						}
					}
				}
				buf += ch; i++;
			}
			flush();
			return runs;
		}
		// Splits runs into lines that fit `width` (wrap) or one line.
		function layoutRuns(runs, font, size, width, wrap) {
			const lines = [[]];
			let lw = 0;
			const iconW = (r) => (r.w || size);
			const pushAtom = (atom, w) => { lines[lines.length - 1].push(atom); lw += w; };
			for (const r of runs) {
				if (r.icon) {
					const w = iconW(r) * (size / Math.max(1, size)) || size;
					if (wrap && width > 0 && lw > 0 && lw + w > width + 0.5) { lines.push([]); lw = 0; }
					pushAtom(r, w);
					continue;
				}
				const parts = r.t.split(/(\n|\s+)/);
				for (const part of parts) {
					if (part === "") continue;
					if (part === "\n") { lines.push([]); lw = 0; continue; }
					const w = textWidth(font, size, part);
					const space = /^\s+$/.test(part);
					if (wrap && width > 0 && !space && lw > 0 && lw + w > width + 0.5) { lines.push([]); lw = 0; }
					if (space && lw === 0) continue;
					pushAtom({ t: part, c: r.c }, w);
				}
			}
			return lines.map((l) => { while (l.length && l[l.length - 1].t && /^\s+$/.test(l[l.length - 1].t)) l.pop(); return l; });
		}
		function lineWidth(line, font, size) {
			let w = 0;
			for (const a of line) w += a.icon ? (a.w || size) : textWidth(font, size, a.t);
			return w;
		}
		function paintText(f) {
			const x = N(f[1]), y = N(f[2]), w = N(f[3]), h = N(f[4]), alpha = C(f[5]), text = f[6], font = f[7], size = N(f[8]), flags = f[9] || "";
			const base = `rgb(${C(f[10]) * 255},${C(f[11]) * 255},${C(f[12]) * 255})`;
			const jh = f[13], jv = f[14], wrap = f[15] === "1", shadow = f[16], maxLines = +f[17], clip = clipOf(f[18]);
			if (!text || size <= 0.5) return;
			withClip(clip, () => {
				ctx.save();
				ctx.globalAlpha = alpha;
				ctx.font = cssFont(font, size, flags);
				ctx.textBaseline = "alphabetic";
				let lines = layoutRuns(runsOf(text, base), font, size, w, wrap);
				if (maxLines > 0 && lines.length > maxLines) lines = lines.slice(0, maxLines);
				const lh = size * 1.15;
				// Single line wider than its box: the client cuts it with "...".
				if (lines.length === 1 && w > 0 && lineWidth(lines[0], font, size) > w + 1) {
					const l = lines[0];
					while (l.length && lineWidth(l, font, size) + textWidth(font, size, "...") > w) {
						const last = l[l.length - 1];
						if (last.t && last.t.length > 1) last.t = last.t.slice(0, -1); else l.pop();
					}
					l.push({ t: "...", c: l.length ? l[l.length - 1].c : base });
				}
				const total = lines.length * lh;
				let ty = jv === "TOP" ? y : jv === "BOTTOM" ? y + h - total : y + (h - total) / 2;
				const outline = /THICKOUTLINE/.test(flags) ? 3 : /OUTLINE/.test(flags) ? 1.6 : 0;
				const sh = shadow ? shadow.split(",").map(N) : null;
				for (const line of lines) {
					const lw = lineWidth(line, font, size);
					let tx = jh === "LEFT" ? x : jh === "RIGHT" ? x + w - lw : x + (w - lw) / 2;
					const by = ty + size * 0.92;
					for (const a of line) {
						if (a.icon) {
							const iw = a.w || size, ih = a.h || size;
							const art_ = artFor(a.icon);
							if (art_) {
								let sx = art_[1], sy = art_[2], sw = art_[3], shh = art_[4];
								if (a.coords && a.sw && a.shh) { sx += a.coords[0] / a.sw * art_[3]; sy += a.coords[2] / a.shh * art_[4]; sw = (a.coords[1] - a.coords[0]) / a.sw * art_[3]; shh = (a.coords[3] - a.coords[2]) / a.shh * art_[4]; }
								ctx.drawImage(art.images[art_[0]], sx, sy, sw, shh, tx, ty + (lh - ih) / 2, iw, ih);
							}
							tx += iw;
							continue;
						}
						if (sh) { ctx.fillStyle = "rgba(0,0,0,0.85)"; ctx.fillText(a.t, tx + sh[0], by + sh[1]); }
						if (outline) { ctx.lineWidth = outline * 2; ctx.strokeStyle = "rgba(0,0,0,0.9)"; ctx.lineJoin = "round"; ctx.strokeText(a.t, tx, by); }
						ctx.fillStyle = a.c;
						ctx.fillText(a.t, tx, by);
						tx += textWidth(font, size, a.t);
					}
					ty += lh;
				}
				ctx.restore();
			});
		}
		function paintCooldown(f) {
			const x = N(f[1]), y = N(f[2]), w = N(f[3]), h = N(f[4]), alpha = C(f[5]), p = f[6] / 10000, reverse = f[7] === "1";
			const c = f[8].split(",").map(C), num = f[9], noSwipe = f[10] === "1";
			ctx.save();
			ctx.globalAlpha = alpha;
			if (!noSwipe) {
				ctx.beginPath(); ctx.rect(x, y, w, h); ctx.clip();
				const cx = x + w / 2, cy = y + h / 2, R = Math.hypot(w, h);
				const start = -Math.PI / 2 + Math.PI * 2 * p;
				ctx.beginPath(); ctx.moveTo(cx, cy);
				if (!reverse) ctx.arc(cx, cy, R, start, Math.PI * 1.5);
				else ctx.arc(cx, cy, R, -Math.PI / 2, start);
				ctx.closePath();
				ctx.fillStyle = `rgba(${c[0] * 255},${c[1] * 255},${c[2] * 255},${c[3]})`;
				ctx.fill();
			}
			if (num) {
				const n = +num;
				const t = n >= 3600 ? Math.ceil(n / 3600) + "h" : n >= 60 ? Math.ceil(n / 60) + "m" : String(n);
				const size = Math.max(9, Math.min(w, h) * 0.45);
				ctx.font = cssFont("Fonts\\FRIZQT__.TTF", size);
				ctx.textAlign = "center"; ctx.textBaseline = "middle";
				ctx.lineWidth = 3; ctx.strokeStyle = "black"; ctx.strokeText(t, x + w / 2, y + h / 2);
				ctx.fillStyle = n <= 5 ? "#ff4040" : "white"; ctx.fillText(t, x + w / 2, y + h / 2);
			}
			ctx.restore();
		}
		function paintEdit(f) {
			const x = N(f[1]), y = N(f[2]), w = N(f[3]), h = N(f[4]), alpha = C(f[5]), text = f[6], font = f[7], size = N(f[8]);
			const focused = f[12] === "1";
			ctx.save();
			ctx.globalAlpha = alpha;
			ctx.beginPath(); ctx.rect(x, y, w, h); ctx.clip();
			ctx.font = cssFont(font, size);
			ctx.textBaseline = "middle";
			ctx.fillStyle = `rgb(${C(f[9]) * 255},${C(f[10]) * 255},${C(f[11]) * 255})`;
			const tw = textWidth(font, size, text);
			const off = Math.max(0, tw - w + 4);
			ctx.fillText(text, x + 2 - off, y + h / 2);
			if (focused && (performance.now() % 1000) < 550) ctx.fillRect(x + 3 + tw - off, y + h / 2 - size * 0.55, 1.2, size * 1.1);
			ctx.restore();
		}

		// ------------------------------------------------------------ world
		const ZONE_LOOK = {
			default: { sky: ["#3b5f8a", "#a9c4d8"], ground: ["#4d6b34", "#2d4220"] },
			party: { sky: ["#141018", "#2a2430"], ground: ["#3a3436", "#1f1b1d"] },
			raid: { sky: ["#141018", "#2a2430"], ground: ["#3a3436", "#1f1b1d"] },
			city: { sky: ["#25202c", "#4b4256"], ground: ["#47463f", "#2d2c27"] },
		};
		let groundPhase = 0, turnPhase = 0;
		function paintWorld(dt) {
			const z = E.zone || [];
			const inst = z[3] || "";
			const city = /undercity|orgrimmar|stormwind|ironforge|dalaran/i.test(z[1] || "");
			const look = ZONE_LOOK[inst] || (city ? ZONE_LOOK.city : ZONE_LOOK.default);
			const HZ = 250;
			let g = ctx.createLinearGradient(0, 0, 0, HZ);
			g.addColorStop(0, look.sky[0]); g.addColorStop(1, look.sky[1]);
			ctx.fillStyle = g; ctx.fillRect(0, 0, W, HZ);
			g = ctx.createLinearGradient(0, HZ, 0, H);
			g.addColorStop(0, look.ground[1]); g.addColorStop(1, look.ground[0]);
			ctx.fillStyle = g; ctx.fillRect(0, HZ, W, H - HZ);
			// Distant hills.
			ctx.fillStyle = "rgba(20,30,25,0.35)";
			ctx.beginPath(); ctx.moveTo(0, HZ);
			for (let i = 0; i <= 32; i++) { const xx = i * 50; ctx.lineTo(xx, HZ - 18 - 22 * Math.abs(Math.sin(i * 1.7 + turnPhase * 0.3)) - 10 * Math.sin(i * 0.6)); }
			ctx.lineTo(W, HZ); ctx.fill();
			// Ground lines that move while you walk.
			if (z[6] === "1") groundPhase += dt * 6;
			ctx.strokeStyle = "rgba(255,255,255,0.05)"; ctx.lineWidth = 1;
			for (let i = 0; i < 14; i++) {
				const d = ((i + (groundPhase % 1)) * 4.5);
				const yy = HZ + 6200 / (d + 14) - 6200 / 1e9;
				if (yy > HZ + 2) { ctx.beginPath(); ctx.moveTo(0, yy); ctx.lineTo(W, yy); ctx.stroke(); }
			}
			for (let i = -12; i <= 12; i++) {
				ctx.beginPath(); ctx.moveTo(W / 2 + i * 14 + turnPhase * 20, HZ); ctx.lineTo(W / 2 + i * 260 + turnPhase * 300, H); ctx.stroke();
			}
			// Creatures, far to near.
			const units = E.world.filter(r => r[0] === "U").sort((a, b) => (+a[3]) - (+b[3]));
			for (const u of units) paintUnit(u);
			// You (seen from behind).
			paintPlayer(z);
			for (const fl of E.world) if (fl[0] === "F") {
				ctx.save();
				ctx.globalAlpha = Math.max(0, +fl[7]);
				const crit = fl[4] === "1";
				const size = crit ? 34 : 24;
				ctx.font = `bold ${size}px WowFriz, sans-serif`;
				ctx.textAlign = "center";
				ctx.lineWidth = 4; ctx.strokeStyle = "black";
				ctx.strokeText(fl[3], +fl[1], +fl[2]);
				const SC = { fire: "#ff8a2a", frost: "#7fd4ff", arcane: "#ff8cff", heal: "#4cff6a" };
				ctx.fillStyle = SC[fl[5]] || "#ffffff";
				ctx.fillText(fl[3], +fl[1], +fl[2]);
				ctx.restore();
			}
		}
		const BODY = { Beast: "#8a6a45", Humanoid: "#7d5a4a", Elemental: "#6a7fa8", Undead: "#7a8a70" };
		function paintUnit(u) {
			const guid = u[1], x = +u[2], y = +u[3], f = +u[4], hostile = u[6] === "1", alive = u[7] === "1", target = u[8] === "1";
			const kind = u[9], creature = u[10], lootable = u[11] === "1", sheep = u[12] === "1", rooted = u[13] === "1", casting = u[14] === "1";
			const elite = u[15] === "1", size = +u[16] || 1, hp = +u[18], node = u[20];
			const s = f * size;
			const hover = E.hoverGuid === guid;
			ctx.save();
			// Shadow and selection ring.
			ctx.fillStyle = "rgba(0,0,0,0.35)";
			ctx.beginPath(); ctx.ellipse(x, y, 0.9 * s, 0.28 * s, 0, 0, Math.PI * 2); ctx.fill();
			if (target || hover) {
				ctx.strokeStyle = hostile ? (target ? "#ff3b30" : "rgba(255,80,60,0.6)") : (target ? "#3bd16f" : "rgba(80,220,120,0.6)");
				ctx.lineWidth = Math.max(1.5, s * 0.06);
				ctx.beginPath(); ctx.ellipse(x, y, 1.05 * s, 0.34 * s, 0, 0, Math.PI * 2); ctx.stroke();
			}
			if (rooted) {
				ctx.strokeStyle = "rgba(170,230,255,0.85)"; ctx.lineWidth = Math.max(1, s * 0.05);
				ctx.beginPath(); ctx.ellipse(x, y, 0.7 * s, 0.2 * s, 0, 0, Math.PI * 2); ctx.stroke();
			}
			if (kind === "node") {
				// A herb: a few leaves and a flower.
				ctx.fillStyle = "#2f7a2f";
				for (let i = 0; i < 5; i++) { ctx.beginPath(); ctx.ellipse(x + (i - 2) * 0.18 * s, y - 0.25 * s, 0.1 * s, 0.32 * s, (i - 2) * 0.35, 0, Math.PI * 2); ctx.fill(); }
				ctx.fillStyle = "#d9364a"; ctx.beginPath(); ctx.arc(x, y - 0.6 * s, 0.14 * s, 0, Math.PI * 2); ctx.fill();
				ctx.fillStyle = "rgba(255,240,150,0.25)"; ctx.beginPath(); ctx.arc(x, y - 0.4 * s, 0.6 * s, 0, Math.PI * 2); ctx.fill();
				ctx.restore(); return;
			}
			const lean = alive ? 0 : 1;
			if (!alive) ctx.globalAlpha = 0.75;
			if (sheep) {
				ctx.fillStyle = "#f4f1ea";
				ctx.beginPath(); ctx.ellipse(x, y - 0.45 * s, 0.6 * s, 0.38 * s, 0, 0, Math.PI * 2); ctx.fill();
				ctx.beginPath(); ctx.ellipse(x + 0.55 * s, y - 0.65 * s, 0.22 * s, 0.18 * s, 0, 0, Math.PI * 2); ctx.fillStyle = "#3a3330"; ctx.fill();
				ctx.restore(); return;
			}
			const body = kind === "npc" ? "#5a6f9a" : (BODY[creature] || "#7d5a4a");
			ctx.translate(x, y);
			if (lean) ctx.rotate(Math.PI / 2 * 0.95);
			if (creature === "Beast") {
				ctx.fillStyle = body;
				ctx.beginPath(); ctx.ellipse(0, -0.55 * s, 0.75 * s, 0.32 * s, 0, 0, Math.PI * 2); ctx.fill();
				ctx.beginPath(); ctx.ellipse(0.7 * s, -0.8 * s, 0.25 * s, 0.22 * s, 0, 0, Math.PI * 2); ctx.fill();
				ctx.fillRect(-0.55 * s, -0.4 * s, 0.12 * s, 0.4 * s); ctx.fillRect(0.4 * s, -0.4 * s, 0.12 * s, 0.4 * s);
			} else {
				const hh = 2.0 * s;
				const g = ctx.createLinearGradient(0, -hh, 0, 0);
				g.addColorStop(0, body); g.addColorStop(1, "#2a2220");
				ctx.fillStyle = g;
				ctx.beginPath();
				ctx.moveTo(-0.38 * s, 0); ctx.lineTo(-0.3 * s, -0.95 * hh * 0.6); ctx.quadraticCurveTo(0, -hh * 0.82, 0.3 * s, -0.95 * hh * 0.6); ctx.lineTo(0.38 * s, 0); ctx.closePath(); ctx.fill();
				ctx.fillStyle = "#d8b99a";
				if (creature === "Undead") ctx.fillStyle = "#b8c4a8";
				ctx.beginPath(); ctx.arc(0, -hh * 0.88, 0.2 * s, 0, Math.PI * 2); ctx.fill();
				if (elite) { ctx.strokeStyle = "#e8c35a"; ctx.lineWidth = Math.max(1, s * 0.05); ctx.stroke(); }
				if (casting && alive) {
					ctx.fillStyle = "rgba(190,120,255,0.55)";
					ctx.beginPath(); ctx.arc(0.45 * s, -hh * 0.6, 0.18 * s + Math.sin(performance.now() / 90) * 0.04 * s, 0, Math.PI * 2); ctx.fill();
				}
			}
			ctx.restore();
			if (lootable && !alive) {
				ctx.save();
				const t = performance.now() / 300;
				ctx.fillStyle = `rgba(255,215,90,${0.35 + 0.25 * Math.sin(t)})`;
				for (let i = 0; i < 6; i++) { ctx.beginPath(); ctx.arc(x + Math.cos(t + i) * 0.6 * s, y - 0.3 * s + Math.sin(t * 1.3 + i) * 0.15 * s, Math.max(1.5, 0.06 * s), 0, Math.PI * 2); ctx.fill(); }
				ctx.restore();
			}
		}
		function paintPlayer(z) {
			const x = W / 2, y = 812, s = 46;
			ctx.save();
			ctx.fillStyle = "rgba(0,0,0,0.35)";
			ctx.beginPath(); ctx.ellipse(x, y, 0.9 * s, 0.25 * s, 0, 0, Math.PI * 2); ctx.fill();
			const bob = z[6] === "1" ? Math.sin(performance.now() / 120) * 2 : 0;
			const g = ctx.createLinearGradient(0, y - 2.2 * s, 0, y);
			g.addColorStop(0, "#5b3f8f"); g.addColorStop(1, "#24173a");
			ctx.fillStyle = g;
			ctx.beginPath();
			ctx.moveTo(x - 0.55 * s, y); ctx.lineTo(x - 0.36 * s, y - 1.55 * s + bob); ctx.quadraticCurveTo(x, y - 1.85 * s + bob, x + 0.36 * s, y - 1.55 * s + bob); ctx.lineTo(x + 0.55 * s, y); ctx.closePath(); ctx.fill();
			// Hood.
			ctx.fillStyle = "#3d2a62";
			ctx.beginPath(); ctx.ellipse(x, y - 1.8 * s + bob, 0.26 * s, 0.3 * s, 0, 0, Math.PI * 2); ctx.fill();
			// Staff.
			ctx.strokeStyle = "#7a5530"; ctx.lineWidth = 4;
			ctx.beginPath(); ctx.moveTo(x + 0.6 * s, y - 0.1 * s); ctx.lineTo(x + 0.75 * s, y - 2.3 * s + bob); ctx.stroke();
			ctx.fillStyle = z[4] === "1" ? "rgba(255,120,60,0.9)" : "rgba(120,200,255,0.9)";
			ctx.beginPath(); ctx.arc(x + 0.76 * s, y - 2.36 * s + bob, 6, 0, Math.PI * 2); ctx.fill();
			if (z[5] !== "1") { ctx.fillStyle = "rgba(10,10,20,0.55)"; ctx.fillRect(0, 0, W, H); }
			if (z[7] === "1") {
				ctx.fillStyle = "rgba(255,255,255,0.75)"; ctx.font = "20px WowFriz, sans-serif"; ctx.textAlign = "center";
				ctx.fillText("Flying...", W / 2, 320);
			}
			ctx.restore();
		}
		function unitAt(x, y) {
			let best = null;
			for (const u of E.world) {
				if (u[0] !== "U") continue;
				const ux = +u[2], uy = +u[3], s = +u[4] * (+u[16] || 1);
				if (x > ux - 0.9 * s && x < ux + 0.9 * s && y > uy - 2.3 * s && y < uy + 0.3 * s) {
					if (!best || uy > +best[3]) best = u;
				}
			}
			return best;
		}

		// ------------------------------------------------------------ frame
		// Lays the UI out in Lua (expensive) and keeps the result.
		E.layout = function () {
			const t0 = performance.now();
			E.drawList = E.call1("Draw") || "";
			E.drawRecs = E.drawList ? E.drawList.split(RS).map((r) => r.split(US)) : [];
			const wl = E.call1("World") || "";
			E.world = wl ? wl.split(RS).map(r => r.split(US)) : [];
			E.zone = E.world.find(r => r[0] === "Z");
			E.layoutMs = performance.now() - t0;
		};
		E.paint = function (dt, relayout = true) {
			const t0 = performance.now();
			if (relayout || !E.drawRecs) E.layout();
			ctx.setTransform(canvas.width / W, 0, 0, canvas.height / H, 0, 0);
			ctx.globalAlpha = 1; ctx.globalCompositeOperation = "source-over";
			paintWorld(dt);
			if (E.drawRecs) {
				for (const f of E.drawRecs) {
					switch (f[0]) {
						case "T": paintTexture(f); break;
						case "S": paintText(f); break;
						case "D": paintCooldown(f); break;
						case "E": paintEdit(f); break;
					}
				}
			}
			if (E.highlight) {
				const r = E.highlight;
				ctx.save();
				ctx.strokeStyle = "#ff2fd0"; ctx.lineWidth = 2.5; ctx.setLineDash([6, 4]);
				ctx.strokeRect(r[0] - 2, r[1] - 2, r[2] + 4, r[3] + 4);
				ctx.restore();
			}
			E.drawMs = performance.now() - t0;
		};
		E.step = function (dt, relayout = true) {
			if (!E.ready) return;
			const t0 = performance.now();
			if (!E.paused) E.call("Tick", dt);
			E.tickMs = performance.now() - t0;
			E.paint(dt, relayout);
			if (opts.onChat) {
				const r = E.call("Chat", E.chatSeen);
				if (r[0]) opts.onChat(r[0].split(RS).map(x => { const p = x.split(US); return { text: p[0], color: p[1] }; }));
				E.chatSeen = r[1] || E.chatSeen;
			}
		};
		// The game and the add-on run in steps of about 50 ms (20 per second,
		// fewer if a step takes longer); the world is repainted every frame.
		let last = 0, running = false, frames = 0, fpsAt = 0, acc = 0, lastLayout = 0;
		const STEP = 0.05;
		function loop(ts) {
			if (!running) return;
			const dt = last ? Math.min(0.25, (ts - last) / 1000) : 0.016;
			last = ts;
			acc += dt;
			try {
				if (acc >= STEP) {
					// UI layout costs the most: redo it at most every 100 ms.
					const relayout = ts - lastLayout >= 95;
					if (relayout) lastLayout = ts;
					E.step(Math.min(acc, 0.2), relayout); acc = 0; frames++;
				} else E.paint(dt, false);
			} catch (e) { log("error", String(e && e.stack || e)); }
			if (ts - fpsAt > 1000) { E.fps = frames * 1000 / (ts - fpsAt); frames = 0; fpsAt = ts; if (opts.onFrame) opts.onFrame(E); }
			requestAnimationFrame(loop);
		}
		E.start = function () { if (!running) { running = true; last = 0; requestAnimationFrame(loop); } };
		E.stop = function () { running = false; };
		// Advance the sim without painting every step (runner, fast-forward).
		E.advance = function (seconds, step = 0.05) {
			let t = 0;
			while (t < seconds) { E.call("Tick", step); t += step; }
			E.paint(step);
		};

		// ------------------------------------------------------------ input
		function toUI(ev) {
			const r = canvas.getBoundingClientRect();
			return { x: (ev.clientX - r.left) / r.width * W, y: (ev.clientY - r.top) / r.height * H };
		}
		function mods(ev) { E.call("Mods", ev.shiftKey, ev.ctrlKey, ev.altKey); }
		const BTN = ["LeftButton", "MiddleButton", "RightButton", "Button4", "Button5"];
		let downOnWorld = null;
		canvas.addEventListener("contextmenu", (e) => e.preventDefault());
		canvas.addEventListener("mousemove", (ev) => {
			if (!E.ready) return;
			const p = toUI(ev); E.mouse = p;
			mods(ev);
			E.call("MouseMove", p.x, p.y);
			const over = E.call1("OverUI", p.x, p.y);
			const u = over ? null : unitAt(p.x, p.y);
			const g = u ? u[1] : null;
			if (g !== E.hoverGuid) { E.hoverGuid = g; E.call("Hover", g); }
			canvas.style.cursor = u ? (u[6] === "1" ? "crosshair" : "pointer") : "default";
		});
		canvas.addEventListener("mousedown", (ev) => {
			if (!E.ready) return;
			canvas.focus();
			const p = toUI(ev); mods(ev);
			E.call("MouseMove", p.x, p.y);
			if (E.call1("OverUI", p.x, p.y)) { downOnWorld = null; E.call("MouseDown", BTN[ev.button] || "LeftButton"); }
			else downOnWorld = { p, b: BTN[ev.button] || "LeftButton" };
			ev.preventDefault();
		});
		window.addEventListener("mouseup", (ev) => {
			if (!E.ready) return;
			const b = BTN[ev.button] || "LeftButton";
			if (downOnWorld) {
				const u = unitAt(downOnWorld.p.x, downOnWorld.p.y);
				E.call("WorldClick", u ? u[1] : null, downOnWorld.b);
				downOnWorld = null;
			} else E.call("MouseUp", b);
		});
		canvas.addEventListener("wheel", (ev) => { if (!E.ready) return; E.call("Wheel", ev.deltaY < 0 ? 1 : -1); ev.preventDefault(); }, { passive: false });
		const KEYMAP = { Escape: "ESCAPE", Enter: "ENTER", Tab: "TAB", Backspace: "BACKSPACE", Delete: "DELETE", ArrowLeft: "LEFT", ArrowRight: "RIGHT", ArrowUp: "UP", ArrowDown: "DOWN", " ": "SPACE", Home: "HOME", End: "END" };
		const held = new Set();
		canvas.addEventListener("keydown", (ev) => {
			if (!E.ready) return;
			mods(ev);
			const k = KEYMAP[ev.key] || (ev.key.length === 1 ? ev.key.toUpperCase() : ev.key.toUpperCase());
			// Edit boxes take the key first; then movement; then bindings.
			const typing = E.call1("Key", k, ev.key.length === 1 ? ev.key : null, true);
			if (!typing && !ev.ctrlKey) {
				if ((k === "W" || k === "UP") && !held.has("fwd")) { held.add("fwd"); E.call("SetMoving", true, 1); }
				if ((k === "S" || k === "DOWN") && !held.has("back")) { held.add("back"); E.call("SetMoving", true, -1); }
				if (k === "A" || k === "LEFT") { held.add("left"); }
				if (k === "D" || k === "RIGHT") { held.add("right"); }
				if (k === "ENTER" && opts.onEnter) opts.onEnter();
			}
			if (k === "TAB" || k === "SPACE" || k === "ESCAPE" || k.startsWith("ARROW") || (ev.key.length === 1 && !ev.ctrlKey && !ev.metaKey)) ev.preventDefault();
		});
		canvas.addEventListener("keyup", (ev) => {
			if (!E.ready) return;
			mods(ev);
			const k = KEYMAP[ev.key] || ev.key.toUpperCase();
			if ((k === "W" || k === "UP") && held.delete("fwd")) E.call("SetMoving", false, 1);
			if ((k === "S" || k === "DOWN") && held.delete("back")) E.call("SetMoving", false, -1);
			if (k === "A" || k === "LEFT") held.delete("left");
			if (k === "D" || k === "RIGHT") held.delete("right");
		});
		canvas.addEventListener("blur", () => { if (held.has("fwd")) E.call("SetMoving", false, 1); if (held.has("back")) E.call("SetMoving", false, -1); held.clear(); });
		setInterval(() => {
			if (!E.ready) return;
			if (held.has("left")) { E.call("Turn", 0.06); turnPhase += 0.06; }
			if (held.has("right")) { E.call("Turn", -0.06); turnPhase -= 0.06; }
		}, 30);

		E.unitAt = unitAt;
		E.size = { W, H };
		return E;
	}

	window.SimEngine = { create, plain };
})();
