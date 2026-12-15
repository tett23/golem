/* The lock of a project on Windows (root ADR 0668). A directory cannot be
   locked with LockFileEx, so the lock is a named mutex of the session:
   golem processes that build the same project wait for each other, the
   project gets no lock file, and the system releases the mutex when its
   owner ends. Golem.Driver names it from the key below, and acquires and
   releases it on one bound thread, since a mutex belongs to a thread. */
#include <windows.h>

/* The key of a project: the full path of GetFullPathNameW, without
   trailing separators (but the one of a drive's root), upper-cased as the
   file system compares names. Its length, or 0 with the error in
   GetLastError. */
int golem_project_key(const wchar_t *path, wchar_t *out, int capacity) {
    DWORD n = GetFullPathNameW(path, (DWORD)capacity, out, NULL);
    if (n == 0) return 0;
    if (n >= (DWORD)capacity) {
        SetLastError(ERROR_FILENAME_EXCED_RANGE);
        return 0;
    }
    while (n > 3 && (out[n - 1] == L'\\' || out[n - 1] == L'/')) out[--n] = L'\0';
    CharUpperBuffW(out, n);
    return (int)n;
}

/* Waits for the mutex of the name and returns it, owned; an abandoned
   mutex, whose owner ended, is owned too. NULL with the error in
   GetLastError. */
void *golem_lock_project(const wchar_t *name) {
    HANDLE mutex = CreateMutexW(NULL, FALSE, name);
    if (mutex == NULL) return NULL;
    DWORD waited = WaitForSingleObject(mutex, INFINITE);
    if (waited != WAIT_OBJECT_0 && waited != WAIT_ABANDONED) {
        DWORD error = waited == WAIT_FAILED ? GetLastError() : ERROR_INVALID_HANDLE;
        CloseHandle(mutex);
        SetLastError(error);
        return NULL;
    }
    return mutex;
}

void golem_unlock_project(void *mutex) {
    ReleaseMutex((HANDLE)mutex);
    CloseHandle((HANDLE)mutex);
}
