/* Proof of concept: the instructions retired and the CPU time of this process. */
#include <libproc.h>
#include <stdint.h>
#include <sys/resource.h>
#include <unistd.h>

int golem_usage(uint64_t *instructions, uint64_t *footprint, uint64_t *peak)
{
    struct rusage_info_v4 usage;
    struct rusage self;
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&usage) != 0) return -1;
    if (getrusage(RUSAGE_SELF, &self) != 0) return -1;
    *instructions = usage.ri_instructions;
    *footprint = usage.ri_phys_footprint;
    *peak = (uint64_t)self.ru_maxrss;
    return 0;
}
