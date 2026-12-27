// Class Everything simulator page: controls, scenario list, checks, console,
// chat overlay and the session log (kept in the artifact's database so
// Claude can read what was tried).
{
	const B = window.SIMBUNDLE;
	const $ = (id) => document.getElementById(id);
	const RS = "\x1e", US = "\x1f";
	const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
	const store = { get(k) { try { return localStorage.getItem(k); } catch { return null; } }, set(k, v) { try { localStorage.setItem(k, v); } catch { } } };
	$("ver").textContent = "add-on " + B.version;

	// ------------------------------------------------------------ session log
	const session = { id: null, started: new Date().toString().slice(0, 24), version: B.version, events: [], notes: [], runs: [], findings: [] };
	let db = null, dirty = false, writing = false;
	function note(kind, text) {
		session.events.push({ t: Math.round(performance.now() / 100) / 10, kind, text: String(text).slice(0, 400) });
		if (session.events.length > 400) session.events.splice(0, session.events.length - 400);
		dirty = true;
	}
	async function flush() {
		if (!db || !dirty || writing) return;
		writing = true; dirty = false;
		try { await db.doc("sessions/" + session.id).set(JSON.parse(JSON.stringify(session))); $("dbnote").textContent = "Everything you try here is saved to this page's log, so Claude can read it later and fix what you saw."; }
		catch (e) { dirty = true; $("dbnote").textContent = "The log could not be saved (" + (e && e.code || "error") + "); it stays on this screen."; }
		writing = false;
	}
	(async () => {
		const d = await (window.claude?.use?.("db") ?? null);
		if (!d) { $("dbnote").textContent = "The shared log is not available in this view; what you do stays on this screen."; return; }
		db = d;
		const now = new Date();
		session.id = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, "0")}${String(now.getDate()).padStart(2, "0")}-${String(now.getHours()).padStart(2, "0")}${String(now.getMinutes()).padStart(2, "0")}-${Math.random().toString(36).slice(2, 7)}`;
		dirty = true;
		setInterval(flush, 6000);
		// Keep the newest 60 sessions.
		try {
			const q = await db.collection("sessions").orderBy("started").get();
			const extra = q.docs.length - 60;
			for (let i = 0; i < extra; i++) await db.doc("sessions/" + q.docs[i].id).delete();
		} catch { }
	})();
	addEventListener("pagehide", () => { flush(); });

	// ------------------------------------------------------------ log pane
	const logEl = $("log");
	function addLog(kind, text) {
		if (kind === "sound" || kind === "chat") return;
		const d = document.createElement("div");
		d.className = kind;
		d.textContent = `[${kind}] ${text}`;
		logEl.prepend(d);
		while (logEl.childNodes.length > 300) logEl.lastChild.remove();
		if (["error", "lua-error", "scenario", "scenario-done", "pass", "fail", "step", "sim"].includes(kind)) note(kind, text);
	}

	// ------------------------------------------------------------ chat overlay
	const chatEl = $("chat");
	function addChat(lines) {
		for (const l of lines) {
			const d = document.createElement("div");
			const c = (l.color || "1,1,1").split(",").map(Number);
			d.style.color = `rgb(${c[0] * 255},${c[1] * 255},${c[2] * 255})`;
			d.textContent = SimEngine.plain(String(l.text).replace(/\|T.*?\|t\s?/g, ""));
			chatEl.append(d);
		}
		while (chatEl.childNodes.length > 60) chatEl.firstChild.remove();
	}

	// ------------------------------------------------------------ load
	async function loadArt() {
		const fonts = [["WowFriz", "frizqt__"], ["WowArialN", "arialn"], ["WowSkurri", "skurri"], ["WowMorpheus", "morpheus"]];
		const fontJobs = fonts.map(async ([fam, file]) => {
			try { const f = new FontFace(fam, `url(art/${file}.ttf)`); await f.load(); document.fonts.add(f); } catch (e) { addLog("error", "font " + file + " did not load"); }
		});
		let done = 0;
		const imgs = await Promise.all(Array.from({ length: B.sheets }, (_, i) => new Promise((res) => {
			const im = new Image();
			im.onload = () => { done++; $("loading").textContent = `Loading client art ${done} / ${B.sheets}`; res(im); };
			im.onerror = () => { addLog("error", "art sheet " + i + " did not load"); res(null); };
			im.src = `art/sheet${i}.png`;
		})));
		await Promise.all(fontJobs);
		return { map: B.art, images: imgs };
	}

	let engine = null;
	let current = store.get("me-sim-scenario") || "free";
	let saved = store.get("me-sim-saved");
	const providerSet = (v) => ({ TSM: v === "TSM", Auctionator: v === "Auctionator" });

	function boot(key, opts = {}) {
		current = key;
		store.set("me-sim-scenario", key);
		$("chat").replaceChildren();
		engine.missingArt.clear();
		engine.highlight = null;
		engine.boot(Object.assign({ scenario: key, secrets: $("secrets").value, providers: providerSet($("provider").value), saved: key === "fresh" ? null : saved }, opts));
		engine.call("SetSpeed", +$("speed").value);
		note("boot", `scenario ${key}, secrets ${$("secrets").value}`);
		renderScenarios();
		lastResults = "";
	}

	// ------------------------------------------------------------ scenarios
	let scenarios = [];
	let lastResults = "";
	function renderScenarios() {
		const groups = {};
		for (const s of scenarios) (groups[s.group] = groups[s.group] || []).push(s);
		$("tab-scen").innerHTML = Object.entries(groups).map(([g, list]) => `<div class="group">${esc(g)}</div>` + list.map((s) =>
			`<button class="sc${s.key === current ? " on" : ""}" data-key="${esc(s.key)}" type="button"><b>${esc(s.name)}</b><span>${esc(s.desc)}</span>${s.key === current ? '<div class="res" id="res"></div>' : ""}</button>`).join("")).join("");
		lastResults = "";
		pollResults();
	}
	$("tab-scen").addEventListener("click", (e) => {
		const b = e.target.closest(".sc");
		if (b && b.dataset.key !== current) boot(b.dataset.key);
	});
	let doneLogged = false;
	function pollResults() {
		if (!engine || !engine.ready) return;
		const [txt, busy] = engine.call("Results");
		const key = (txt || "") + busy;
		if (key === lastResults) return;
		lastResults = key;
		const el = $("res");
		const rows = txt ? txt.split(RS).map((r) => r.split(US)) : [];
		if (el) el.innerHTML = rows.map(([ok, t]) => `<div><span class="${ok === "1" ? "ok" : "no"}">${ok === "1" ? "Pass" : "Fail"}</span><span>${esc(t)}</span></div>`).join("") + (busy ? '<div><span></span><span class="note">running</span></div>' : "");
		if (!busy && rows.length) {
			const pass = rows.filter((r) => r[0] === "1").length;
			session.runs.push({ key: current, pass, fail: rows.length - pass, failed: rows.filter((r) => r[0] !== "1").map((r) => r[1]) });
			if (session.runs.length > 100) session.runs.shift();
			dirty = true;
			runChecks();
		}
	}

	// ------------------------------------------------------------ checks
	let checkRows = [];
	function runChecks() {
		const txt = engine.call1("Checks") || "";
		checkRows = txt ? txt.split(RS).map((r) => { const f = r.split(US); return { sev: f[0], kind: f[1], text: f[2], frame: f[3], rect: f[4], detail: f[5] }; }) : [];
		for (const [k, n] of engine.missingArt) if (!/^atlas:$|^interface\/icons$|^interface\/addons\/$/.test(k)) checkRows.push({ sev: "info", kind: "art", text: `no client art for ${k} (drawn as a plain box, x${n})`, rect: "" });
		const counts = { error: 0, warn: 0, info: 0 };
		for (const r of checkRows) counts[r.sev] = (counts[r.sev] || 0) + 1;
		$("ncheck").textContent = counts.error + counts.warn;
		$("checks").innerHTML = (checkRows.length ? `<div class="summary"><span><span class="big" style="color:var(--fail)">${counts.error}</span> errors</span><span><span class="big" style="color:var(--warn)">${counts.warn}</span> warnings</span><span><span class="big">${counts.info}</span> notes</span></div>` : '<div class="empty">Nothing found. Play or run a scenario, then check again.</div>') +
			checkRows.map((r, i) => `<div class="find" data-i="${i}"><span class="sev ${esc(r.sev)}">${esc(r.sev)}</span><div><div class="k">${esc(r.kind)}${r.frame ? " · " + esc(r.frame) : ""}</div><div class="t">${esc(r.text)}</div></div>${r.detail ? `<pre hidden>${esc(r.detail)}</pre>` : ""}</div>`).join("");
		session.findings = checkRows.filter((r) => r.sev !== "info" || r.kind === "gap").slice(0, 80).map((r) => `${r.sev} ${r.kind}: ${r.text}`);
		dirty = true;
	}
	$("checks").addEventListener("click", (e) => {
		const el = e.target.closest(".find");
		if (!el) return;
		const r = checkRows[+el.dataset.i];
		const pre = el.querySelector("pre");
		if (pre) pre.hidden = !pre.hidden;
		engine.highlight = r && r.rect ? r.rect.split(",").map(Number) : null;
		if (engine.highlight) engine.paint(0);
	});
	$("runchecks").addEventListener("click", runChecks);
	$("clearchecks").addEventListener("click", () => { engine.call("ClearFindings"); runChecks(); });

	// ------------------------------------------------------------ tabs, console, controls
	document.querySelector(".tabs").addEventListener("click", (e) => {
		const b = e.target.closest("[data-tab]");
		if (!b) return;
		for (const t of document.querySelectorAll(".tabs [data-tab]")) { t.setAttribute("aria-selected", t === b); $("tab-" + t.dataset.tab).hidden = t !== b; }
		if (b.dataset.tab === "checks") runChecks();
	});
	const out = $("out");
	function print(s, cls) { const d = document.createElement("div"); if (cls) d.style.color = `var(--${cls})`; d.textContent = s; out.append(d); out.scrollTop = out.scrollHeight; }
	const history = [];
	let hpos = 0;
	$("cform").addEventListener("submit", (e) => {
		e.preventDefault();
		const code = $("cline").value.trim();
		if (!code) return;
		history.push(code); hpos = history.length;
		print("> " + code, "lead");
		const r = engine.eval(code);
		print(r ?? "nil", /^(error|syntax error)/.test(r || "") ? "fail" : null);
		note("console", code + "  =>  " + String(r).slice(0, 160));
		$("cline").value = "";
	});
	$("cline").addEventListener("keydown", (e) => {
		if (e.key === "ArrowUp" && hpos > 0) { $("cline").value = history[--hpos]; e.preventDefault(); }
		if (e.key === "ArrowDown" && hpos < history.length) { $("cline").value = history[++hpos] || ""; e.preventDefault(); }
	});
	$("secrets").addEventListener("change", () => { engine.call("SetSecrets", $("secrets").value); note("setting", "secret rules " + $("secrets").value); });
	$("speed").addEventListener("change", () => engine.call("SetSpeed", +$("speed").value));
	$("provider").addEventListener("change", () => { const p = providerSet($("provider").value); for (const k in p) engine.call("SetProvider", k, p[k]); note("setting", "price add-on " + $("provider").value); });
	$("pause").addEventListener("click", () => { engine.paused = !engine.paused; $("pause").textContent = engine.paused ? "Resume" : "Pause"; });
	$("reload").addEventListener("click", () => { note("reload", "/reload"); engine.reload(); renderScenarios(); });
	$("restart").addEventListener("click", () => boot(current));
	$("saveNote").addEventListener("click", () => {
		const t = $("noteText").value.trim();
		if (!t) return;
		session.notes.push({ at: new Date().toString().slice(0, 24), scenario: current, text: t.slice(0, 2000) });
		dirty = true;
		$("noteText").value = "";
		$("noteState").textContent = db ? "Saved. Claude will see it next time it reads the log." : "Kept on this screen (the shared log is not available here).";
		flush();
	});
	// Chat line on Enter.
	const chatin = $("chatin");
	function openChat() { chatin.hidden = false; chatin.focus(); }
	chatin.addEventListener("keydown", (e) => {
		if (e.key === "Enter") {
			const t = chatin.value.trim();
			chatin.value = ""; chatin.hidden = true; $("game").focus();
			if (t) { note("slash", t); engine.call("Slash", t); }
			e.preventDefault();
		} else if (e.key === "Escape") { chatin.value = ""; chatin.hidden = true; $("game").focus(); }
	});

	// ------------------------------------------------------------ start
	window.SIMAPP = {
		ready: (async () => {
			const [art, lua] = await Promise.all([loadArt(), SimEngine.loadLua("lua51.wasm")]);
			engine = SimEngine.create({
				lua, canvas: $("game"), bundle: B, art,
				onLog: addLog, onChat: addChat, onEnter: openChat,
				onSave: (s) => { saved = s; store.set("me-sim-saved", s); },
				onFrame: (E) => { $("stat").textContent = `${Math.round(E.fps)} fps · game ${E.tickMs.toFixed(0)} ms · UI ${(E.layoutMs || 0).toFixed(0)} ms`; pollResults(); },
			});
			window.SIMAPP.engine = engine;
			boot(current);
			scenarios = (engine.call1("Scenarios") || "").split(RS).map((r) => { const f = r.split(US); return { key: f[0], name: f[1], group: f[2], desc: f[3] }; });
			if (!scenarios.find((s) => s.key === current)) boot("free");
			renderScenarios();
			$("loading").remove();
			engine.start();
			$("game").focus();
			setInterval(pollResults, 500);
			return engine;
		})(),
		// For the test runner: run a scenario off-screen-fast and report.
		run(key, seconds = 60, opts = {}) {
			engine.stop();
			boot(key, opts);
			let t = 0;
			while (t < seconds) {
				engine.call("Tick", 0.05); t += 0.05;
				const [, busy] = engine.call("Results");
				if (!busy && t > 1) break;
			}
			engine.paint(0.05);
			const [txt] = engine.call("Results");
			runChecks();
			return {
				results: txt ? txt.split(RS).map((r) => { const f = r.split(US); return { ok: f[0] === "1", text: f[1] }; }) : [],
				checks: checkRows, simSeconds: t,
			};
		},
	};
	window.SIMAPP.ready.catch((e) => { $("loading").textContent = "The simulator failed to start: " + e.message; addLog("error", e.stack || e.message); });
}
