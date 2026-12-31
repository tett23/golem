/* The machine code of the module of golem import latex, in the executable
   (root ADR 0883): the bytes of third_party/latex-import/latex-import.cwasm
   between two symbols, for Golem.Cli.LatexImport.Module. The compiler finds
   the file through extra-include-dirs of cabal.project.local, which
   scripts/latex-import-wasm.sh writes. */

#if !__has_include("latex-import.cwasm")
#error "golem import latex needs its wasm module, which is not built yet. Run: sh scripts/latex-import-wasm.sh (root ADR 0883)"
#else

#if defined(__APPLE__)
#define SECTION ".section __TEXT,__const\n"
#define SYMBOL(name) "_" name
#define RESTORE ".text\n"
#elif defined(_WIN32)
#define SECTION ".section .rdata,\"dr\"\n"
#define SYMBOL(name) name
#define RESTORE ".text\n"
#else
#define SECTION ".section .rodata\n"
#define SYMBOL(name) name
#define RESTORE ".previous\n"
#endif

/* the byte after the end keeps the end symbol inside the section */
__asm__(
    SECTION
    ".globl " SYMBOL("golem_latex_import") "\n"
    ".globl " SYMBOL("golem_latex_import_end") "\n"
    ".balign 16\n"
    SYMBOL("golem_latex_import") ":\n"
    ".incbin \"latex-import.cwasm\"\n"
    SYMBOL("golem_latex_import_end") ":\n"
    ".byte 0\n"
    RESTORE
);

#endif
