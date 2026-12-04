/* Host glue for the WebAssembly build of Lua 5.1.5 used by the Mage Everything sim.
 * JavaScript functions are C closures holding a numeric id; calling one asks the
 * host (luajs_call) to run the function registered under that id. */
#include <stdlib.h>
#include <stdio.h>
#include <errno.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

__attribute__((import_module("env"), import_name("luajs_call"))) int luajs_call (lua_State *L, int id);

static int trampoline (lua_State *L) {
  return luajs_call(L, (int)lua_tonumber(L, lua_upvalueindex(1)));
}

__attribute__((export_name("luaw_pushjsfunction")))
void luaw_pushjsfunction (lua_State *L, int id) {
  lua_pushnumber(L, id);
  lua_pushcclosure(L, trampoline, 1);
}

/* Raises the string on top of the stack as a Lua error (called from a JS function). */
__attribute__((export_name("luaw_error")))
int luaw_error (lua_State *L) { return lua_error(L); }

/* Not in wasi-libc; os.execute / os.tmpname then fail politely. */
int system (const char *cmd) { (void)cmd; return cmd ? -1 : 0; }
char *tmpnam (char *s) { (void)s; errno = ENOSYS; return NULL; }
FILE *tmpfile (void) { errno = ENOSYS; return NULL; }
