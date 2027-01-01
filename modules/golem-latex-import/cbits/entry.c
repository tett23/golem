/* The exports of the module of golem import latex (root ADR 0883), but
   import_result, which Haskell exports.

   A function of foreign export ends the process when its thread did not end
   well. The steps are called here by the API of the RTS instead, so that a
   heap at its limit is an answer, apart from every other end. */
#include <Rts.h>
#include <stdlib.h>

/* The steps, from Haskell: the names of its closures have the unit in them. */
extern HsStablePtr import_step_start(void), import_step_give(void);

#define HEAP 2

/* A limit of the heap below the memory that the host gives: a memory.grow
   that fails is not seen by the RTS, which goes on at the address 0. 3584 MiB
   is as far below the 4 GiB of wasm32 as 896 MiB is below 1 GiB. */
void import_init(unsigned limited) {
  static char name[] = "import";
  static char *args[] = {name, NULL};
  int argc = 1;
  char **argv = args;
  RtsConfig c = defaultRtsConfig;
  c.rts_opts_enabled = RtsOptsAll;
  c.rts_opts = limited ? "-M896m" : "-M3584m";
  hs_init_ghc(&argc, &argv, c);
}

void *import_alloc(unsigned n) { return malloc(n ? n : 1); }

/* The answer of a step, an IO Word32. */
static unsigned run(Capability *cap, HaskellObj step) {
  HaskellObj r = NULL;
  rts_inCall(&cap, step, &r);
  SchedulerStatus status = rts_getSchedStatus(cap);
  if (status == HeapExhausted) return HEAP;
  rts_checkSchedStatus("import", cap);
  unsigned answer = rts_getWord32(r);
  rts_unlock(cap);
  return answer;
}

unsigned import_start(void *p, unsigned n) {
  HsStablePtr step = import_step_start();
  Capability *cap = rts_lock();
  HaskellObj f = rts_apply(cap, (HaskellObj)deRefStablePtr(step), rts_mkPtr(cap, p));
  return run(cap, rts_apply(cap, f, rts_mkWord32(cap, n)));
}

unsigned import_give(unsigned kind, void *p, unsigned n) {
  HsStablePtr step = import_step_give();
  Capability *cap = rts_lock();
  HaskellObj f = rts_apply(cap, (HaskellObj)deRefStablePtr(step), rts_mkWord32(cap, kind));
  f = rts_apply(cap, f, rts_mkPtr(cap, p));
  return run(cap, rts_apply(cap, f, rts_mkWord32(cap, n)));
}
