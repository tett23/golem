#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#if !defined(_WIN32)
#include <sys/file.h>
#endif

int golem_lock_font_output(int root)
{
#if defined(_WIN32)
    (void)root;
    errno = ENOTSUP;
    return -1;
#else
    return flock(root, LOCK_EX);
#endif
}

int golem_replace_font_output(const char* prepared, const char* output, int previous)
{
#if defined(__APPLE__)
    return renameatx_np(AT_FDCWD, prepared, AT_FDCWD, output, previous ? RENAME_SWAP : RENAME_EXCL);
#elif defined(__linux__)
    return renameat2(AT_FDCWD, prepared, AT_FDCWD, output, previous ? RENAME_EXCHANGE : RENAME_NOREPLACE);
#else
    (void)prepared;
    (void)output;
    (void)previous;
    errno = ENOTSUP;
    return -1;
#endif
}
