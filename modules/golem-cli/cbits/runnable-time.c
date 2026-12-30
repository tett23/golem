/* The time the threads of this process were ready to run, in nanoseconds:
 * on a CPU or waiting for one, added up over the threads (root ADR 0831).
 * Less the CPU time, it is the time the system kept them waiting. Returns 0
 * and fills total, or -1 where the system does not tell it.
 */
#if defined(__APPLE__) && defined(__MACH__)

#include <libproc.h>
#include <mach/mach_time.h>
#include <stdint.h>
#include <sys/resource.h>
#include <unistd.h>

int golem_runnable_ns(uint64_t *total)
{
    struct rusage_info_v4 usage;
    mach_timebase_info_data_t base;
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&usage) != 0 ||
        mach_timebase_info(&base) != 0 || base.denom == 0) {
        return -1;
    }
    /* ri_runnable_time is in the units of mach_absolute_time */
    *total = (uint64_t)((unsigned __int128)usage.ri_runnable_time * base.numer / base.denom);
    return 0;
}

#elif defined(__linux__)

#include <dirent.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>

/* /proc/self/task/TID/schedstat: the time on a CPU, the time waiting for
 * one and the number of turns. A thread that ended takes its time with it. */
int golem_runnable_ns(uint64_t *total)
{
    DIR *tasks = opendir("/proc/self/task");
    if (!tasks) return -1;
    uint64_t sum = 0;
    const struct dirent *entry;
    while ((entry = readdir(tasks))) {
        if (entry->d_name[0] == '.') continue;
        char path[64];
        const int length = snprintf(path, sizeof path, "/proc/self/task/%.20s/schedstat", entry->d_name);
        if (length < 0 || (size_t)length >= sizeof path) continue;
        FILE *file = fopen(path, "r");
        if (!file) continue;
        uint64_t running = 0;
        uint64_t waiting = 0;
        if (fscanf(file, "%" SCNu64 " %" SCNu64, &running, &waiting) == 2) sum += running + waiting;
        fclose(file);
    }
    closedir(tasks);
    /* a kernel without the statistics gives zeros */
    if (sum == 0) return -1;
    *total = sum;
    return 0;
}

#else

#include <stdint.h>

int golem_runnable_ns(uint64_t *total)
{
    (void)total;
    return -1;
}

#endif
