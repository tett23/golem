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

#if defined(__APPLE__)
#include <dlfcn.h>
#include <pthread.h>
#include <pthread/qos.h>
#include <stdlib.h>

/* PoC: every thread of the runtime runs in the QoS class of GOLEM_POC_QOS. */
static qos_class_t poc_qos(void)
{
    const char *q = getenv("GOLEM_POC_QOS");
    if (!q) return QOS_CLASS_UNSPECIFIED;
    return q[0] == 'i' ? QOS_CLASS_USER_INTERACTIVE : QOS_CLASS_USER_INITIATED;
}

int pthread_create(pthread_t *restrict t, const pthread_attr_t *restrict a, void *(*f)(void *), void *restrict x)
{
    static int (*real)(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *);
    if (!real) real = (int (*)(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *))dlsym(RTLD_NEXT, "pthread_create");
    qos_class_t q = poc_qos();
    if (q == QOS_CLASS_UNSPECIFIED) return real(t, a, f, x);
    pthread_attr_t mine;
    if (a) mine = *a; else pthread_attr_init(&mine);
    pthread_attr_set_qos_class_np(&mine, q, 0);
    return real(t, &mine, f, x);
}
#endif

int main(int argc, char *argv[])
{
    const char *command = first_argument(argc, argv);
#if defined(__APPLE__)
    if (poc_qos() != QOS_CLASS_UNSPECIFIED) pthread_set_qos_class_self_np(poc_qos(), 0);
#endif
    RtsConfig config = defaultRtsConfig;
    config.rts_hs_main = true;
    config.rts_opts_enabled = RtsOptsAll;
    /* -I0: a build that waits for a processor is not idle, and a major
     * collection in each such pause copies the whole book again. */
    config.rts_opts = "-N -A64m -I0";
    if (strcmp(command, "lsp") == 0 || strcmp(command, "check") == 0 ||
        strcmp(command, "--version") == 0) {
        config.rts_opts = getNumberOfProcessors() == 1 ? "-N1 -A64m" : "-N2 -A64m";
    }
    return hs_main(argc, argv, &ZCMain_main_closure, config);
}
