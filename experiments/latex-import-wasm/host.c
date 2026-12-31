/* The host of the trial (root ADR 0883).
 *   host compile FLAGS IN.wasm OUT.cwasm
 *   host run FLAGS OUT.cwasm MANUSCRIPT OUTPUT [fuel=N] [memory=MB] [ms=N] [spin]
 * MEM=1 loads the bytes of a .cwasm or a .wasm from memory; the fuel is given
 * after the instantiation, whose own fuel depends on how the module was loaded.
 * FLAGS: f fuel, e epoch, p pulley (the interpreter), s optimise for speed and size, j compile in parallel, c no copy on write, - none.
 * No WASI is linked: each function that the module imports is one of this
 * file, which answers that there is nothing (no argument, no environment,
 * the time 0) or EBADF, and ends the module at proc_exit. */
#include <errno.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#ifdef _WIN32
#include <windows.h>
#include <psapi.h>
#else
#include <sys/resource.h>
#endif
#include <wasm.h>
#include <wasmtime.h>

static void die(const char *what, wasmtime_error_t *e, wasm_trap_t *t) {
  wasm_byte_vec_t m = {0, NULL};
  if (e) wasmtime_error_message(e, &m); else if (t) wasm_trap_message(t, &m);
  fprintf(stderr, "host: %s: %.*s\n", what, (int)m.size, m.data ? m.data : "");
  exit(3);
}
static uint8_t *slurp(const char *path, size_t *n) {
  FILE *f = fopen(path, "rb");
  if (!f) { *n = 0; return NULL; }
  fseek(f, 0, SEEK_END); *n = (size_t)ftell(f); rewind(f);
  uint8_t *b = malloc(*n + 1);
  if (fread(b, 1, *n, f) != *n) die(path, NULL, NULL);
  fclose(f); return b;
}
#ifdef _WIN32
static double cpu(void) {
  FILETIME a, b, k, u; GetProcessTimes(GetCurrentProcess(), &a, &b, &k, &u);
  return (((uint64_t)k.dwHighDateTime << 32 | k.dwLowDateTime) + ((uint64_t)u.dwHighDateTime << 32 | u.dwLowDateTime)) / 1e7;
}
static long rss_mb(void) {
  PROCESS_MEMORY_COUNTERS m; GetProcessMemoryInfo(GetCurrentProcess(), &m, sizeof m);
  return (long)(m.PeakWorkingSetSize >> 20);
}
#else
static double cpu(void) {
  struct rusage u; getrusage(RUSAGE_SELF, &u);
  return u.ru_utime.tv_sec + u.ru_utime.tv_usec / 1e6 + u.ru_stime.tv_sec + u.ru_stime.tv_usec / 1e6;
}
static long rss_mb(void) {
  struct rusage u; getrusage(RUSAGE_SELF, &u);
#ifdef __APPLE__
  return u.ru_maxrss >> 20;
#else
  return u.ru_maxrss >> 10;
#endif
}
#endif
static wasm_engine_t *engine(const char *flags) {
  wasm_config_t *c = wasm_config_new();
  wasmtime_config_wasm_exceptions_set(c, true);
  wasmtime_config_wasm_memory64_set(c, false);
  wasmtime_config_wasm_threads_set(c, false);
  wasmtime_config_shared_memory_set(c, false);
  wasmtime_config_wasm_relaxed_simd_set(c, false);
  wasmtime_config_cranelift_nan_canonicalization_set(c, true);
  wasmtime_config_parallel_compilation_set(c, strchr(flags, 'j') != NULL);
  if (strchr(flags, 'f')) wasmtime_config_consume_fuel_set(c, true);
  if (strchr(flags, 'e')) wasmtime_config_epoch_interruption_set(c, true);
  if (strchr(flags, 'c')) wasmtime_config_memory_init_cow_set(c, false);
  if (strchr(flags, 's')) wasmtime_config_cranelift_opt_level_set(c, WASMTIME_OPT_LEVEL_SPEED_AND_SIZE);
  if (strchr(flags, 'p')) { wasmtime_error_t *e = wasmtime_config_target_set(c, "pulley64"); if (e) die("pulley", e, NULL); }
  wasm_engine_t *g = wasm_engine_new_with_config(c);
  if (!g) die("engine", NULL, NULL);
  return g;
}

static wasmtime_context_t *cx;
static wasmtime_instance_t inst;
static uint8_t *at(wasmtime_caller_t *caller, uint32_t p, size_t n) {
  wasmtime_extern_t m;
  if (caller) { if (!wasmtime_caller_export_get(caller, "memory", 6, &m)) return NULL; }
  else if (!wasmtime_instance_export_get(cx, &inst, "memory", 6, &m)) return NULL;
  wasmtime_context_t *c = caller ? wasmtime_caller_context(caller) : cx;
  if ((uint64_t)p + n > wasmtime_memory_data_size(c, &m.of.memory)) return NULL;
  return wasmtime_memory_data(c, &m.of.memory) + p;
}
struct name { char s[64]; long calls; };
static struct name *names[64]; static int nnames;
static wasm_trap_t *answer(void *env, wasmtime_caller_t *caller, const wasmtime_val_t *a, size_t na, wasmtime_val_t *r, size_t nr) {
  struct name *n = env; n->calls++;
  if (!strcmp(n->s, "proc_exit")) { char b[64]; int k = snprintf(b, sizeof b, "proc_exit(%d)", na ? a[0].of.i32 : -1); return wasmtime_trap_new(b, (size_t)k); }
  int32_t code = 8; /* EBADF */
  if (!strcmp(n->s, "args_sizes_get") || !strcmp(n->s, "environ_sizes_get")) {
    for (int i = 0; i < 2; i++) { uint8_t *p = at(caller, (uint32_t)a[i].of.i32, 4); if (!p) return wasmtime_trap_new("memory", 6); memset(p, 0, 4); }
    code = 0;
  } else if (!strcmp(n->s, "args_get") || !strcmp(n->s, "environ_get")) code = 0;
  else if (!strcmp(n->s, "clock_time_get")) { uint8_t *p = at(caller, (uint32_t)a[2].of.i32, 8); if (!p) return wasmtime_trap_new("memory", 6); memset(p, 0, 8); code = 0; }
  else if (!strcmp(n->s, "fd_write") && getenv("SHOW")) { /* what the RTS says, for the trial */
    uint32_t v[2]; for (int i = 0; i < a[2].of.i32; i++) { uint8_t *p = at(caller, (uint32_t)a[1].of.i32 + 8 * (uint32_t)i, 8); if (!p) break; memcpy(v, p, 8); uint8_t *q = at(caller, v[0], v[1]); if (q) fwrite(q, 1, v[1], stderr); }
  }
  if (nr) { r[0].kind = WASMTIME_I32; r[0].of.i32 = code; }
  return NULL;
}
static double begun;
static uint64_t fuel = 0;
static bool with_fuel;
static uint64_t used(void) { uint64_t left = 0; if (!with_fuel) return 0; wasmtime_context_get_fuel(cx, &left); return fuel - left; }
static void report(const char *how) {
  wasmtime_extern_t m; size_t mem = 0;
  if (wasmtime_instance_export_get(cx, &inst, "memory", 6, &m)) mem = wasmtime_memory_data_size(cx, &m.of.memory);
  fprintf(stderr, "%s cpu=%.2fs fuel=%llu wasm-memory=%zuMB rss=%ldMB\n", how, cpu() - begun, (unsigned long long)used(), mem >> 20, rss_mb());
}
static uint32_t call(const char *name, const uint32_t *args, size_t na, size_t nr) {
  wasmtime_extern_t f; wasmtime_val_t p[3], r; wasm_trap_t *t = NULL;
  if (!wasmtime_instance_export_get(cx, &inst, name, strlen(name), &f)) die(name, NULL, NULL);
  for (size_t i = 0; i < na; i++) { p[i].kind = WASMTIME_I32; p[i].of.i32 = (int32_t)args[i]; }
  wasmtime_error_t *e = wasmtime_func_call(cx, &f.of.func, p, na, &r, nr, &t);
  if (e || t) {
    wasm_byte_vec_t m; wasmtime_trap_code_t code; char how[160] = "stopped: error";
    if (t && wasmtime_trap_code(t, &code)) snprintf(how, sizeof how, "stopped: %s", code == WASMTIME_TRAP_CODE_OUT_OF_FUEL ? "fuel" : code == WASMTIME_TRAP_CODE_INTERRUPT ? "epoch" : "trap");
    else if (t) { wasm_trap_message(t, &m); snprintf(how, sizeof how, "stopped: %.60s", m.data); }
    else { wasmtime_error_message(e, &m); snprintf(how, sizeof how, "stopped: %.*s", (int)(m.size < 100 ? m.size : 100), m.data); }
    for (char *q = how; *q; q++) if (*q == '\n') *q = ' ';
    report(how); exit(1);
  }
  return nr ? (uint32_t)r.of.i32 : 0;
}
static uint32_t put(const uint8_t *b, size_t n) {
  uint32_t len = (uint32_t)n, p = call("import_alloc", &len, 1, 1);
  uint8_t *q = at(NULL, p, n); if (!q) die("alloc", NULL, NULL);
  if (n) memcpy(q, b, n);
  return p;
}
static uint8_t *got(uint32_t *n) {
  uint32_t p = call("import_result", NULL, 0, 1); uint8_t *q = at(NULL, p, 4);
  if (!q) die("result", NULL, NULL); memcpy(n, q, 4);
  q = at(NULL, p + 4, *n); if (!q) die("result", NULL, NULL);
  uint8_t *b = malloc(*n + 1); memcpy(b, q, *n); b[*n] = 0; return b;
}
static double limit_s; static wasm_engine_t *eng;
static void *watch(void *x) { (void)x; for (;;) { usleep(20000); if (cpu() - begun > limit_s) wasmtime_engine_increment_epoch(eng); } return NULL; }

int main(int argc, char **argv) {
  if (argc < 5) return 2;
  size_t n; wasmtime_error_t *e; wasmtime_module_t *mod; double t0 = cpu();
  eng = engine(argv[2]);
  if (!strcmp(argv[1], "compile")) {
    uint8_t *w = slurp(argv[3], &n); wasm_byte_vec_t out;
    if ((e = wasmtime_module_new(eng, w, n, &mod))) die("compile", e, NULL);
    double t1 = cpu();
    if ((e = wasmtime_module_serialize(mod, &out))) die("serialize", e, NULL);
    FILE *f = fopen(argv[4], "wb"); fwrite(out.data, 1, out.size, f); fclose(f);
    printf("compiled %zu -> %zu bytes, cpu %.2f s, rss %ld MB\n", n, out.size, t1 - t0, rss_mb());
    wasm_importtype_vec_t im; wasmtime_module_imports(mod, &im);
    for (size_t i = 0; i < im.size; i++) { const wasm_name_t *a = wasm_importtype_module(im.data[i]), *b = wasm_importtype_name(im.data[i]); printf(" %.*s.%.*s", (int)a->size, a->data, (int)b->size, b->data); }
    printf("\n"); fflush(stdout); _exit(0);
  }
  int64_t memory = -1; bool spin = false;
  for (int i = 6; i < argc; i++) {
    if (!strncmp(argv[i], "fuel=", 5)) fuel = strtoull(argv[i] + 5, NULL, 10);
    else if (!strncmp(argv[i], "memory=", 7)) memory = strtoll(argv[i] + 7, NULL, 10) << 20;
    else if (!strncmp(argv[i], "ms=", 3)) limit_s = atof(argv[i] + 3) / 1000;
    else if (!strcmp(argv[i], "spin")) spin = true;
  }
  if (getenv("MEM")) { uint8_t *c = slurp(argv[3], &n); /* the bytes in memory (as if in the executable) */
    if (n > 4 && !memcmp(c, "\0asm", 4)) e = wasmtime_module_new(eng, c, n, &mod); else e = wasmtime_module_deserialize(eng, c, n, &mod);
    free(c); if (e) die("load", e, NULL);
  } else if ((e = wasmtime_module_deserialize_file(eng, argv[3], &mod))) die("deserialize", e, NULL);
  double t1 = cpu();
  wasmtime_store_t *store = wasmtime_store_new(eng, NULL, NULL);
  wasmtime_store_limiter(store, memory, -1, 1, 4, 1);
  cx = wasmtime_store_context(store);
  with_fuel = strchr(argv[2], 'f') != NULL; if (!fuel) fuel = 1ull << 62;
  if (with_fuel) wasmtime_context_set_fuel(cx, fuel);
  if (strchr(argv[2], 'e')) wasmtime_context_set_epoch_deadline(cx, 1);
  wasmtime_linker_t *l = wasmtime_linker_new(eng);
  wasm_importtype_vec_t im; wasmtime_module_imports(mod, &im);
  for (size_t i = 0; i < im.size; i++) {
    const wasm_name_t *a = wasm_importtype_module(im.data[i]), *b = wasm_importtype_name(im.data[i]);
    struct name *k = calloc(1, sizeof *k); snprintf(k->s, sizeof k->s, "%.*s", (int)b->size, b->data); names[nnames++] = k;
    if ((e = wasmtime_linker_define_func(l, a->data, a->size, b->data, b->size, wasm_externtype_as_functype_const(wasm_importtype_type(im.data[i])), answer, k, NULL))) die("define", e, NULL);
  }
  wasm_trap_t *t = NULL; begun = cpu();
  if ((e = wasmtime_linker_instantiate(l, cx, mod, &inst, &t)) || t) die("instantiate", e, t);
  uint64_t left = 0; if (with_fuel) { wasmtime_context_get_fuel(cx, &left); fprintf(stderr, "instantiate-fuel=%llu ", (unsigned long long)(fuel - left)); wasmtime_context_set_fuel(cx, fuel); }
  if (limit_s > 0) { pthread_t th; pthread_create(&th, NULL, watch, NULL); }
  uint32_t z[2] = {0, 0};
  call("_initialize", NULL, 0, 0);
  wasmtime_extern_t own;
  if (wasmtime_instance_export_get(cx, &inst, "import_init", 11, &own)) call("import_init", NULL, 0, 0); else call("hs_init", z, 2, 0);
  double t2 = cpu(); uint64_t f2 = used();
  if (spin) call("import_spin", NULL, 0, 1);
  uint8_t *src = slurp(argv[4], &n); if (!src) die(argv[4], NULL, NULL);
  uint32_t a[3]; a[0] = put(src, n); a[1] = (uint32_t)n;
  uint32_t status = call("import_start", a, 2, 1), len; int files = 0;
  char dir[1024]; snprintf(dir, sizeof dir, "%s", argv[4]); char *s = strrchr(dir, '/'); for (char *b = dir; *b; b++) if (*b == 92) s = b > s ? b : s; if (s) *s = 0; else strcpy(dir, ".");
  while (status == 1) { /* the trial checks no path: the host of golem does (readBeside) */
    uint8_t *path = got(&len); char full[4096]; snprintf(full, sizeof full, "%s/%s", dir, path); struct stat st;
    uint8_t *b = NULL; size_t bn = 0; a[0] = 1; files++;
    if (strlen((char *)path) == len && !stat(full, &st) && S_ISREG(st.st_mode)) { b = slurp(full, &bn); a[0] = bn > 4194304 ? 3 : 0; }
    a[1] = put(b, bn); a[2] = (uint32_t)bn; status = call("import_give", a, 3, 1);
  }
  if (status == 2) { report("stopped: heap"); fflush(stderr); _exit(1); }
  uint8_t *out = got(&len); FILE *f = fopen(argv[5], "wb"); fwrite(out, 1, len, f); fclose(f);
  fprintf(stderr, "load=%.3fs init=%.3fs init-fuel=%llu asked=%d ", t1 - t0, t2 - begun, (unsigned long long)f2, files);
  report("ok");
  if (getenv("CALLS")) for (int i = 0; i < nnames; i++) if (names[i]->calls) fprintf(stderr, " %s:%ld", names[i]->s, names[i]->calls);
  fflush(stderr); _exit(0);
}
