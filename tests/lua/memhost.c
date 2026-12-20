/* A Lua interpreter with a hard memory limit, like an OpenComputers computer: an allocation over
 * the limit fails, Lua collects garbage and tries once more, then raises "not enough memory".
 * Adds the global `mem`: mem.limit(bytes or 0), mem.used(), mem.peak(), mem.resetPeak().
 * Built by tests/run_lua.sh against .lua52 and .lua53. usage: memhost script.lua args... */
#include <stdio.h>
#include <stdlib.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

static size_t used, peak, limit;

static void *alloc(void *ud, void *p, size_t o, size_t n) {
  void *q;
  (void)ud;
  if (!p) o = 0; /* then o is a type tag, not a size */
  if (n == 0) { free(p); used -= o; return NULL; }
  if (n > o && limit && used + (n - o) > limit) return NULL;
  q = realloc(p, n);
  if (q) { used += n; used -= o; if (used > peak) peak = used; }
  return q;
}
static int m_limit(lua_State *L) { limit = (size_t)luaL_checknumber(L, 1); return 0; }
static int m_used(lua_State *L) { lua_pushnumber(L, (lua_Number)used); return 1; }
static int m_peak(lua_State *L) { lua_pushnumber(L, (lua_Number)peak); return 1; }
static int m_reset(lua_State *L) { (void)L; peak = used; return 0; }
static int trace(lua_State *L) { luaL_traceback(L, L, lua_tostring(L, 1), 1); return 1; }

int main(int argc, char **argv) {
  static const luaL_Reg fns[] = { { "limit", m_limit }, { "used", m_used }, { "peak", m_peak }, { "resetPeak", m_reset }, { NULL, NULL } };
  int i, bad;
  lua_State *L = lua_newstate(alloc, NULL);
  if (!L || argc < 2) { fprintf(stderr, "usage: memhost script.lua args...\n"); return 2; }
  luaL_openlibs(L);
  luaL_newlib(L, fns);
  lua_setglobal(L, "mem");
  lua_newtable(L);
  for (i = 1; i < argc; i++) { lua_pushstring(L, argv[i]); lua_rawseti(L, -2, i - 1); }
  lua_setglobal(L, "arg");
  lua_pushcfunction(L, trace);
  bad = luaL_loadfile(L, argv[1]) || lua_pcall(L, 0, 0, -2);
  if (bad) fprintf(stderr, "%s\n", lua_tostring(L, -1));
  return bad ? 1 : 0;
}
