#!/bin/sh
# Builds sim/vendor/lua51.wasm: Lua 5.1.5 for the browser, with errors carried
# as JavaScript exceptions (no setjmp in wasm). Needs clang, wasm-ld and
# wasi-libc (apt install clang lld wasi-libc libclang-rt-18-dev-wasm32).
set -e
here=$(cd "$(dirname "$0")" && pwd)
src="$here/../../vendor/lua-5.1.5/src"
out="$here/../../vendor/lua51.wasm"
files=""
for f in lapi lcode ldebug ldo ldump lfunc lgc llex lmem lobject lopcodes lparser lstate lstring ltable ltm lundump lvm lzio \
         lauxlib lbaselib ldblib liolib lmathlib loslib ltablib lstrlib loadlib linit; do files="$files $src/$f.c"; done
exports=""
for e in lua_gettop lua_settop lua_type lua_typename lua_tonumber lua_toboolean lua_tolstring lua_objlen \
         lua_pushnil lua_pushnumber lua_pushboolean lua_pushlstring lua_pushvalue lua_remove \
         lua_getfield lua_setfield lua_rawgeti lua_rawseti lua_createtable lua_pcall lua_call lua_gc lua_close \
         luaL_newstate luaL_openlibs luaL_loadbuffer malloc free; do exports="$exports -Wl,--export=$e"; done
clang --target=wasm32-wasi --sysroot=/usr -O2 -DLUA_USE_JSEH -DL_tmpnam=32 -D_WASI_EMULATED_PROCESS_CLOCKS -D_WASI_EMULATED_SIGNAL \
  -mexec-model=reactor -I"$src" $files "$here/glue.c" -lwasi-emulated-process-clocks -lwasi-emulated-signal \
  -Wl,-z,stack-size=1048576 -Wl,--export=__stack_pointer -Wl,--export-table -Wl,--strip-all $exports -Wno-everything -o "$out"
ls -l "$out"
