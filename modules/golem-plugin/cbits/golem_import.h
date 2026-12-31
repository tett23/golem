#ifndef GOLEM_IMPORT_H
#define GOLEM_IMPORT_H
#include <stddef.h>
#include <stdint.h>

/* The host of the module of golem import latex (root ADR 0883): one instance
   for one import. The module gets no file, no clock and no environment; it
   asks for a file by its answer, and the caller hands the bytes over. */
typedef struct golem_import golem_import;

/* The answers of golem_import_start and golem_import_give. The first three
   are those of the module. */
#define GOLEM_IMPORT_DONE 0
#define GOLEM_IMPORT_FILE 1
#define GOLEM_IMPORT_HEAP 2
#define GOLEM_IMPORT_FUEL 3
#define GOLEM_IMPORT_BROKEN 4

/* The machine code of a module, for every processor of this architecture and
   system, that golem_import_open reads; NULL and a malloc'd message for a
   module that does not compile or has an import that the host does not
   answer. */
uint8_t *golem_import_compile(const uint8_t *wasm, size_t len, size_t *out_len, char **err);

/* An instance of machine code, which must be of golem_import_compile: other
   bytes could run as any code. memory_limit is in bytes, -1 for none. The
   fuel is given after the instantiation, whose own depends on how the module
   was loaded. */
golem_import *golem_import_open(const uint8_t *code, size_t len, uint64_t fuel, int64_t memory_limit, char **err);
void golem_import_free(golem_import *h);

/* One step of the module: the request, or the answer to its question for a
   file, of a kind that the module and the caller agree on. With limited 1 the
   module keeps its heap within the limit of golem import latex, else below
   the 4 GiB of wasm32. *err is set for GOLEM_IMPORT_BROKEN. */
int golem_import_start(golem_import *h, int limited, const uint8_t *request, size_t len, char **err);
int golem_import_give(golem_import *h, uint32_t kind, const uint8_t *bytes, size_t len, char **err);

/* The bytes of the last answer of the module, malloc'd: the path it asks
   for, or the import. The return is GOLEM_IMPORT_DONE, or as of a step. */
int golem_import_result(golem_import *h, uint8_t **out, size_t *out_len, char **err);

/* The fuel used since the instantiation. */
uint64_t golem_import_used(golem_import *h);
void golem_import_free_bytes(void *b);

#endif
