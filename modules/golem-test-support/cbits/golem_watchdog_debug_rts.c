/* The watchdog of golem_watchdog.c with the Haskell threads of the debug
   RTS, built in its place with the cabal flag debug-rts (root ADR 0520).

   It is a file of its own, not golem_watchdog.c with -DGOLEM_DEBUG_RTS:
   cabal compiles a C file again when it changes, not when its options
   do, so an object of golem_watchdog.c built with the flag on would
   stay after the flag is turned off, and the reverse. */
#define GOLEM_DEBUG_RTS
#include "golem_watchdog.c"
