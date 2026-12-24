/* Test-only checks for root ADR 0757 (shape plan cache and buffer pool). */
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "golem_font.h"

/* Internal read-only probe defined in golem_font.c (not part of golem_font.h). */
extern int golem_font_shape_cache_stats(golem_font *f, size_t *plan_count,
                                        size_t *buffer_count, uint64_t *location_epoch);

static int shape_eq(int n1, const uint32_t *g1, const uint32_t *c1, const int32_t *p1,
                    int n2, const uint32_t *g2, const uint32_t *c2, const int32_t *p2) {
  if (n1 != n2 || n1 < 0) return 0;
  if (n1 == 0) return 1;
  return memcmp(g1, g2, (size_t)n1 * sizeof(uint32_t)) == 0 &&
         memcmp(c1, c2, (size_t)n1 * sizeof(uint32_t)) == 0 &&
         memcmp(p1, p2, (size_t)n1 * 4 * sizeof(int32_t)) == 0;
}

/* Returns 0 on success, or a positive failure code. */
int golem_test_shape_cache_i3_eviction(const uint8_t *bytes, size_t len) {
  golem_font *f = golem_font_open(bytes, len, 0);
  if (!f) return 1;

  uint32_t gids[64], clusters[64];
  int32_t pos[64 * 4];
  const char *text = "ABC";
  size_t plans = 0, buffers = 0;
  uint64_t epoch = 0;
  int rc = 0;

  /* 80 distinct feature entries (liga=0..79) exceed SHAPE_PLAN_CACHE_CAP (64). */
  for (int i = 0; i < 80; ++i) {
    char feat[32];
    snprintf(feat, sizeof feat, "liga=%d", i);
    int n = golem_font_shape(f, text, (int)strlen(text), "Latn", NULL, 0,
                             feat, 1, gids, clusters, pos, 64);
    if (n <= 0) { rc = 2; goto done; }
    if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0) { rc = 3; goto done; }
    if (plans > 64 || buffers > 16) { rc = 4; goto done; }
  }
  if (plans != 64) { rc = 5; goto done; }

  /* Re-hitting one of the most recent entries must stay at 64. */
  int n = golem_font_shape(f, text, (int)strlen(text), "Latn", NULL, 0,
                           "liga=79", 1, gids, clusters, pos, 64);
  if (n <= 0) { rc = 6; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0) { rc = 7; goto done; }
  if (plans != 64 || buffers > 16) { rc = 8; goto done; }

done:
  golem_font_close(f);
  return rc;
}

static const char *const thread_langs[4] = {NULL, "ja", "en", "fr"};

/* Portable barrier fallback for macOS (which lacks pthread_barrier_t). */
struct simple_barrier {
  pthread_mutex_t mu;
  pthread_cond_t cv;
  int count;
  int target;
};

static void barrier_init(struct simple_barrier *b, int target) {
  pthread_mutex_init(&b->mu, NULL);
  pthread_cond_init(&b->cv, NULL);
  b->count = 0;
  b->target = target;
}

static void barrier_wait(struct simple_barrier *b) {
  pthread_mutex_lock(&b->mu);
  b->count++;
  if (b->count >= b->target) {
    pthread_cond_broadcast(&b->cv);
  } else {
    while (b->count < b->target)
      pthread_cond_wait(&b->cv, &b->mu);
  }
  pthread_mutex_unlock(&b->mu);
}

static void barrier_destroy(struct simple_barrier *b) {
  pthread_mutex_destroy(&b->mu);
  pthread_cond_destroy(&b->cv);
}

enum { NWORKERS = 20 };

struct portable_ctx {
  golem_font *font;
  int tid;
  struct simple_barrier *barrier;
  int failed;
  int ref_n[8];
  uint32_t ref_g[8][64];
  uint32_t ref_c[8][64];
  int32_t ref_p[8][64 * 4];
};

static void *worker_fn(void *arg) {
  struct portable_ctx *c = (struct portable_ctx *)arg;
  const char *text = "office AVA 「日本語」";
  int tlen = (int)strlen(text);
  uint32_t g[64], cl[64];
  int32_t p[64 * 4];

  barrier_wait(c->barrier);
  for (int iter = 0; iter < 50; ++iter) {
    int k = iter % 8;
    char feat[32];
    snprintf(feat, sizeof feat, "ss%02d=%d", (c->tid % 10) + 1, k % 2);
    const char *lang = thread_langs[k % 4];
    int vertical = (k / 4) % 2;
    int n = golem_font_shape(c->font, text, tlen, NULL, lang, vertical,
                             feat, 1, g, cl, p, 64);
    if (!shape_eq(n, g, cl, p, c->ref_n[k], c->ref_g[k], c->ref_c[k], c->ref_p[k])) {
      c->failed = 1;
      return NULL;
    }
  }
  return NULL;
}

/* wasm32-wasi has no threads (pthread_create always fails there), so the workers run one after another on the thread of the caller. */
#ifdef __wasi__
enum { WORKERS_AT_ONCE = 1 };
static int run_workers(struct portable_ctx *ctx, int n) {
  for (int t = 0; t < n; ++t) worker_fn(&ctx[t]);
  return 0;
}
#else
enum { WORKERS_AT_ONCE = NWORKERS };
static int run_workers(struct portable_ctx *ctx, int n) {
  pthread_t threads[NWORKERS];
  for (int t = 0; t < n; ++t) {
    if (pthread_create(&threads[t], NULL, worker_fn, &ctx[t]) != 0) {
      /* let the workers that started pass the barrier */
      pthread_mutex_lock(&ctx[0].barrier->mu);
      ctx[0].barrier->target = 0;
      pthread_cond_broadcast(&ctx[0].barrier->cv);
      pthread_mutex_unlock(&ctx[0].barrier->mu);
      for (int j = 0; j < t; ++j) pthread_join(threads[j], NULL);
      return -1;
    }
  }
  for (int t = 0; t < n; ++t) pthread_join(threads[t], NULL);
  return 0;
}
#endif

int golem_test_shape_cache_i3_concurrency(const uint8_t *bytes, size_t len) {
  golem_font *f = golem_font_open(bytes, len, 0);
  if (!f) return 1;

  const char *text = "office AVA 「日本語」";
  int tlen = (int)strlen(text);
  size_t plans = 0, buffers = 0;
  uint64_t epoch = 0;
  int rc = 0;
  struct simple_barrier barrier;
  barrier_init(&barrier, WORKERS_AT_ONCE);
  /* About 250 KB, more than the whole stack of wasm32 (64 KB). */
  struct portable_ctx *ctx = calloc(NWORKERS, sizeof *ctx);
  if (!ctx) { rc = 7; goto done; }

  for (int t = 0; t < NWORKERS; ++t) {
    ctx[t].font = f;
    ctx[t].tid = t;
    ctx[t].barrier = &barrier;
    for (int k = 0; k < 8; ++k) {
      char feat[32];
      snprintf(feat, sizeof feat, "ss%02d=%d", (t % 10) + 1, k % 2);
      const char *lang = thread_langs[k % 4];
      int vertical = (k / 4) % 2;
      ctx[t].ref_n[k] = golem_font_shape(f, text, tlen, NULL, lang, vertical,
                                         feat, 1, ctx[t].ref_g[k], ctx[t].ref_c[k],
                                         ctx[t].ref_p[k], 64);
      if (ctx[t].ref_n[k] <= 0) { rc = 2; goto done; }
    }
  }

  if (run_workers(ctx, NWORKERS) != 0) { rc = 3; goto done; }
  for (int t = 0; t < NWORKERS; ++t) {
    if (ctx[t].failed) rc = 4;
  }

  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0) rc = 5;
  else if (plans > 64 || buffers > 16) rc = 6;

done:
  free(ctx);
  barrier_destroy(&barrier);
  golem_font_close(f);
  return rc;
}

int golem_test_shape_cache_i4_set_coords(const uint8_t *bytes, size_t len) {
  golem_font *f = golem_font_open(bytes, len, 0);
  golem_font *ref_bold = golem_font_open(bytes, len, 0);
  if (!f || !ref_bold) {
    golem_font_close(f);
    golem_font_close(ref_bold);
    return 1;
  }

  const char *text = "Hamburgefonstiv";
  int tlen = (int)strlen(text);
  int32_t bold = 700 * 65536;
  uint32_t g1[64], c1[64], g2[64], c2[64], gb[64], cb[64];
  int32_t p1[64 * 4], p2[64 * 4], pb[64 * 4];
  size_t plans = 0, buffers = 0;
  uint64_t epoch0 = 0, epoch1 = 0;
  int rc = 0;

  int n1 = golem_font_shape(f, text, tlen, "Latn", NULL, 0, NULL, 0, g1, c1, p1, 64);
  if (n1 <= 0) { rc = 2; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch0) != 0 || plans != 1) {
    rc = 3;
    goto done;
  }

  if (golem_font_set_coords(f, &bold, 1) != 0) { rc = 4; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch1) != 0 ||
      plans != 0 || epoch1 != epoch0 + 1) {
    rc = 5;
    goto done;
  }

  if (golem_font_set_coords(ref_bold, &bold, 1) != 0) { rc = 6; goto done; }
  int nb = golem_font_shape(ref_bold, text, tlen, "Latn", NULL, 0, NULL, 0, gb, cb, pb, 64);
  int n2 = golem_font_shape(f, text, tlen, "Latn", NULL, 0, NULL, 0, g2, c2, p2, 64);
  if (!shape_eq(n2, g2, c2, p2, nb, gb, cb, pb)) { rc = 7; goto done; }
  if (shape_eq(n1, g1, c1, p1, n2, g2, c2, p2)) { rc = 8; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch1) != 0 || plans != 1) {
    rc = 9;
    goto done;
  }

done:
  golem_font_close(ref_bold);
  golem_font_close(f);
  return rc;
}

int golem_test_shape_cache_i5_lang_key(const uint8_t *bytes, size_t len) {
  golem_font *f = golem_font_open(bytes, len, 0);
  if (!f) return 1;

  const char *text = "'CURTAIN";
  int tlen = (int)strlen(text);
  uint32_t g1[64], c1[64], g2[64], c2[64];
  int32_t p1[64 * 4], p2[64 * 4];
  size_t plans = 0, buffers = 0;
  uint64_t epoch = 0;
  int rc = 0;

  int n1 = golem_font_shape(f, text, tlen, NULL, NULL, 0, NULL, 0, g1, c1, p1, 64);
  int n2 = golem_font_shape(f, text, tlen, NULL, "", 0, NULL, 0, g2, c2, p2, 64);
  if (!shape_eq(n1, g1, c1, p1, n2, g2, c2, p2)) { rc = 2; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0 || plans != 1) {
    rc = 3;
    goto done;
  }

  int n3 = golem_font_shape(f, text, tlen, NULL, "ja", 0, NULL, 0, g2, c2, p2, 64);
  if (n3 <= 0) { rc = 4; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0 || plans != 2) {
    rc = 5;
    goto done;
  }

  int n4 = golem_font_shape(f, text, tlen, NULL, "en", 0, NULL, 0, g2, c2, p2, 64);
  if (n4 <= 0) { rc = 6; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0 || plans != 3) {
    rc = 7;
    goto done;
  }

  /* Parsed feature equality: "palt" and "+palt" share the same entry. */
  int n5 = golem_font_shape(f, text, tlen, NULL, NULL, 0, "palt", 1, g1, c1, p1, 64);
  int n6 = golem_font_shape(f, text, tlen, NULL, NULL, 0, "+palt", 1, g2, c2, p2, 64);
  if (!shape_eq(n5, g1, c1, p1, n6, g2, c2, p2)) { rc = 8; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0 || plans != 4) {
    rc = 9;
    goto done;
  }

done:
  golem_font_close(f);
  return rc;
}

int golem_test_shape_cache_i6_boundaries(const uint8_t *bytes, size_t len) {
  golem_font *f = golem_font_open(bytes, len, 0);
  if (!f) return 1;

  uint32_t g[64], cl[64];
  int32_t p[64 * 4];
  size_t plans = 0, buffers = 0;
  uint64_t epoch = 0;
  int rc = 0;
  char *big = malloc(65537);
  if (!big) { golem_font_close(f); return 2; }
  memset(big, 'a', 65537);

  if (golem_font_shape(f, "a", -1, NULL, NULL, 0, NULL, 0, g, cl, p, 64) != -1) { rc = 3; goto done; }
  if (golem_font_shape(f, "a", 1, NULL, NULL, 0, NULL, 0, g, cl, p, -1) != -1) { rc = 4; goto done; }
  if (golem_font_shape(f, "", 0, NULL, NULL, 0, NULL, 0, g, cl, p, 0) != 0) { rc = 5; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0 || buffers != 1) {
    rc = 6;
    goto done;
  }

  /* Open a fresh font so buffer_count starts at 0 for exact reuse boundary checks. */
  golem_font_close(f);
  f = golem_font_open(bytes, len, 0);
  if (!f) { rc = 7; goto done; }

  /* 65537 bytes exceeds SHAPE_BUFFER_MAX_REUSE_BYTES (65536): must NOT return to pool. */
  int r65537 = golem_font_shape(f, big, 65537, "Latn", NULL, 0, NULL, 0, g, cl, p, 1);
  if (r65537 != -65538) { rc = 8; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0 || buffers != 0) {
    rc = 9;
    goto done;
  }

  /* 65536 bytes equals SHAPE_BUFFER_MAX_REUSE_BYTES (65536): MUST return to pool. */
  int r65536 = golem_font_shape(f, big, 65536, "Latn", NULL, 0, NULL, 0, g, cl, p, 1);
  if (r65536 != -65537) { rc = 10; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0 || buffers != 1) {
    rc = 11;
    goto done;
  }

  /* Output buffer too small retry path must match full call. */
  uint32_t g_full[16], c_full[16];
  int32_t p_full[16 * 4];
  int n_full = golem_font_shape(f, "abcdef", 6, "Latn", NULL, 0, NULL, 0,
                                g_full, c_full, p_full, 16);
  if (n_full != 6) { rc = 12; goto done; }
  int n_small = golem_font_shape(f, "abcdef", 6, "Latn", NULL, 0, NULL, 0,
                                 g, cl, p, 2);
  if (n_small != -7) { rc = 13; goto done; }
  int n_retry = golem_font_shape(f, "abcdef", 6, "Latn", NULL, 0, NULL, 0,
                                 g, cl, p, 16);
  if (!shape_eq(n_full, g_full, c_full, p_full, n_retry, g, cl, p)) { rc = 14; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0 || plans != 1 || buffers != 1) {
    rc = 15;
    goto done;
  }

  /* Invalid feature string must not crash or leak. */
  int n_bad = golem_font_shape(f, "abc", 3, "Latn", NULL, 0, "!@#$%", 1, g, cl, p, 64);
  if (n_bad != 3) { rc = 16; goto done; }
  if (golem_font_shape_cache_stats(f, &plans, &buffers, &epoch) != 0 || buffers > 16 || plans > 64) {
    rc = 17;
    goto done;
  }

done:
  free(big);
  golem_font_close(f);
  return rc;
}
