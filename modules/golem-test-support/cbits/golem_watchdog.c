/* The watchdog of Golem.TestSupport.Watchdog (docs/adr ADR 0117).

   A POSIX thread of its own, outside the Haskell runtime: it reads the
   table of the running tests once a second and, when a test has run for
   longer than its limit, or when no test has run for longer than the
   limit since the last one ended, writes what it knows to the standard
   error and aborts the process. It never calls into Haskell and takes no
   capability, so it fires even when every Haskell thread is stuck,
   including a runtime that waits for a garbage collection that never
   starts (scripts/ci/rts-capabilities.sh, the roadmap's unsafe FFI
   calls).

   The table also holds the resources of tasty that are being acquired
   or released (root ADR 0528): while one is, the time with no test
   running is not counted, and it restarts when the resource is done.
   They have no limit of their own; the report names their groups.

   Before it aborts, it lists the child processes of this process and
   the threads of each, and the threads of this process, with their
   states and the kernel functions they sleep in (root ADR 0501). On
   Linux it reads /proc with open, read, close and getdents64 into fixed
   buffers on the stack, without malloc, so that a thread stuck while it
   holds the lock of malloc does not stop it; elsewhere it writes one
   line that there is no /proc.

   With the cabal flag debug-rts (GOLEM_DEBUG_RTS), it then pauses the
   Haskell runtime with rts_pause and writes every Haskell thread, its
   state and why it is blocked, with printAllThreads of the debug RTS
   (root ADR 0520). The suites are then linked with -debug: only the
   debug RTS has printAllThreads. A second timer aborts the process when
   rts_pause has not returned in 10 seconds, without the threads. The
   non-threaded runtime cannot be paused, and one line says so instead.

   The Haskell side calls the functions below as unsafe foreign calls;
   each of them only takes the table's lock for a copy or a store. */
#ifdef __linux__
#define _GNU_SOURCE
#include <fcntl.h>
#include <sys/syscall.h>
#endif
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#ifdef GOLEM_DEBUG_RTS
#include "Rts.h"
/* in the debug RTS alone, and declared by no installed header */
extern void printAllThreads(void);
#endif

#define SLOTS 1024
#define NAME_MAX_BYTES 1024

/* A slot holds a test that runs, or a resource of tasty that is being
   acquired or released (root ADR 0528). */
struct slot {
  int used;
  int resource;
  double started;
  char name[NAME_MAX_BYTES];
};

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static struct slot slots[SLOTS];
static int started = 0;
static long limit_seconds = 0;
static double last_beat = 0;
static double last_change = 0;

static double now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}

/* Writes the whole text to the standard error, unbuffered. */
static void say(const char *text) {
  size_t left = strlen(text);
  while (left > 0) {
    ssize_t n = write(2, text, left);
    if (n <= 0) return;
    text += n;
    left -= (size_t)n;
  }
}

#ifdef __linux__
/* At most this many children, threads of a child, and threads of this
   process are listed; a line says how many more there are. */
#define LIST_MAX 64

/* An entry of getdents64(2). */
struct entry64 {
  unsigned long long d_ino;
  long long d_off;
  unsigned short d_reclen;
  unsigned char d_type;
  char d_name[];
};

/* Reads at most size - 1 bytes of a file into buf, ended by a NUL: the
   number of bytes, or -1 when it cannot be opened or read. */
static long read_small(const char *path, char *buf, size_t size) {
  int fd = open(path, O_RDONLY | O_CLOEXEC);
  if (fd < 0) return -1;
  size_t got = 0;
  while (got < size - 1) {
    ssize_t n = read(fd, buf + got, size - 1 - got);
    if (n < 0) {
      close(fd);
      return -1;
    }
    if (n == 0) break;
    got += (size_t)n;
  }
  close(fd);
  buf[got] = 0;
  return (long)got;
}

/* What the stat of a process or a thread says; ? for what cannot be read. */
struct stat_line {
  int ok;
  long ppid;
  char name[256];
  char state[16];
};

/* Reads DIR/stat. The name is between the first ( and the last ); the
   fields are counted after the last ), as the name may hold spaces and ). */
static void read_stat(const char *dir, struct stat_line *s) {
  char path[128], buf[1024];
  s->ok = 0;
  s->ppid = -1;
  snprintf(s->name, sizeof s->name, "?");
  snprintf(s->state, sizeof s->state, "?");
  snprintf(path, sizeof path, "%s/stat", dir);
  if (read_small(path, buf, sizeof buf) < 0) return;
  char *first = strchr(buf, '('), *last = strrchr(buf, ')');
  if (first == NULL || last == NULL || last < first) return;
  size_t len = (size_t)(last - first - 1);
  if (len >= sizeof s->name) len = sizeof s->name - 1;
  memcpy(s->name, first + 1, len);
  s->name[len] = 0;
  char *p = last + 1;
  while (*p == ' ') p++;
  size_t k = 0;
  while (p[k] != 0 && p[k] != ' ' && k < sizeof s->state - 1) k++;
  if (k == 0) return;
  memcpy(s->state, p, k);
  s->state[k] = 0;
  p += k;
  while (*p == ' ') p++;
  if (*p < '0' || *p > '9') return;
  s->ppid = strtol(p, NULL, 10);
  s->ok = 1;
}

/* Reads DIR/wchan into out: ? when it cannot be read. */
static void read_wchan(const char *dir, char *out, size_t size) {
  char path[128];
  snprintf(path, sizeof path, "%s/wchan", dir);
  long n = read_small(path, out, size);
  if (n <= 0) {
    snprintf(out, size, "?");
    return;
  }
  if (out[n - 1] == '\n') out[n - 1] = 0;
}

static int is_number(const char *s) {
  if (*s == 0) return 0;
  for (; *s != 0; s++)
    if (*s < '0' || *s > '9') return 0;
  return 1;
}

/* Calls each on the entries of the directory whose names are numbers. */
static void each_number(const char *path, void (*each)(const char *, void *), void *context) {
  int fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  if (fd < 0) return;
  union {
    char bytes[4096];
    unsigned long long align;
  } buf;
  for (;;) {
    long n = syscall(SYS_getdents64, fd, buf.bytes, sizeof buf.bytes);
    if (n <= 0) break;
    for (long off = 0; off < n;) {
      struct entry64 *e = (struct entry64 *)(void *)(buf.bytes + off);
      if (is_number(e->d_name)) each(e->d_name, context);
      off += e->d_reclen;
    }
  }
  close(fd);
}

struct threads_context {
  const char *dir;
  const char *prefix;
  int count;
};

/* The line of a thread: PREFIX<tid> (<name>) state <state> wchan <wchan>. */
static void list_thread(const char *tid, void *v) {
  struct threads_context *c = v;
  if (++c->count > LIST_MAX) return;
  char dir[128], wchan[128], line[512];
  struct stat_line s;
  snprintf(dir, sizeof dir, "%s/task/%s", c->dir, tid);
  read_stat(dir, &s);
  read_wchan(dir, wchan, sizeof wchan);
  snprintf(line, sizeof line, "%s%s (%s) state %s wchan %s\n", c->prefix, tid, s.name, s.state, wchan);
  say(line);
}

/* The lines of the threads of the process of DIR, then how many more
   there are than LIST_MAX, of WHOSE. */
static void list_threads(const char *dir, const char *prefix, const char *whose) {
  char path[128], line[256];
  struct threads_context c = {dir, prefix, 0};
  snprintf(path, sizeof path, "%s/task", dir);
  each_number(path, list_thread, &c);
  if (c.count > LIST_MAX) {
    snprintf(line, sizeof line, "watchdog: %d more threads of %s are not listed\n", c.count - LIST_MAX, whose);
    say(line);
  }
}

struct children_context {
  long self;
  int count;
};

/* The line of a child process of this one, then the lines of its threads. */
static void list_child(const char *pid, void *v) {
  struct children_context *c = v;
  char dir[64], wchan[128], prefix[96], line[512];
  struct stat_line s;
  snprintf(dir, sizeof dir, "/proc/%s", pid);
  read_stat(dir, &s);
  if (!s.ok || s.ppid != c->self) return;
  if (++c->count > LIST_MAX) return;
  read_wchan(dir, wchan, sizeof wchan);
  snprintf(line, sizeof line, "watchdog: child %s (%s) state %s wchan %s\n", pid, s.name, s.state, wchan);
  say(line);
  snprintf(prefix, sizeof prefix, "watchdog: child %s thread ", pid);
  list_threads(dir, prefix, pid);
}
#endif

/* The child processes of this process and their threads, then the
   threads of this process (root ADR 0501). */
static void list_processes(void) {
#ifdef __linux__
  int fd = open("/proc/self/stat", O_RDONLY | O_CLOEXEC);
  if (fd >= 0) {
    char line[128];
    struct children_context c = {(long)getpid(), 0};
    close(fd);
    each_number("/proc", list_child, &c);
    if (c.count > LIST_MAX) {
      snprintf(line, sizeof line, "watchdog: %d more child processes are not listed\n", c.count - LIST_MAX);
      say(line);
    } else if (c.count == 0) {
      say("watchdog: no child process\n");
    }
    list_threads("/proc/self", "watchdog: thread ", "this process");
    return;
  }
#endif
  say("watchdog: no /proc, so the processes are not listed\n");
}

#ifdef GOLEM_DEBUG_RTS
/* How long rts_pause may take before the process aborts without the
   Haskell threads (root ADR 0520). */
#define PAUSE_SECONDS 10

static void *pause_timer(void *unused) {
  (void)unused;
  sleep(PAUSE_SECONDS);
  say("watchdog: the Haskell threads are not listed: the runtime did not pause in 10 seconds\n");
  say("watchdog: aborting the process\n");
  abort();
  return NULL;
}

/* Pauses the Haskell runtime and writes its threads (root ADR 0520).
   Called without the lock: a Haskell thread that waits for it in an
   unsafe call would hold its capability, and rts_pause would wait for
   that capability. The non-threaded runtime cannot be paused (its
   rts_pause exits the process), and its one thread may move the threads
   while they are read, so they are not listed there. */
static void list_haskell_threads(void) {
  pthread_t th;
  if (!rts_isThreaded()) {
    say("watchdog: the Haskell threads are not listed: the runtime is not threaded, and cannot be paused\n");
    return;
  }
  if (pthread_create(&th, NULL, pause_timer, NULL) != 0) {
    say("watchdog: the Haskell threads are not listed: the timer of rts_pause could not be made\n");
    return;
  }
  rts_pause();
  say("watchdog: the Haskell threads, by printAllThreads of the debug RTS:\n");
  printAllThreads();
}
#endif

/* The report, then abort. Called with the lock held. */
static void fire(double t) {
  char line[NAME_MAX_BYTES + 256];
  int running = 0;
  say("\n");
  for (int i = 0; i < SLOTS; i++) {
    if (!slots[i].used || slots[i].resource) continue;
    running++;
    if (t - slots[i].started > (double)limit_seconds) {
      snprintf(line, sizeof line, "watchdog: \"%s\" has run for more than %ld seconds of wall-clock time\n",
               slots[i].name, limit_seconds);
      say(line);
    }
  }
  for (int i = 0; i < SLOTS; i++) {
    if (!slots[i].used || slots[i].resource || t - slots[i].started > (double)limit_seconds) continue;
    snprintf(line, sizeof line, "watchdog: \"%s\" is also running, for %.0f seconds\n", slots[i].name,
             t - slots[i].started);
    say(line);
  }
  for (int i = 0; i < SLOTS; i++) {
    if (!slots[i].used || !slots[i].resource) continue;
    snprintf(line, sizeof line, "watchdog: a resource of the group \"%s\" is being acquired or released, for %.0f seconds\n",
             slots[i].name, t - slots[i].started);
    say(line);
  }
  if (running == 0) {
    snprintf(line, sizeof line,
             "watchdog: no test is running, and the last one ended %.0f seconds ago (more than %ld): the process has not exited\n",
             t - last_change, limit_seconds);
    say(line);
  }
  snprintf(line, sizeof line, "watchdog: the Haskell runtime last ran a thread %.1f seconds ago%s\n", t - last_beat,
           t - last_beat > 2.0 ? " (it is stuck, not only the tests)" : "");
  say(line);
  list_processes();
#ifdef GOLEM_DEBUG_RTS
  /* fire does not return, so the lock is not taken again */
  pthread_mutex_unlock(&lock);
  list_haskell_threads();
#endif
  say("watchdog: aborting the process\n");
  abort();
}

static void *watch(void *unused) {
  (void)unused;
  for (;;) {
    sleep(1);
    pthread_mutex_lock(&lock);
    double t = now();
    int running = 0, acquiring = 0, over = 0;
    for (int i = 0; i < SLOTS; i++) {
      if (!slots[i].used) continue;
      if (slots[i].resource) {
        acquiring++;
        continue;
      }
      running++;
      if (t - slots[i].started > (double)limit_seconds) over = 1;
    }
    /* the time while a resource is being acquired or released is not time
       with no test running, and has no limit of its own (root ADR 0528) */
    if (over || (running == 0 && acquiring == 0 && t - last_change > (double)limit_seconds)) fire(t);
    pthread_mutex_unlock(&lock);
  }
  return NULL;
}

/* Starts the watchdog with a limit in seconds, once: 1 when this call
   started it, 0 when it had started already (the first limit stays),
   -1 when the thread could not be made. */
int golem_watchdog_start(long limit) {
  int r = 0;
  pthread_mutex_lock(&lock);
  if (!started) {
    pthread_t th;
    limit_seconds = limit;
    last_beat = last_change = now();
    if (pthread_create(&th, NULL, watch, NULL) == 0) {
      pthread_detach(th);
      started = 1;
      r = 1;
    } else {
      r = -1;
    }
  }
  pthread_mutex_unlock(&lock);
  return r;
}

static int take_slot(const char *name, int resource) {
  int r = -1;
  pthread_mutex_lock(&lock);
  for (int i = 0; i < SLOTS; i++) {
    if (slots[i].used) continue;
    slots[i].used = 1;
    slots[i].resource = resource;
    slots[i].started = last_change = now();
    snprintf(slots[i].name, NAME_MAX_BYTES, "%s", name);
    r = i;
    break;
  }
  pthread_mutex_unlock(&lock);
  return r;
}

/* Records a test that starts: the slot to give back to
   golem_watchdog_leave, or -1 when every slot is taken. */
int golem_watchdog_enter(const char *name) { return take_slot(name, 0); }

/* Records that a resource of the group named is being acquired or
   released (root ADR 0528): the slot to give back to
   golem_watchdog_leave, which counts the time with no test running from
   then, or -1 when every slot is taken. */
int golem_watchdog_acquire(const char *group) { return take_slot(group, 1); }

/* Records that the test or the resource of the slot has ended. */
void golem_watchdog_leave(int slot) {
  if (slot < 0 || slot >= SLOTS) return;
  pthread_mutex_lock(&lock);
  slots[slot].used = 0;
  last_change = now();
  pthread_mutex_unlock(&lock);
}

/* Records that a Haskell thread has just run. */
void golem_watchdog_beat(void) {
  pthread_mutex_lock(&lock);
  last_beat = now();
  pthread_mutex_unlock(&lock);
}
