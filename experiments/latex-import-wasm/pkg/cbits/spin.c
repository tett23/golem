/* A loop that allocates nothing, to see that the host stops it (root ADR 0883). */
unsigned import_spin(void) { volatile unsigned n = 0; for (;;) n++; }
