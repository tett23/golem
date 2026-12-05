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
    }
    return hs_main(argc, argv, &ZCMain_main_closure, config);
}
