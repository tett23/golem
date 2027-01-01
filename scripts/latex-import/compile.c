/* The machine code of the module of golem import latex, for
   scripts/latex-import-wasm.sh (root ADR 0883): compile IN.wasm OUT.cwasm. */
#include "golem_import.h"
#include <stdio.h>
#include <stdlib.h>

static int fail(const char *what, const char *why) {
  fprintf(stderr, "latex-import-wasm: %s: %s\n", what, why ? why : "");
  return 1;
}

int main(int argc, char **argv) {
  if (argc != 3) return fail("usage", "compile IN.wasm OUT.cwasm");
  FILE *in = fopen(argv[1], "rb");
  if (!in) return fail(argv[1], "cannot be read");
  size_t size = 0, room = 1 << 24;
  uint8_t *wasm = malloc(room);
  while (wasm) {
    size += fread(wasm + size, 1, room - size, in);
    if (size < room) break;
    wasm = realloc(wasm, room *= 2);
  }
  if (!wasm || ferror(in)) return fail(argv[1], "cannot be read");
  fclose(in);
  char *why = NULL;
  size_t len = 0;
  uint8_t *code = golem_import_compile(wasm, size, &len, &why);
  if (!code) return fail(argv[1], why);
  FILE *out = fopen(argv[2], "wb");
  if (!out || fwrite(code, 1, len, out) != len || fclose(out) != 0) return fail(argv[2], "cannot be written");
  return 0;
}
