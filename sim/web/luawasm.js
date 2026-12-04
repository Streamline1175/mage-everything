// Lua 5.1.5 (the client's Lua) compiled to WebAssembly, with a small API for
// the simulator. Lua errors travel as JavaScript exceptions: the C core calls
// luajs_throw() to raise and luajs_try() to protect a call (see
// sim/tools/luawasm/). Strings cross as UTF-8 bytes.
//
//   const Lua = await LuaWasm.load(bytesOrResponse)
//   const L = Lua.newstate(); Lua.openlibs(L); ...; Lua.close(L)
(function () {
	"use strict";
	const LUA_ERROR = { lua: "error" }; // what luajs_throw throws
	const TNONE = -1, TNIL = 0, TBOOLEAN = 1, TNUMBER = 3, TSTRING = 4, TTABLE = 5, TFUNCTION = 6;
	const GLOBALSINDEX = -10002, MULTRET = -1;
	const TYPENAMES = { [-1]: "no value", 0: "nil", 1: "boolean", 2: "userdata", 3: "number", 4: "string", 5: "table", 6: "function", 7: "userdata", 8: "thread" };

	async function load(src) {
		let x = null; // the instance's exports, set below
		const fns = new Map(); // id -> JS function
		let nextId = 1;
		const ftab = new Map(); // table index -> wasm function
		const enc = new TextEncoder(), dec = new TextDecoder("utf-8", { fatal: false });
		let out = ""; // stdout / stderr text, flushed by line
		const u8 = () => new Uint8Array(x.memory.buffer);
		const dv = () => new DataView(x.memory.buffer);

		const env = {
			luajs_throw() { throw LUA_ERROR; },
			luajs_try(f, L, ud) {
				const sp = x.__stack_pointer.value;
				let fn = ftab.get(f);
				if (!fn) { fn = x.__indirect_function_table.get(f); ftab.set(f, fn); }
				try { fn(L, ud); return 0; } catch (e) {
					if (e !== LUA_ERROR) throw e;
					x.__stack_pointer.value = sp;
					return 1;
				}
			},
			luajs_call(L, id) {
				const fn = fns.get(id);
				if (!fn) return 0;
				return fn(L) | 0;
			},
		};
		const ENOSYS = 52, EBADF = 8;
		const wasi = {
			fd_write(fd, iovs, n, nwritten) {
				const d = dv(); let total = 0;
				for (let i = 0; i < n; i++) {
					const p = d.getUint32(iovs + i * 8, true), len = d.getUint32(iovs + i * 8 + 4, true);
					out += dec.decode(u8().subarray(p, p + len)); total += len;
				}
				let k;
				while ((k = out.indexOf("\n")) >= 0) { console.log("[lua] " + out.slice(0, k)); out = out.slice(k + 1); }
				d.setUint32(nwritten, total, true);
				return 0;
			},
			clock_time_get(id, precision, ptr) {
				const ns = id === 0 ? BigInt(Date.now()) * 1000000n : BigInt(Math.round(performance.now() * 1e6));
				dv().setBigUint64(ptr, ns, true);
				return 0;
			},
			environ_sizes_get(cnt, size) { const d = dv(); d.setUint32(cnt, 0, true); d.setUint32(size, 0, true); return 0; },
			environ_get() { return 0; },
			fd_prestat_get() { return EBADF; },
			fd_fdstat_get() { return EBADF; },
			proc_exit(code) { throw new Error("Lua called exit(" + code + ")"); },
		};
		let mod;
		if (src instanceof Response || (src && typeof src.then === "function")) {
			const r = await src;
			try { mod = await WebAssembly.compileStreaming(r.clone()); } catch { mod = await WebAssembly.compile(await r.arrayBuffer()); }
		} else mod = await WebAssembly.compile(src);
		const imports = { env: {}, wasi_snapshot_preview1: {} };
		for (const imp of WebAssembly.Module.imports(mod)) {
			const table = imp.module === "env" ? env : wasi;
			imports[imp.module][imp.name] = table[imp.name] || (() => ENOSYS);
		}
		const inst = await WebAssembly.instantiate(mod, imports);
		x = inst.exports;
		x._initialize();

		// Scratch buffer for strings going in; names are interned for good.
		let scratch = 0, scratchSize = 0;
		function cbytes(s) {
			const need = s.length * 3 + 1;
			if (need > scratchSize) {
				if (scratch) x.free(scratch);
				scratchSize = Math.max(need, 4096);
				scratch = x.malloc(scratchSize);
			}
			const r = enc.encodeInto(s, u8().subarray(scratch, scratch + scratchSize - 1));
			u8()[scratch + r.written] = 0;
			return r.written;
		}
		const names = new Map();
		function cname(s) {
			let p = names.get(s);
			if (p === undefined) {
				const b = enc.encode(s);
				p = x.malloc(b.length + 1);
				u8().set(b, p); u8()[p + b.length] = 0;
				names.set(s, p);
			}
			return p;
		}
		let lenp = 0;

		const api = {
			TNONE, TNIL, TBOOLEAN, TNUMBER, TSTRING, TTABLE, TFUNCTION, GLOBALSINDEX, MULTRET,
			newstate() { const L = x.luaL_newstate(); if (!L) throw new Error("Lua: out of memory"); return L; },
			openlibs(L) { x.luaL_openlibs(L); },
			close(L) { x.lua_close(L); fns.clear(); },
			gettop: (L) => x.lua_gettop(L),
			settop: (L, i) => x.lua_settop(L, i),
			pop: (L, n) => x.lua_settop(L, -n - 1),
			type: (L, i) => x.lua_type(L, i),
			typename: (L, t) => TYPENAMES[t] || "?",
			tonumber: (L, i) => x.lua_tonumber(L, i),
			toboolean: (L, i) => x.lua_toboolean(L, i) !== 0,
			// The string at i (numbers are not converted in place, unlike lua_tostring).
			tostring(L, i) {
				const t = x.lua_type(L, i);
				if (t === TNUMBER) return String(x.lua_tonumber(L, i));
				if (t !== TSTRING) return null;
				if (!lenp) lenp = x.malloc(4);
				const p = x.lua_tolstring(L, i, lenp);
				const n = dv().getUint32(lenp, true);
				return dec.decode(u8().subarray(p, p + n));
			},
			pushnil: (L) => x.lua_pushnil(L),
			pushnumber: (L, v) => x.lua_pushnumber(L, v),
			pushboolean: (L, v) => x.lua_pushboolean(L, v ? 1 : 0),
			pushstring(L, s) { const n = cbytes(String(s)); x.lua_pushlstring(L, scratch, n); },
			pushjsfunction(L, fn) { const id = nextId++; fns.set(id, fn); x.luaw_pushjsfunction(L, id); },
			getfield: (L, i, k) => x.lua_getfield(L, i, cname(k)),
			setfield: (L, i, k) => x.lua_setfield(L, i, cname(k)),
			getglobal: (L, k) => x.lua_getfield(L, GLOBALSINDEX, cname(k)),
			setglobal: (L, k) => x.lua_setfield(L, GLOBALSINDEX, cname(k)),
			createtable: (L, a, h) => x.lua_createtable(L, a, h),
			rawseti: (L, i, n) => x.lua_rawseti(L, i, n),
			loadbuffer(L, src, chunk) {
				const s = String(src);
				const b = enc.encode(s);
				const p = x.malloc(b.length + 1);
				u8().set(b, p);
				const st = x.luaL_loadbuffer(L, p, b.length, cname(chunk));
				x.free(p);
				return st;
			},
			pcall: (L, nargs, nres, errf) => x.lua_pcall(L, nargs, nres, errf || 0),
			// Raises a Lua error with this message, from inside a JS function.
			error(L, msg) { api.pushstring(L, msg); x.luaw_error(L); },
			memory: () => x.memory.buffer.byteLength,
			gcKB: (L) => x.lua_gc(L, 3, 0), // LUA_GCCOUNT
		};
		return api;
	}
	window.LuaWasm = { load };
})();
