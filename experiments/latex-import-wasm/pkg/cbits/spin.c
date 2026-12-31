#include <Rts.h>

/* The start of the RTS with a limit of its heap below the memory that the
 * host gives: a memory.grow that fails breaks the heap of the RTS (it goes on
 * at the address 0), so the RTS must stop before it (root ADR 0883). */
#ifndef HEAP
#define HEAP "-M896m"
#endif
void import_init(void) {
  static char name[] = "import";
  static char *args[] = {name, NULL};
  int argc = 1;
  char **argv = args;
  RtsConfig c = defaultRtsConfig;
  c.rts_opts_enabled = RtsOptsAll;
  c.rts_opts = HEAP;
  hs_init_ghc(&argc, &argv, c);
}

/* A loop that allocates nothing, to see that the host stops it. */
unsigned import_spin(void) { volatile unsigned n = 0; for (;;) n++; }
