/* The most memory that the process has had, in MB, for the limits of root
   ADR 0883. */
#ifdef _WIN32
#include <windows.h>
#include <psapi.h>
long golem_peak_memory(void) {
  PROCESS_MEMORY_COUNTERS m;
  return GetProcessMemoryInfo(GetCurrentProcess(), &m, sizeof m) ? (long)(m.PeakWorkingSetSize >> 20) : -1;
}
#else
#include <sys/resource.h>
long golem_peak_memory(void) {
  struct rusage u;
  if (getrusage(RUSAGE_SELF, &u) != 0) return -1;
#ifdef __APPLE__
  return u.ru_maxrss >> 20;
#else
  return u.ru_maxrss >> 10;
#endif
}
#endif
