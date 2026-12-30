#ifndef GOLEM_EMET_H
#define GOLEM_EMET_H

#include <stddef.h>
#include <stdint.h>

typedef struct EmetEngine EmetEngine;
typedef struct EmetProgram EmetProgram;

typedef int32_t (*GolemEmetHostEffectFn)(
    uintptr_t user_key,
    const uint8_t *effect_ptr,
    size_t effect_len,
    const uint8_t *op_ptr,
    size_t op_len,
    const uint8_t *args_cbor_ptr,
    size_t args_cbor_len,
    uint8_t **out_ptr,
    size_t *out_len
);

typedef int32_t (*GolemEmetHostModuleFn)(
    uintptr_t user_key,
    const uint8_t *module_ptr,
    size_t module_len,
    const uint8_t *fn_ptr,
    size_t fn_len,
    const uint8_t *args_cbor_ptr,
    size_t args_cbor_len,
    uint8_t **out_ptr,
    size_t *out_len
);

EmetEngine *golem_emet_engine_new(void);
void golem_emet_engine_free(EmetEngine *engine);

int32_t golem_emet_set_host_callback(
    EmetEngine *engine,
    GolemEmetHostEffectFn callback,
    uintptr_t user_key
);

int32_t golem_emet_register_host_module(
    EmetEngine *engine,
    const uint8_t *spec_cbor_ptr,
    size_t spec_cbor_len,
    GolemEmetHostModuleFn callback,
    uintptr_t user_key,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
);

int32_t golem_emet_load_memory_project(
    const EmetEngine *engine,
    const uint8_t *files_cbor_ptr,
    size_t files_cbor_len,
    EmetProgram **out_program,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
);

void golem_emet_program_free(EmetProgram *program);

int32_t golem_emet_program_exports_cbor(
    const EmetProgram *program,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
);

int32_t golem_emet_call_cbor(
    const EmetProgram *program,
    const uint8_t *req_cbor_ptr,
    size_t req_cbor_len,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
);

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
);

int32_t golem_emet_ide_query_cbor(
    const EmetEngine *engine,
    const uint8_t *req_cbor_ptr,
    size_t req_cbor_len,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
);

int32_t golem_emet_explain_cbor(
    const uint8_t *code_ptr,
    size_t code_len,
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
);

typedef int32_t (*GolemEmetParserFn)(
    const uint8_t *source_ptr,
    size_t source_len,
    uint8_t **out_cbor_ptr,
    size_t *out_cbor_len
);

int32_t golem_emet_set_parser_callback(GolemEmetParserFn fn);

void golem_emet_grammar_source(
    uint8_t **out_ptr,
    size_t *out_len,
    size_t *out_cap
);

void golem_emet_bytes_free(uint8_t *ptr, size_t len, size_t cap);

#endif /* GOLEM_EMET_H */
