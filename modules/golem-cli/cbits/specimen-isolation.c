#include <stdbool.h>

#if defined(__APPLE__) && defined(__MACH__)
#include <crt_externs.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <sandbox.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static bool descriptors_closed;

/* Do this before GHC initializes its own event descriptors. The caller owns
 * the three transport descriptors. Enumerate the actual inherited descriptors
 * rather than imposing an upper bound based on a resource limit. */
void golem_specimen_prepare(void)
{
    DIR *directory = opendir("/dev/fd");
    if (!directory) return;

    const int own_descriptor = dirfd(directory);
    bool ok = own_descriptor >= 0;
    int *inherited = NULL;
    size_t count = 0;
    size_t capacity = 0;
    while (ok) {
        errno = 0;
        const struct dirent *entry = readdir(directory);
        if (!entry) {
            ok = errno == 0;
            break;
        }
        char *end = NULL;
        const long fd = strtol(entry->d_name, &end, 10);
        if (end == entry->d_name || *end != '\0' || fd < 3 ||
            fd > INT_MAX || fd == own_descriptor) continue;
        if (count == capacity) {
            if (capacity > ((size_t)-1) / 2 / sizeof(int)) {
                ok = false;
                break;
            }
            capacity = capacity ? capacity * 2 : 16;
            int *grown = realloc(inherited, capacity * sizeof(int));
            if (!grown) {
                ok = false;
                break;
            }
            inherited = grown;
        }
        inherited[count++] = (int)fd;
    }
    if (closedir(directory) != 0) ok = false;
    for (size_t i = 0; i < count; ++i) {
        if (close(inherited[i]) != 0 && errno != EBADF) ok = false;
    }
    free(inherited);
    descriptors_closed = ok;
}


/* Darwin runs this before main and before any GHC runtime descriptors are
 * allocated. Only the first Golem argument can select the specimen path. */
__attribute__((constructor))
static void prepare_specimen_cli(void)
{
    char *const *argv = *_NSGetArgv();
    const int argc = *_NSGetArgc();
    bool in_rts = false;
    for (int i = 1; i < argc; ++i) {
        const char *arg = argv[i];
        if (strcmp(arg, "--RTS") == 0) {
            if (i + 1 < argc && strcmp(argv[i + 1], "specimen") == 0)
                golem_specimen_prepare();
            return;
        }
        if (strcmp(arg, "+RTS") == 0) in_rts = true;
        else if (strcmp(arg, "-RTS") == 0) in_rts = false;
        else if (!in_rts) {
            if (strcmp(arg, "specimen") == 0) golem_specimen_prepare();
            return;
        }
    }
}

/* Enter once on the specimen path, before reading even the request header.
 * The profile is compiled into the executable and accepts no parameters.
 * The in-memory renderer needs no file, socket, Mach service, or child
 * process. GHC asks the kernel for system attributes when it is running. */
int golem_specimen_isolate(void)
{
    if (!descriptors_closed) return 0;

    static const char profile[] =
        "(version 1) "
        "(deny default) "
        "(allow sysctl-read)";
    /* The OS can print its own error on a refused profile. Keep stderr
     * as the CLI's JSON channel and restore the caller's descriptor before
     * parsing any input. Neither temporary descriptor survives setup. */
    const int saved_stderr = fcntl(STDERR_FILENO, F_DUPFD_CLOEXEC, 3);
    if (saved_stderr < 0) return 0;
    const int sink = open("/dev/null", O_WRONLY | O_CLOEXEC);
    if (sink < 0) {
        close(saved_stderr);
        return 0;
    }
    if (dup2(sink, STDERR_FILENO) < 0) {
        close(sink);
        close(saved_stderr);
        return 0;
    }
    close(sink);

    char *error = NULL;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    const int result = sandbox_init(profile, 0, &error);
    if (error) sandbox_free_error(error);
#pragma clang diagnostic pop
    const int restored = dup2(saved_stderr, STDERR_FILENO);
    const int closed = close(saved_stderr);
    return result == 0 && restored >= 0 && closed == 0;
}

#else

void golem_specimen_prepare(void) {}
int golem_specimen_isolate(void) { return 0; }

#endif
