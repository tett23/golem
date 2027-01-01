/* The host of the module of golem import latex on the wasmtime C API (root
   ADR 0883). */
#include "golem_import.h"
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <wasmtime.h>

struct golem_import {
  wasm_engine_t *engine;
  wasmtime_module_t *module;
  wasmtime_store_t *store;
  wasmtime_context_t *cx;
  wasmtime_instance_t instance;
  uint64_t fuel;
};

/* The most elements of the tables of the instance, as of a plugin (docs/adr ADR 0035). */
#define TABLE_ELEMENTS 1000000

static char *copy_msg(const char *s, size_t n) {
  char *m = malloc(n + 1);
  if (m) { memcpy(m, s, n); m[n] = 0; }
  return m;
}

static char *message(const char *s) { return copy_msg(s, strlen(s)); }

static char *error_text(wasmtime_error_t *e) {
  wasm_name_t msg;
  wasmtime_error_message(e, &msg);
  char *r = copy_msg(msg.data, msg.size);
  wasm_byte_vec_delete(&msg);
  wasmtime_error_delete(e);
  return r;
}

static char *trap_text(wasm_trap_t *t) {
  wasm_message_t msg;
  wasm_trap_message(t, &msg);
  char *r = copy_msg(msg.data, msg.size ? msg.size - 1 : 0);
  wasm_byte_vec_delete(&msg);
  wasm_trap_delete(t);
  return r;
}

/* The same settings when the machine code is made and when it is read, or
   wasmtime refuses it. With a target, the code has only the instructions that
   every processor of the architecture has, not those of the one it is made
   on. */
static wasm_engine_t *new_engine(const char *target, char **err) {
  wasm_config_t *c = wasm_config_new();
  wasmtime_config_consume_fuel_set(c, true);
  wasmtime_config_wasm_exceptions_set(c, true);
  wasmtime_config_wasm_memory64_set(c, false);
  wasmtime_config_wasm_threads_set(c, false);
  wasmtime_config_shared_memory_set(c, false);
  wasmtime_config_wasm_relaxed_simd_set(c, false);
  wasmtime_config_cranelift_nan_canonicalization_set(c, true);
  if (target) {
    wasmtime_error_t *e = wasmtime_config_target_set(c, target);
    if (e) { *err = error_text(e); wasm_config_delete(c); return NULL; }
  }
  wasm_engine_t *engine = wasm_engine_new_with_config(c);
  if (!engine) *err = message("no engine");
  return engine;
}

#if defined(__x86_64__) || defined(_M_X64)
#define ARCH "x86_64"
#else
#define ARCH "aarch64"
#endif
#if defined(__APPLE__)
#define TARGET ARCH "-apple-darwin"
#elif defined(_WIN32)
#define TARGET ARCH "-pc-windows-msvc"
#elif defined(__GLIBC__)
#define TARGET ARCH "-unknown-linux-gnu"
#else /* musl, of the release */
#define TARGET ARCH "-unknown-linux-musl"
#endif

static uint8_t *memory_at(wasmtime_context_t *cx, const wasmtime_extern_t *m, uint32_t at, size_t n) {
  if (m->kind != WASMTIME_EXTERN_MEMORY || (uint64_t)at + n > wasmtime_memory_data_size(cx, &m->of.memory)) return NULL;
  return wasmtime_memory_data(cx, &m->of.memory) + at;
}

/* The functions that the RTS and the libraries of GHC import, and what the
   host says to each: that there is nothing, at the time 0. The module may
   import these alone (root ADR 0883 I2). */
enum answer { BAD_FILE, NOTHING, NO_SIZES, NO_TIME, STOP };
static const struct import {
  const char *name;
  const char *params; /* i: i32, l: i64 */
  enum answer answer;
} imports[] = {
    {"clock_time_get", "ili", NO_TIME},
    {"environ_get", "ii", NOTHING},
    {"environ_sizes_get", "ii", NO_SIZES},
    {"fd_close", "i", BAD_FILE},
    {"fd_fdstat_get", "ii", BAD_FILE},
    {"fd_fdstat_set_flags", "ii", BAD_FILE},
    {"fd_filestat_get", "ii", BAD_FILE},
    {"fd_filestat_set_size", "il", BAD_FILE},
    {"fd_prestat_dir_name", "iii", BAD_FILE},
    {"fd_prestat_get", "ii", BAD_FILE},
    {"fd_read", "iiii", BAD_FILE},
    {"fd_seek", "ilii", BAD_FILE},
    {"fd_write", "iiii", BAD_FILE},
    {"path_create_directory", "iii", BAD_FILE},
    {"path_filestat_get", "iiiii", BAD_FILE},
    {"path_open", "iiiiillii", BAD_FILE},
    {"poll_oneoff", "iiii", BAD_FILE},
    {"proc_exit", "i", STOP},
};

static wasm_trap_t *answer(void *env, wasmtime_caller_t *caller, const wasmtime_val_t *args, size_t nargs,
                           wasmtime_val_t *results, size_t nresults) {
  const struct import *i = env;
  (void)nargs;
  int32_t code = 0;
  uint32_t at[2] = {0, 0};
  size_t zeros[2] = {0, 0};
  switch (i->answer) {
  case BAD_FILE: code = 8; break; /* EBADF */
  case NOTHING: break;
  case NO_SIZES:
    at[0] = (uint32_t)args[0].of.i32; zeros[0] = 4;
    at[1] = (uint32_t)args[1].of.i32; zeros[1] = 4;
    break;
  case NO_TIME: at[0] = (uint32_t)args[2].of.i32; zeros[0] = 8; break;
  case STOP: return wasmtime_trap_new("proc_exit", 9);
  }
  for (int k = 0; k < 2; k++) {
    if (!zeros[k]) continue;
    wasmtime_extern_t memory;
    uint8_t *p = NULL;
    if (wasmtime_caller_export_get(caller, "memory", 6, &memory))
      p = memory_at(wasmtime_caller_context(caller), &memory, at[k], zeros[k]);
    if (!p) return wasmtime_trap_new("memory", 6);
    memset(p, 0, zeros[k]);
  }
  if (nresults) { results[0].kind = WASMTIME_I32; results[0].of.i32 = code; }
  return NULL;
}

static bool of_kinds(const wasm_valtype_vec_t *types, const char *kinds) {
  if (types->size != strlen(kinds)) return false;
  for (size_t i = 0; i < types->size; i++)
    if (wasm_valtype_kind(types->data[i]) != (kinds[i] == 'l' ? WASM_I64 : WASM_I32)) return false;
  return true;
}

/* The answer to an import of the module, NULL for one that has none. */
static const struct import *answered(const wasm_importtype_t *t) {
  static const char wasi[] = "wasi_snapshot_preview1";
  const wasm_name_t *module = wasm_importtype_module(t), *name = wasm_importtype_name(t);
  const wasm_functype_t *type = wasm_externtype_as_functype_const(wasm_importtype_type(t));
  if (!type || module->size != sizeof wasi - 1 || memcmp(module->data, wasi, module->size) != 0) return NULL;
  for (size_t i = 0; i < sizeof imports / sizeof *imports; i++) {
    const struct import *known = &imports[i];
    if (strlen(known->name) == name->size && memcmp(known->name, name->data, name->size) == 0)
      return of_kinds(wasm_functype_params(type), known->params) &&
                     of_kinds(wasm_functype_results(type), known->answer == STOP ? "" : "i")
                 ? known
                 : NULL;
  }
  return NULL;
}

/* Defines the answers to the imports in the linker, unless it is NULL; false
   and a message at the first import that has none. */
static bool link_imports(wasmtime_module_t *module, wasmtime_linker_t *linker, char **err) {
  wasm_importtype_vec_t all;
  wasmtime_module_imports(module, &all);
  bool ok = true;
  for (size_t i = 0; ok && i < all.size; i++) {
    const wasm_name_t *m = wasm_importtype_module(all.data[i]), *n = wasm_importtype_name(all.data[i]);
    const struct import *known = answered(all.data[i]);
    if (!known) {
      static const char what[] = "an import that golem does not answer: ";
      size_t w = sizeof what - 1;
      char *text = malloc(w + m->size + n->size + 2);
      if (text) {
        memcpy(text, what, w);
        memcpy(text + w, m->data, m->size);
        text[w + m->size] = '.';
        memcpy(text + w + m->size + 1, n->data, n->size);
        text[w + m->size + 1 + n->size] = 0;
      }
      *err = text;
      ok = false;
    } else if (linker) {
      wasmtime_error_t *e = wasmtime_linker_define_func(
          linker, m->data, m->size, n->data, n->size,
          wasm_externtype_as_functype_const(wasm_importtype_type(all.data[i])), answer, (void *)known, NULL);
      if (e) { *err = error_text(e); ok = false; }
    }
  }
  wasm_importtype_vec_delete(&all);
  return ok;
}

uint8_t *golem_import_compile(const uint8_t *wasm, size_t len, size_t *out_len, char **err) {
  wasm_engine_t *engine = new_engine(TARGET, err);
  if (!engine) return NULL;
  uint8_t *out = NULL;
  wasmtime_module_t *module;
  wasmtime_error_t *e = wasmtime_module_new(engine, wasm, len, &module);
  if (e) {
    *err = error_text(e);
  } else {
    if (link_imports(module, NULL, err)) {
      wasm_byte_vec_t code;
      e = wasmtime_module_serialize(module, &code);
      if (e) {
        *err = error_text(e);
      } else {
        out = malloc(code.size ? code.size : 1);
        if (out) { memcpy(out, code.data, code.size); *out_len = code.size; } else *err = message("out of memory");
        wasm_byte_vec_delete(&code);
      }
    }
    wasmtime_module_delete(module);
  }
  wasm_engine_delete(engine);
  return out;
}

/* The store has one unit of fuel more than the limit: wasmtime looks at the
   fuel at the start of a function and of a turn of a loop alone, so that a
   call can end over the limit without a trap, with nothing left. */
static uint64_t given(const golem_import *h) { return h->fuel == UINT64_MAX ? h->fuel : h->fuel + 1; }

static uint64_t left_of(golem_import *h) {
  uint64_t left = 0;
  wasmtime_error_t *e = wasmtime_context_get_fuel(h->cx, &left);
  if (e) { wasmtime_error_delete(e); return 0; }
  return left;
}

/* Calls an export that takes i32 and returns one, or nothing for a NULL. */
static int call(golem_import *h, const char *name, const uint32_t *args, size_t nargs, uint32_t *result, char **err) {
  wasmtime_extern_t f;
  wasmtime_val_t params[3], r;
  if (!wasmtime_instance_export_get(h->cx, &h->instance, name, strlen(name), &f) || f.kind != WASMTIME_EXTERN_FUNC) {
    *err = message(name);
    return GOLEM_IMPORT_BROKEN;
  }
  for (size_t i = 0; i < nargs; i++) { params[i].kind = WASMTIME_I32; params[i].of.i32 = (int32_t)args[i]; }
  wasm_trap_t *trap = NULL;
  wasmtime_error_t *e = wasmtime_func_call(h->cx, &f.of.func, params, nargs, &r, result ? 1 : 0, &trap);
  if (e) { *err = error_text(e); return GOLEM_IMPORT_BROKEN; }
  if (trap) {
    wasmtime_trap_code_t code;
    if (wasmtime_trap_code(trap, &code) && code == WASMTIME_TRAP_CODE_OUT_OF_FUEL) {
      wasm_trap_delete(trap);
      return GOLEM_IMPORT_FUEL;
    }
    *err = trap_text(trap);
    return GOLEM_IMPORT_BROKEN;
  }
  if (left_of(h) == 0) return GOLEM_IMPORT_FUEL;
  if (result) {
    if (r.kind != WASMTIME_I32) { *err = message(name); return GOLEM_IMPORT_BROKEN; }
    *result = (uint32_t)r.of.i32;
  }
  return GOLEM_IMPORT_DONE;
}

static uint8_t *memory_of(golem_import *h, uint32_t at, size_t n) {
  wasmtime_extern_t memory;
  if (!wasmtime_instance_export_get(h->cx, &h->instance, "memory", 6, &memory)) return NULL;
  return memory_at(h->cx, &memory, at, n);
}

golem_import *golem_import_open(const uint8_t *code, size_t len, uint64_t fuel, int64_t memory_limit, char **err) {
  golem_import *h = calloc(1, sizeof *h);
  if (!h) { *err = message("out of memory"); return NULL; }
  h->engine = new_engine(NULL, err);
  if (!h->engine) { free(h); return NULL; }
  wasmtime_error_t *e = wasmtime_module_deserialize(h->engine, code, len, &h->module);
  if (e) { *err = error_text(e); h->module = NULL; golem_import_free(h); return NULL; }
  h->store = wasmtime_store_new(h->engine, NULL, NULL);
  wasmtime_store_limiter(h->store, memory_limit, TABLE_ELEMENTS, 1, 1, 1);
  h->cx = wasmtime_store_context(h->store);
  h->fuel = fuel;
  bool ok = true;
  wasm_trap_t *trap = NULL;
  wasmtime_linker_t *linker = wasmtime_linker_new(h->engine);
  /* for the segments, and given again after them */
  e = wasmtime_context_set_fuel(h->cx, given(h));
  if (!e) {
    ok = link_imports(h->module, linker, err);
    if (ok) e = wasmtime_linker_instantiate(linker, h->cx, h->module, &h->instance, &trap);
    if (ok && !e && !trap) e = wasmtime_context_set_fuel(h->cx, given(h));
  }
  wasmtime_linker_delete(linker);
  if (e) { *err = error_text(e); ok = false; }
  if (trap) { *err = trap_text(trap); ok = false; }
  if (!ok) { golem_import_free(h); return NULL; }
  return h;
}

void golem_import_free(golem_import *h) {
  if (!h) return;
  if (h->store) wasmtime_store_delete(h->store);
  if (h->module) wasmtime_module_delete(h->module);
  wasm_engine_delete(h->engine);
  free(h);
}

/* The bytes in a buffer of the module. */
static int put(golem_import *h, const uint8_t *bytes, size_t len, uint32_t *at, char **err) {
  uint32_t n = (uint32_t)len;
  if (n != len) { *err = message("import_alloc"); return GOLEM_IMPORT_BROKEN; }
  int status = call(h, "import_alloc", &n, 1, at, err);
  if (status != GOLEM_IMPORT_DONE) return status;
  uint8_t *p = memory_of(h, *at, len);
  if (!p) { *err = message("import_alloc"); return GOLEM_IMPORT_BROKEN; }
  if (len) memcpy(p, bytes, len);
  return GOLEM_IMPORT_DONE;
}

static int step(golem_import *h, const char *name, const uint32_t *args, size_t nargs, char **err) {
  uint32_t said = 0;
  int status = call(h, name, args, nargs, &said, err);
  if (status != GOLEM_IMPORT_DONE) return status;
  if (said <= GOLEM_IMPORT_HEAP) return (int)said;
  *err = message(name);
  return GOLEM_IMPORT_BROKEN;
}

int golem_import_start(golem_import *h, int limited, const uint8_t *request, size_t len, char **err) {
  uint32_t heap = limited ? 1 : 0, args[2] = {0, (uint32_t)len};
  int status = call(h, "_initialize", NULL, 0, NULL, err);
  if (status == GOLEM_IMPORT_DONE) status = call(h, "import_init", &heap, 1, NULL, err);
  if (status == GOLEM_IMPORT_DONE) status = put(h, request, len, &args[0], err);
  return status == GOLEM_IMPORT_DONE ? step(h, "import_start", args, 2, err) : status;
}

int golem_import_give(golem_import *h, uint32_t kind, const uint8_t *bytes, size_t len, char **err) {
  uint32_t args[3] = {kind, 0, (uint32_t)len};
  int status = put(h, bytes, len, &args[1], err);
  return status == GOLEM_IMPORT_DONE ? step(h, "import_give", args, 3, err) : status;
}

int golem_import_result(golem_import *h, uint8_t **out, size_t *out_len, char **err) {
  uint32_t at = 0;
  int status = call(h, "import_result", NULL, 0, &at, err);
  if (status != GOLEM_IMPORT_DONE) return status;
  /* the length in four bytes, little-endian, and the bytes */
  const uint8_t *p = memory_of(h, at, 4);
  size_t len = p ? (size_t)p[0] | (size_t)p[1] << 8 | (size_t)p[2] << 16 | (size_t)p[3] << 24 : 0;
  if (p) p = memory_of(h, at, 4 + len);
  if (!p) { *err = message("import_result"); return GOLEM_IMPORT_BROKEN; }
  *out = malloc(len ? len : 1);
  if (!*out) { *err = message("out of memory"); return GOLEM_IMPORT_BROKEN; }
  memcpy(*out, p + 4, len);
  *out_len = len;
  return GOLEM_IMPORT_DONE;
}

uint64_t golem_import_used(golem_import *h) {
  uint64_t used = given(h) - left_of(h);
  return used < h->fuel ? used : h->fuel;
}

void golem_import_free_bytes(void *b) { free(b); }
