/* The ICC profile Japan Color 2011 Coated, which golem new writes into a
   project for print (root ADR 0829): the bytes of
   data/icc/JapanColor2011Coated.icc between two symbols, for
   Golem.Driver.New.Profile. The assembler finds the file through the
   include-dirs of the cabal file.

   SHA-256 of the file:
   73202ea802e57a63a0be05ed993fde8e4d51cc436120e6c47815ce785ff42916

   cabal does not compile this source again when only the profile changes, so
   a change of the profile changes the SHA-256 above too; otherwise the old
   bytes stay in the object, and the test of root ADR 0829 I1 fails. */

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
    ".globl " SYMBOL("golem_japan_color_2011_coated") "\n"
    ".globl " SYMBOL("golem_japan_color_2011_coated_end") "\n"
    ".balign 16\n"
    SYMBOL("golem_japan_color_2011_coated") ":\n"
    ".incbin \"icc/JapanColor2011Coated.icc\"\n"
    SYMBOL("golem_japan_color_2011_coated_end") ":\n"
    ".byte 0\n"
    RESTORE
);
