/* The lock of the project directory on Windows (root ADR 0668), as
   output_lock.c locks it with flock elsewhere: the directory itself is the
   lock, so a build leaves no lock file in the project. The directory is
   opened with FILE_FLAG_BACKUP_SEMANTICS, which a directory needs, and
   sharing every access, so that the lock stops only another lock; the
   exclusive LockFileEx waits until the other holder closes its handle,
   which the system also does when that process ends. */
#include <windows.h>

/* The handle that holds the lock, or NULL with the error in GetLastError. */
void *golem_lock_directory(const wchar_t *path) {
    HANDLE dir = CreateFileW(path, GENERIC_READ,
                             FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                             NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (dir == INVALID_HANDLE_VALUE) return NULL;
    OVERLAPPED whole = {0};
    if (!LockFileEx(dir, LOCKFILE_EXCLUSIVE_LOCK, 0, MAXDWORD, MAXDWORD, &whole)) {
        DWORD error = GetLastError();
        CloseHandle(dir);
        SetLastError(error);
        return NULL;
    }
    return dir;
}

/* Closing the handle releases the lock. */
void golem_unlock_directory(void *dir) {
    CloseHandle((HANDLE)dir);
}
