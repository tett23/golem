/* Choose the native executable's RTS profile before Haskell runs (root ADR 0590). */
#include <Rts.h>
#include <rts/Main.h>
#include <rts/OSThreads.h>
#include <string.h>

extern StgClosure ZCMain_main_closure;

/* Inspect only the first argument that GHC will pass to the CLI.
 * GHC itself still handles and validates all the arguments.
 */
static const char *first_argument(int argc, char *argv[])
{
    bool in_rts = false;
    for (int i = 1; i < argc; ++i) {
        const char *arg = argv[i];
        if (strcmp(arg, "--RTS") == 0) {
            return i + 1 < argc ? argv[i + 1] : "";
        }
        if (strcmp(arg, "--") == 0) {
            return arg;
        }
        if (strcmp(arg, "+RTS") == 0) {
            in_rts = true;
        } else if (strcmp(arg, "-RTS") == 0) {
            in_rts = false;
        } else if (!in_rts) {
            return arg;
        }
    }
    return "";
}

/* Whether golem build is asked for the detailed timings, which read the
 * statistics of the garbage collector (root ADR 0831). GHC keeps them only
 * when it is told to at the start. An argument that only looks like the
 * option costs the statistics and nothing else.
 */
static bool detailed_timings(int argc, char *argv[])
{
    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--timings-detail") == 0) {
            return true;
        }
    }
    return false;
}

int main(int argc, char *argv[])
{
    const char *command = first_argument(argc, argv);
    RtsConfig config = defaultRtsConfig;
    config.rts_hs_main = true;
    config.rts_opts_enabled = RtsOptsSafeOnly;
    config.rts_opts = "-N -A64m";
    if (strcmp(command, "lsp") == 0 || strcmp(command, "check") == 0 ||
        strcmp(command, "--version") == 0) {
        config.rts_opts = getNumberOfProcessors() == 1 ? "-N1 -A64m" : "-N2 -A64m";
        /* the server reads how much lives to know which books to keep (root ADR 0896) */
        if (strcmp(command, "lsp") == 0) {
            config.rts_opts = getNumberOfProcessors() == 1 ? "-N1 -A64m -T" : "-N2 -A64m -T";
        }
    } else if (strcmp(command, "build") == 0 && detailed_timings(argc, argv)) {
        config.rts_opts = "-N -A64m -T";
    }
    return hs_main(argc, argv, &ZCMain_main_closure, config);
}
