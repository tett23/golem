#include "golem_emet.h"

#include <stdlib.h>
#include <emet.h>
#if defined(_WIN32)
#include <windows.h>
static SRWLOCK g_parser_lock = SRWLOCK_INIT;
#define PARSER_LOCK() AcquireSRWLockExclusive(&g_parser_lock)
#define PARSER_UNLOCK() ReleaseSRWLockExclusive(&g_parser_lock)
#elif defined(__wasm__)
#define PARSER_LOCK() ((void)0)
#define PARSER_UNLOCK() ((void)0)
#else
#include <pthread.h>
static pthread_mutex_t g_parser_lock = PTHREAD_MUTEX_INITIALIZER;
#define PARSER_LOCK() pthread_mutex_lock(&g_parser_lock)
#define PARSER_UNLOCK() pthread_mutex_unlock(&g_parser_lock)
#endif

static void write_out(EmetBytes buf, uint8_t **out_ptr, size_t *out_len, size_t *out_cap) {
  if (out_ptr) *out_ptr = buf.ptr;
  if (out_len) *out_len = buf.len;
  if (out_cap) *out_cap = buf.cap;
}

static GolemEmetHostEffectFn g_host_effect_fn = NULL;
static GolemEmetHostModuleFn g_host_module_fn = NULL;

static int32_t host_effect_trampoline(
    void *user_data,
    const uint8_t *effect_ptr,
    size_t effect_len,
    const uint8_t *op_ptr,
    size_t op_len,
    const uint8_t *args_cbor_ptr,
    size_t args_cbor_len,
    EmetBytes *out_result_cbor
) {
  GolemEmetHostEffectFn fn = g_host_effect_fn;
  if (!fn) return 1;
  uint8_t *res_ptr = NULL;
  size_t res_len = 0;
  int32_t rc = fn((uintptr_t)user_data, effect_ptr, effect_len, op_ptr, op_len, args_cbor_ptr, args_cbor_len, &res_ptr, &res_len);
  if (out_result_cbor) {
    *out_result_cbor = emet_bytes_new(res_ptr, res_len);
  }
  free(res_ptr);
  return rc;
}

static int32_t host_module_trampoline(
    void *user_data,
    const uint8_t *module_ptr,
    size_t module_len,
    const uint8_t *fn_ptr,
    size_t fn_len,
    const uint8_t *args_cbor_ptr,
    size_t args_cbor_len,
    EmetBytes *out_result_cbor
) {
  GolemEmetHostModuleFn fn = g_host_module_fn;
  if (!fn) return 1;
  uint8_t *res_ptr = NULL;
  size_t res_len = 0;
  int32_t rc = fn((uintptr_t)user_data, module_ptr, module_len, fn_ptr, fn_len, args_cbor_ptr, args_cbor_len, &res_ptr, &res_len);
  if (out_result_cbor) {
    *out_result_cbor = emet_bytes_new(res_ptr, res_len);
  }
  free(res_ptr);
  return rc;
}

EmetEngine *golem_emet_engine_new(void) {
  return emet_engine_new();
}

void golem_emet_engine_free(EmetEngine *engine) {
  emet_engine_free(engine);
}

int32_t golem_emet_set_host_callback(
    EmetEngine *engine,
    GolemEmetHostEffectFn callback,
    uintptr_t user_key
) {
  if (!callback) {
    return emet_engine_set_host_callback(engine, NULL, NULL);
  }
  g_host_effect_fn = callback;
  return emet_engine_set_host_callback(engine, host_effect_trampoline, (void *)user_key);
}

int32_t golem_emet_register_host_module(
    EmetEngine *engine,
    const uint8_t *spec_cbor_ptr,
    size_t spec_cbor_len,
    GolemEmetHostModuleFn callback,
    uintptr_t user_key,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
) {
  EmetBytes diag = {NULL, 0, 0};
  if (callback) {
    g_host_module_fn = callback;
  }
  int32_t rc = emet_engine_register_host_module_cbor(
      engine,
      spec_cbor_ptr,
      spec_cbor_len,
      callback ? host_module_trampoline : NULL,
      (void *)user_key,
      &diag
  );
  write_out(diag, out_ptr, out_len, out_cap);
  return rc;
}

int32_t golem_emet_load_memory_project(
    const EmetEngine *engine,
    const uint8_t *files_cbor_ptr,
    size_t files_cbor_len,
    EmetProgram **out_program,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
) {
  EmetBytes diag = {NULL, 0, 0};
  int32_t rc = emet_load_memory_project(engine, files_cbor_ptr, files_cbor_len, out_program, &diag);
  write_out(diag, out_ptr, out_len, out_cap);
  return rc;
}

void golem_emet_program_free(EmetProgram *program) {
  emet_program_free(program);
}

int32_t golem_emet_program_exports_cbor(
    const EmetProgram *program,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
) {
  EmetBytes resp = {NULL, 0, 0};
  int32_t rc = emet_program_exports_cbor(program, &resp);
  write_out(resp, out_ptr, out_len, out_cap);
  return rc;
}

int32_t golem_emet_call_cbor(
    const EmetProgram *program,
    const uint8_t *req_cbor_ptr,
    size_t req_cbor_len,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
) {
  EmetBytes resp = {NULL, 0, 0};
  int32_t rc = emet_call_cbor(program, req_cbor_ptr, req_cbor_len, &resp);
  write_out(resp, out_ptr, out_len, out_cap);
  return rc;
}

int32_t golem_emet_compile_cbor(
    const EmetProgram *program,
    const uint8_t *req_cbor_ptr,
    size_t req_cbor_len,
    uint8_t **out_art_ptr,
    size_t *out_art_len,
    size_t *out_art_cap,
    uint8_t **out_resp_ptr,
    size_t *out_resp_len,
    size_t *out_resp_cap
) {
  EmetBytes artifact = {NULL, 0, 0};
  EmetBytes resp = {NULL, 0, 0};
  int32_t rc = emet_compile_cbor(program, req_cbor_ptr, req_cbor_len, &artifact, &resp);
  write_out(artifact, out_art_ptr, out_art_len, out_art_cap);
  write_out(resp, out_resp_ptr, out_resp_len, out_resp_cap);
  return rc;
}

int32_t golem_emet_ide_query_cbor(
    const EmetEngine *engine,
    const uint8_t *req_cbor_ptr,
    size_t req_cbor_len,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
) {
  EmetBytes resp = {NULL, 0, 0};
  int32_t rc = emet_ide_query_cbor(engine, req_cbor_ptr, req_cbor_len, &resp);
  write_out(resp, out_ptr, out_len, out_cap);
  return rc;
}

int32_t golem_emet_explain_cbor(
    const uint8_t *code_ptr,
    size_t code_len,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
) {
  EmetBytes resp = {NULL, 0, 0};
  int32_t rc = emet_explain_cbor(code_ptr, code_len, &resp);
  write_out(resp, out_ptr, out_len, out_cap);
  return rc;
}

static int32_t parser_trampoline(
    void *user_data,
    const uint8_t *src,
    size_t src_len,
    uint8_t **out_cbor,
    size_t *out_len
) {
  GolemEmetParserFn fn = (GolemEmetParserFn)user_data;
  if (!fn) return 2;
  PARSER_LOCK();
  int32_t rc = fn(src, src_len, out_cbor, out_len);
  PARSER_UNLOCK();
  return rc;
}

static void parser_free(void *user_data, uint8_t *ptr, size_t len) {
  (void)user_data;
  (void)len;
  free(ptr);
}

int32_t golem_emet_set_parser_callback(GolemEmetParserFn fn) {
  return emet_set_parser_callback(parser_trampoline, parser_free, (void *)fn);
}

void golem_emet_grammar_source(uint8_t **out_ptr, size_t *out_len, size_t *out_cap) {
  write_out(emet_grammar_source(), out_ptr, out_len, out_cap);
}

void golem_emet_bytes_free(uint8_t *ptr, size_t len, size_t cap) {
  EmetBytes buf = {ptr, len, cap};
  emet_buffer_free(buf);
}
