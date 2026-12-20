/* The C bridge preserves golem-font's integer font units and ownership
   rules while using the pinned sofel C ABI (root ADR 0581). A font and
   its location are immutable after opening and choosing an instance.
   Shaping reuses bounded per-font shape plans and buffers under shape_lock
   (root ADR 0757). Subsetting allocates its own work area. The outline
   work area and cached CFF metrics belong to the font and are locked. */
#include "golem_font.h"

#include <limits.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sofel.h>

enum {
  MAX_AXES = 64,
  BARE_CFF_EM = 1000,
  SHAPE_PLAN_CACHE_CAP = 64,
  SHAPE_BUFFER_POOL_CAP = 16,
  SHAPE_BUFFER_MAX_REUSE_BYTES = 65536
};

struct shape_plan_key {
  int32_t direction;
  uint32_t script;
  size_t lang_len;
  char *lang;
  size_t nfeatures;
  sofel_feature_t *features;
};

struct shape_plan_entry {
  struct shape_plan_key key;
  sofel_shape_plan_t *plan;
  uint64_t last_use;
  size_t refcount;
  uint8_t retired;
  struct shape_plan_entry *next;
};

struct cached_metrics {
  signed char state;
  int32_t values[7];
};

struct golem_font {
  uint8_t *bytes;
  size_t len;
  sofel_font_t *font;
  sofel_face_t *bare_cff;
  uint16_t bare_cff_ppem;
  sofel_location_t *location;
  sofel_outline_scratch_t *outline;
  pthread_mutex_t outline_lock;
  struct cached_metrics *metrics;
  uint32_t num_glyphs;
  uint8_t cff;
  uint8_t cff2;
  /* No glyf, CFF or CFF2 table: a CBDT or sbix font (root ADR 0638). */
  uint8_t no_outlines;
  int32_t cid_keyed;
  char *postscript_name;
  char *registry;
  char *ordering;
  int32_t supplement;
  size_t ncoords;
  uint32_t axis_tags[MAX_AXES];
  float coords[MAX_AXES];
  pthread_mutex_t shape_lock;
  uint8_t shape_lock_init;
  struct shape_plan_entry *shape_plans;
  size_t shape_plan_count;
  uint64_t shape_plan_clock;
  uint64_t location_epoch;
  sofel_buffer_t *shape_buffers[SHAPE_BUFFER_POOL_CAP];
  size_t shape_buffer_count;
};

static int has_table(const sofel_font_t *font, uint32_t tag) {
  const uint8_t *data = NULL;
  size_t len = 0;
  return sofel_font_table(font, tag, &data, &len) == SOFEL_OK && len > 0;
}

static int has_sfnt_glyph_data(const golem_font *f) {
  if (f->cff || f->cff2) {
    const uint8_t *data;
    size_t len;
    uint32_t tag = f->cff2 ? SOFEL_TAG('C', 'F', 'F', '2') : SOFEL_TAG('C', 'F', 'F', ' ');
    int major = f->cff2 ? 2 : 1;
    /* Distinguish an invalid table record from a bounded CFF table
       whose contents the PDF embedding check will validate. */
    return sofel_font_table(f->font, tag, &data, &len) == SOFEL_OK &&
           len > 0 && data[0] == major;
  }
  uint8_t bitmaps = 0;
  return has_table(f->font, SOFEL_TAG('g', 'l', 'y', 'f')) ||
         has_table(f->font, SOFEL_TAG('G', 'L', 'Y', 'F')) ||
         has_table(f->font, SOFEL_TAG('l', 'o', 'c', 'a')) ||
         (sofel_font_has_bitmaps(f->font, &bitmaps) == SOFEL_OK && bitmaps);
}

static char *read_postscript_name(const golem_font *f, const sofel_location_t *location) {
  size_t len = 0;
  int32_t result = sofel_font_postscript_name(f->font, location, NULL, 0, &len);
  if ((result != SOFEL_OK && result != SOFEL_ERROR_BUFFER_TOO_SMALL) || len == SIZE_MAX)
    return NULL;
  char *name = malloc(len + 1);
  if (!name) return NULL;
  if (sofel_font_postscript_name(f->font, location, name, len, &len) != SOFEL_OK) {
    free(name);
    return NULL;
  }
  name[len] = '\0';
  return name;
}

static void read_ros(golem_font *f) {
  for (size_t capacity = 64; ; capacity *= 2) {
    char *registry = malloc(capacity);
    char *ordering = malloc(capacity);
    uint32_t present = 0;
    int32_t result = SOFEL_ERROR_INVALID_ARGUMENT;
    if (registry && ordering)
      result = sofel_font_ros(f->font, registry, capacity, ordering, capacity, &f->supplement, &present);
    if (result == SOFEL_OK && present == 3) {
      f->registry = registry;
      f->ordering = ordering;
      return;
    }
    free(registry);
    free(ordering);
    if (result != SOFEL_ERROR_BUFFER_TOO_SMALL || capacity > f->len || capacity > SIZE_MAX / 2)
      return;
  }
}

/* Give the shaping and metadata API an sfnt directory around bare CFF.
   The common face owns its own copy and still reads native CFF metrics. */
static int wrap_bare_cff(golem_font *f) {
  static const uint8_t directory[28] = {
    'O', 'T', 'T', 'O', 0, 1, 0, 16, 0, 0, 0, 0,
    'C', 'F', 'F', ' ', 0, 0, 0, 0, 0, 0, 0, 28, 0, 0, 0, 0
  };
  if (f->len > UINT32_MAX - sizeof directory) return -1;
  uint8_t *bytes = realloc(f->bytes, sizeof directory + f->len);
  if (!bytes) return -1;
  f->bytes = bytes;
  memmove(bytes + sizeof directory, bytes, f->len);
  memcpy(bytes, directory, sizeof directory);
  for (size_t i = 0; i < 4; ++i)
    bytes[24 + i] = (uint8_t)(f->len >> (24 - 8 * i));
  f->len += sizeof directory;
  return 0;
}

static uint32_t read_big_endian(const uint8_t *bytes, size_t size) {
  uint32_t value = 0;
  for (size_t i = 0; i < size; ++i)
    value = (value << 8) | bytes[i];
  return value;
}

/* HarfBuzz rejects the whole cmap when an encoding record is truncated
   or a format 6 or 10 glyph array overflows the table. sofel can still
   shape from another record. Keep Golem's missing-glyph result here. */
static int cmap_arrays_fit(const uint8_t *cmap, size_t length) {
  size_t records = read_big_endian(cmap + 2, 2);
  if (read_big_endian(cmap, 2) != 0 || records > (length - 4) / 8) return 0;
  for (size_t i = 0; i < records; ++i) {
    size_t offset = read_big_endian(cmap + 8 + 8 * i, 4);
    if (offset == 0) continue;
    if (offset > length || length - offset < 2) return 0;
    const uint8_t *subtable = cmap + offset;
    size_t available = length - offset;
    switch (read_big_endian(subtable, 2)) {
      case 6:
        if (available < 10 || read_big_endian(subtable + 8, 2) > (available - 10) / 2)
          return 0;
        break;
      case 10:
        if (available < 20 || read_big_endian(subtable + 16, 4) > (available - 20) / 2)
          return 0;
        break;
    }
  }
  return 1;
}

static int keep_cmap_error_behavior(golem_font *f) {
  const uint8_t *cmap;
  size_t length;
  if (sofel_font_table(f->font, SOFEL_TAG('c','m','a','p'), &cmap, &length) != SOFEL_OK ||
      length < 4 || cmap_arrays_fit(cmap, length))
    return 0;
  /* The table points inside our private copy. Release the read-only
     handle before emptying its encoding records and creating it again. */
  uint8_t *copy = f->bytes + (cmap - f->bytes);
  sofel_font_destroy(f->font);
  copy[2] = 0;
  copy[3] = 0;
  int32_t error;
  f->font = f->bare_cff
    ? sofel_font_create_for_shaping(f->bytes, f->len, 0, &error)
    : sofel_font_create(f->bytes, f->len, 0, &error);
  return f->font ? 0 : -1;
}

golem_font *golem_font_open(const uint8_t *data, size_t len, uint16_t bare_cff_ppem) {
  golem_font *f = calloc(1, sizeof *f);
  if (!f) return NULL;
  if (pthread_mutex_init(&f->outline_lock, NULL) != 0) {
    free(f);
    return NULL;
  }
  if (pthread_mutex_init(&f->shape_lock, NULL) != 0) {
    pthread_mutex_destroy(&f->outline_lock);
    free(f);
    return NULL;
  }
  f->shape_lock_init = 1;
  f->bytes = malloc(len ? len : 1);
  if (!f->bytes) goto failed;
  if (len) memcpy(f->bytes, data, len);
  f->len = len;
  int32_t error;
  f->font = sofel_font_create(f->bytes, len, 0, &error);
  int plain_cff = 0;
  if (!f->font) {
    /* The common face API also opens non-OpenType formats which Golem
       has never accepted. Only try CFF or a CEF sfnt envelope. */
    if (len < 4) goto failed;
    plain_cff = data[0] == 1 && data[2] >= 4;
    if (!plain_cff && memcmp(data, "OTTO", 4) != 0) goto failed;
    f->bare_cff = sofel_face_create(f->bytes, len, 0, &error);
    if (!f->bare_cff) goto failed;
    f->bare_cff_ppem = bare_cff_ppem ? bare_cff_ppem : BARE_CFF_EM;
    if (plain_cff && wrap_bare_cff(f) != 0) goto failed;
    f->font = sofel_font_create_for_shaping(f->bytes, f->len, 0, &error);
    if (!f->font) goto failed;
  }
  f->cff = !plain_cff && has_table(f->font, SOFEL_TAG('C', 'F', 'F', ' '));
  f->cff2 = has_table(f->font, SOFEL_TAG('C', 'F', 'F', '2'));
  if (!f->bare_cff && !has_sfnt_glyph_data(f)) goto failed;
  f->no_outlines = !f->bare_cff && !plain_cff && !has_table(f->font, SOFEL_TAG('C', 'F', 'F', ' ')) && !f->cff2 &&
                   !has_table(f->font, SOFEL_TAG('g', 'l', 'y', 'f')) &&
                   !has_table(f->font, SOFEL_TAG('G', 'L', 'Y', 'F'));
  if (keep_cmap_error_behavior(f) != 0) goto failed;
  f->outline = sofel_outline_scratch_create();
  if (!f->outline) goto failed;
  int32_t count_status = f->bare_cff ? sofel_face_num_glyphs(f->bare_cff, &f->num_glyphs)
                                      : sofel_font_num_glyphs(f->font, &f->num_glyphs);
  if (count_status != SOFEL_OK || f->num_glyphs > (uint32_t)INT_MAX)
    goto failed;
  if (f->num_glyphs && (f->bare_cff || f->cff || f->cff2)) {
    f->metrics = calloc((size_t)f->num_glyphs, sizeof *f->metrics);
    if (!f->metrics) goto failed;
  }
  f->postscript_name = read_postscript_name(f, NULL);
  if (sofel_font_is_cid_keyed(f->font, &f->cid_keyed) == SOFEL_OK && f->cid_keyed)
    read_ros(f);
  return f;

failed:
  golem_font_close(f);
  return NULL;
}

static void shape_plan_entry_free(struct shape_plan_entry *entry) {
  if (!entry) return;
  sofel_shape_plan_destroy(entry->plan);
  free(entry->key.lang);
  free(entry->key.features);
  free(entry);
}

static int shape_plan_key_eq(const struct shape_plan_key *a, int32_t direction,
                             uint32_t script, const char *lang, size_t lang_len,
                             const sofel_feature_t *features, size_t nfeatures) {
  if (a->direction != direction || a->script != script ||
      a->lang_len != lang_len || a->nfeatures != nfeatures)
    return 0;
  if (lang_len && memcmp(a->lang, lang, lang_len) != 0)
    return 0;
  if (nfeatures && memcmp(a->features, features, nfeatures * sizeof *features) != 0)
    return 0;
  return 1;
}

static struct shape_plan_entry *shape_plan_find_locked(golem_font *f, int32_t direction,
                                                       uint32_t script, const char *lang,
                                                       size_t lang_len,
                                                       const sofel_feature_t *features,
                                                       size_t nfeatures) {
  for (struct shape_plan_entry *e = f->shape_plans; e; e = e->next) {
    if (shape_plan_key_eq(&e->key, direction, script, lang, lang_len, features, nfeatures))
      return e;
  }
  return NULL;
}

/* Removes the LRU entry from f->shape_plans and marks it retired. Returns the
   entry to destroy outside shape_lock when no caller holds a reference. */
static struct shape_plan_entry *shape_plan_evict_lru_locked(golem_font *f) {
  struct shape_plan_entry **best_pp = NULL;
  for (struct shape_plan_entry **pp = &f->shape_plans; *pp; pp = &(*pp)->next) {
    if (!best_pp || (*pp)->last_use < (*best_pp)->last_use)
      best_pp = pp;
  }
  if (!best_pp) return NULL;
  struct shape_plan_entry *victim = *best_pp;
  *best_pp = victim->next;
  victim->next = NULL;
  victim->retired = 1;
  f->shape_plan_count--;
  return victim->refcount == 0 ? victim : NULL;
}

static struct shape_plan_entry *shape_plan_entry_create(int32_t direction, uint32_t script,
                                                        const char *lang, size_t lang_len,
                                                        const sofel_feature_t *features,
                                                        size_t nfeatures,
                                                        sofel_shape_plan_t *plan) {
  struct shape_plan_entry *entry = calloc(1, sizeof *entry);
  if (!entry) return NULL;
  entry->key.direction = direction;
  entry->key.script = script;
  entry->key.lang_len = lang_len;
  if (lang_len) {
    entry->key.lang = malloc(lang_len);
    if (!entry->key.lang) goto failed;
    memcpy(entry->key.lang, lang, lang_len);
  }
  entry->key.nfeatures = nfeatures;
  if (nfeatures) {
    entry->key.features = malloc(nfeatures * sizeof *features);
    if (!entry->key.features) goto failed;
    memcpy(entry->key.features, features, nfeatures * sizeof *features);
  }
  entry->plan = plan;
  return entry;

failed:
  free(entry->key.lang);
  free(entry->key.features);
  free(entry);
  return NULL;
}

static void shape_plan_release(golem_font *f, struct shape_plan_entry *entry) {
  struct shape_plan_entry *to_free = NULL;
  pthread_mutex_lock(&f->shape_lock);
  entry->refcount--;
  if (entry->refcount == 0 && entry->retired) to_free = entry;
  pthread_mutex_unlock(&f->shape_lock);
  shape_plan_entry_free(to_free);
}

static void shape_plan_invalidate_all(golem_font *f) {
  pthread_mutex_lock(&f->shape_lock);
  f->location_epoch++;
  struct shape_plan_entry *stale = f->shape_plans;
  f->shape_plans = NULL;
  f->shape_plan_count = 0;
  struct shape_plan_entry *to_free = NULL;
  while (stale) {
    struct shape_plan_entry *next = stale->next;
    stale->retired = 1;
    if (stale->refcount == 0) {
      stale->next = to_free;
      to_free = stale;
    } else {
      stale->next = NULL;
    }
    stale = next;
  }
  pthread_mutex_unlock(&f->shape_lock);
  while (to_free) {
    struct shape_plan_entry *next = to_free->next;
    shape_plan_entry_free(to_free);
    to_free = next;
  }
}

static sofel_buffer_t *shape_buffer_take_locked(golem_font *f) {
  if (f->shape_buffer_count == 0) return NULL;
  sofel_buffer_t *buffer = f->shape_buffers[--f->shape_buffer_count];
  f->shape_buffers[f->shape_buffer_count] = NULL;
  return buffer;
}

static void shape_buffer_release(golem_font *f, sofel_buffer_t *buffer, int reusable) {
  if (!buffer) return;
  if (reusable) {
    pthread_mutex_lock(&f->shape_lock);
    if (f->shape_buffer_count < SHAPE_BUFFER_POOL_CAP) {
      f->shape_buffers[f->shape_buffer_count++] = buffer;
      buffer = NULL;
    }
    pthread_mutex_unlock(&f->shape_lock);
  }
  if (buffer) sofel_buffer_destroy(buffer);
}

void golem_font_close(golem_font *f) {
  if (!f) return;
  struct shape_plan_entry *entry = f->shape_plans;
  f->shape_plans = NULL;
  f->shape_plan_count = 0;
  while (entry) {
    struct shape_plan_entry *next = entry->next;
    shape_plan_entry_free(entry);
    entry = next;
  }
  for (size_t i = 0; i < f->shape_buffer_count; ++i) {
    sofel_buffer_destroy(f->shape_buffers[i]);
    f->shape_buffers[i] = NULL;
  }
  f->shape_buffer_count = 0;
  sofel_outline_scratch_destroy(f->outline);
  sofel_location_destroy(f->location);
  sofel_font_destroy(f->font);
  sofel_face_destroy(f->bare_cff);
  if (f->shape_lock_init) pthread_mutex_destroy(&f->shape_lock);
  pthread_mutex_destroy(&f->outline_lock);
  free(f->metrics);
  free(f->postscript_name);
  free(f->registry);
  free(f->ordering);
  free(f->bytes);
  free(f);
}

/* Internal read-only probe for golem-font tests (root ADR 0757); intentionally
   not declared in golem_font.h. */
int golem_font_shape_cache_stats(golem_font *f, size_t *plan_count,
                                 size_t *buffer_count, uint64_t *location_epoch) {
  if (!f || !plan_count || !buffer_count || !location_epoch) return -1;
  pthread_mutex_lock(&f->shape_lock);
  *plan_count = f->shape_plan_count;
  *buffer_count = f->shape_buffer_count;
  *location_epoch = f->location_epoch;
  pthread_mutex_unlock(&f->shape_lock);
  return 0;
}

int golem_font_upem(golem_font *f) {
  if (f->bare_cff) return BARE_CFF_EM;
  uint16_t upem = 0;
  sofel_font_units_per_em(f->font, &upem);
  return upem;
}

int golem_font_fstype(golem_font *f) {
  uint16_t fs_type = 0;
  if (sofel_font_ps_fs_type(f->font, &fs_type) == SOFEL_OK && fs_type)
    return fs_type;
  sofel_font_fs_type(f->font, &fs_type);
  return fs_type;
}

int golem_font_num_glyphs(golem_font *f) { return (int)f->num_glyphs; }
int golem_font_is_cff(golem_font *f) { return f->cff; }
int golem_font_is_cff2(golem_font *f) { return f->cff2; }

void golem_font_extents(golem_font *f, int32_t *asc, int32_t *desc, int32_t *cap) {
  int32_t metrics[11] = {0};
  int64_t height = 0;
  sofel_font_ft_face_metrics(f->font, f->location, metrics);
  *asc = metrics[0];
  *desc = metrics[1];
  *cap = sofel_font_os2_field(f->font, SOFEL_OS2_S_CAP_HEIGHT, &height) == SOFEL_OK
    ? (int32_t)height : *asc;
}

int golem_font_embox_central(golem_font *f) {
  if (f->bare_cff) return 300;
  int32_t coord = 0;
  sofel_font_baseline_with_fallback(f->font, f->location, SOFEL_BASELINE_IDEO_EMBOX_CENTRAL,
                                    SOFEL_DIRECTION_HORIZONTAL, SOFEL_TAG('h','a','n','i'), &coord);
  return coord;
}

static void mark_outline(void *user, int32_t x, int32_t y) {
  (void)x;
  (void)y;
  *(int32_t *)user = 1;
}

static void ignore_point(void *user, int32_t x, int32_t y) {
  (void)user;
  (void)x;
  (void)y;
}

static void ignore_quadratic(void *user, int32_t x1, int32_t y1, int32_t x2, int32_t y2) {
  ignore_point(user, x1, y1);
  ignore_point(user, x2, y2);
}

static void ignore_cubic(void *user, int32_t x1, int32_t y1, int32_t x2, int32_t y2,
                         int32_t x3, int32_t y3) {
  ignore_quadratic(user, x1, y1, x2, y2);
  ignore_point(user, x3, y3);
}

static void ignore_close(void *user) { (void)user; }

static int read_bare_cff_metrics(golem_font *f, uint32_t gid, int32_t *out) {
  int32_t advance, box[4], has_outline = 0;
  uint32_t overlap;
  if (sofel_face_h_advance(f->bare_cff, gid, f->bare_cff_ppem, UINT32_MAX, &advance) != SOFEL_OK ||
      sofel_face_outline_draw(f->bare_cff, gid, f->bare_cff_ppem, f->outline, mark_outline,
                               ignore_point, ignore_quadratic, ignore_cubic, ignore_close,
                               &has_outline, box, &overlap) != SOFEL_OK)
    return -1;
  out[0] = advance / 64;
  out[1] = 0; /* No vertical metric tables in standalone CFF. */
  for (int i = 0; i < 4; ++i) out[2 + i] = box[i] / 64;
  out[6] = has_outline;
  return 0;
}

/* Each segment is a tag followed by three pairs of coordinates. */
struct outline_path {
  int32_t *segments;
  size_t count;
  size_t capacity;
  int failed;
};

static void append_outline(void *user, int32_t tag, int32_t x1, int32_t y1,
                           int32_t x2, int32_t y2, int32_t x3, int32_t y3) {
  struct outline_path *path = user;
  if (path->failed) return;
  if (path->count == path->capacity) {
    size_t capacity = path->capacity ? path->capacity * 2 : 32;
    if (capacity < path->capacity || capacity > SIZE_MAX / (7 * sizeof(int32_t))) {
      path->failed = 1;
      return;
    }
    int32_t *new_segments = realloc(path->segments, capacity * 7 * sizeof(int32_t));
    if (!new_segments) {
      path->failed = 1;
      return;
    }
    path->segments = new_segments;
    path->capacity = capacity;
  }
  int32_t segment[] = {tag, x1, y1, x2, y2, x3, y3};
  memcpy(path->segments + 7 * path->count++, segment, sizeof segment);
}

static void outline_move(void *user, int32_t x, int32_t y) {
  append_outline(user, 0, x, y, 0, 0, 0, 0);
}
static void outline_line(void *user, int32_t x, int32_t y) {
  append_outline(user, 1, x, y, 0, 0, 0, 0);
}
static void outline_quad(void *user, int32_t cx, int32_t cy, int32_t x, int32_t y) {
  append_outline(user, 2, cx, cy, x, y, 0, 0);
}
static void outline_cubic(void *user, int32_t ax, int32_t ay, int32_t bx, int32_t by,
                          int32_t x, int32_t y) {
  append_outline(user, 3, ax, ay, bx, by, x, y);
}
static void outline_close(void *user) {
  append_outline(user, 4, 0, 0, 0, 0, 0, 0);
}

/* The number of bitmap strikes: sofel reports it with a buffer too small. */
static size_t strike_count(golem_font *f) {
  size_t count = 0;
  int32_t rc = sofel_bitmap_strikes(f->font, NULL, 0, &count);
  return rc == SOFEL_OK || rc == SOFEL_ERROR_BUFFER_TOO_SMALL ? count : 0;
}

static int has_bitmap(golem_font *f, uint32_t gid) {
  size_t count = strike_count(f);
  for (size_t i = 0; i < count; i++) {
    sofel_glyph_bitmap_t glyph;
    if (sofel_glyph_bitmap(f->font, (uint32_t)i, gid, &glyph) == SOFEL_OK)
      return 1;
  }
  return 0;
}
static int glyph_outline(golem_font *f, uint32_t gid, int colour, int32_t **out,
                         size_t *count, uint32_t *units) {
  *out = NULL;
  *count = 0;
  if (gid >= f->num_glyphs) return -1;
  uint32_t format;
  if (colour && !f->bare_cff && sofel_glyph_color_format(f->font, gid, &format) == SOFEL_OK)
    return format == SOFEL_PAINTED_CBDT || format == SOFEL_PAINTED_SBIX ? 2 : 1;
  if (colour && !f->bare_cff) {
    /* An OpenType SVG glyph is a colour glyph too (root ADR 0598). */
    const uint8_t *svg = NULL;
    size_t svg_len = 0;
    uint32_t index = 0, range[2];
    if (sofel_svg_document(f->font, gid, &svg, &svg_len, &index, range) == SOFEL_OK && svg_len > 0)
      return 1;
  }
  /* A font without glyf, CFF or CFF2 (a CBDT or sbix font): a glyph with
     a bitmap is a bitmap glyph, any other glyph has an empty outline
     rather than one that cannot be read (root ADR 0638). */
  if (f->no_outlines) {
    if (has_bitmap(f, gid)) return 2;
    *units = (uint32_t)golem_font_upem(f);
    return *units ? 0 : -1;
  }
  struct outline_path path = {NULL, 0, 0, 0};
  int32_t box[4];
  uint32_t overlap;
  int32_t rc;
  pthread_mutex_lock(&f->outline_lock);
  if (f->bare_cff) {
    *units = 64 * f->bare_cff_ppem;
    rc = sofel_face_outline_draw(f->bare_cff, gid, f->bare_cff_ppem, f->outline,
                                 outline_move, outline_line, outline_quad, outline_cubic,
                                 outline_close, &path, box, &overlap);
  } else {
    *units = (uint32_t)golem_font_upem(f);
    rc = sofel_outline_load(f->font, f->location, gid, SOFEL_SCALE_NONE, 0, 0,
                            f->outline, box, &overlap);
    if (rc == SOFEL_OK)
      rc = sofel_outline_decompose(f->outline, 0, 0, 1, outline_move,
                                   outline_line, outline_quad, outline_cubic,
                                   outline_close, &path);
  }
  pthread_mutex_unlock(&f->outline_lock);
  if (!f->bare_cff && !path.failed && path.count == 0 && has_bitmap(f, gid)) {
    free(path.segments);
    return 2;
  }
  if (rc != SOFEL_OK || path.failed || !*units) {
    free(path.segments);
    return -1;
  }
  *out = path.segments;
  *count = path.count;
  return 0;
}

int golem_font_glyph_outline(golem_font *f, uint32_t gid, int32_t **out,
                              size_t *count, uint32_t *units) {
  return glyph_outline(f, gid, 1, out, count, units);
}

int golem_font_glyph_layer_outline(golem_font *f, uint32_t gid, int32_t **out,
                                    size_t *count, uint32_t *units) {
  return glyph_outline(f, gid, 0, out, count, units);
}

enum { PAINT_FIELDS = 28, STOP_FIELDS = 7 };

int golem_font_paint_glyph(golem_font *f, uint32_t gid, double **commands, size_t *ncommands,
                           double **stops, size_t *nstops, uint8_t **bytes, size_t *nbytes) {
  *commands = NULL;
  *stops = NULL;
  *bytes = NULL;
  *ncommands = *nstops = *nbytes = 0;
  if (f->bare_cff || gid >= f->num_glyphs) return -1;
  sofel_paint_commands_t painted = {0};
  sofel_color_t foreground = {0, 0, 0, 255};
  int32_t rc = sofel_paint_glyph(f->font, f->location, gid, 0, NULL, 0, foreground, 0, &painted);
  if (rc < 0) return -1;
  size_t n = painted.count, total_stops = 0, total_bytes = 0;
  for (size_t i = 0; i < n; i++) {
    const sofel_paint_command_t *c = &painted.commands[i];
    if (c->n_stops > SIZE_MAX / 2 - total_stops || c->len > SIZE_MAX / 2 - total_bytes) {
      sofel_paint_commands_free(&painted);
      return -1;
    }
    total_stops += c->n_stops;
    total_bytes += c->len;
  }
  double *cs = calloc(n ? n * PAINT_FIELDS : 1, sizeof(double));
  double *ss = calloc(total_stops ? total_stops * STOP_FIELDS : 1, sizeof(double));
  uint8_t *bs = malloc(total_bytes ? total_bytes : 1);
  if (!cs || !ss || !bs) {
    free(cs);
    free(ss);
    free(bs);
    sofel_paint_commands_free(&painted);
    return -1;
  }
  size_t stop = 0, offset = 0;
  for (size_t i = 0; i < n; i++) {
    const sofel_paint_command_t *c = &painted.commands[i];
    double *d = cs + i * PAINT_FIELDS;
    d[0] = c->kind;
    d[1] = c->glyph;
    d[2] = c->mode;
    d[3] = c->palette_index;
    d[4] = c->color.r;
    d[5] = c->color.g;
    d[6] = c->color.b;
    d[7] = c->color.a;
    d[8] = c->alpha;
    for (int k = 0; k < 9; k++) d[9 + k] = c->values[k];
    d[18] = c->has_extents;
    for (int k = 0; k < 4; k++) d[19 + k] = c->extents[k];
    d[23] = c->width;
    d[24] = c->height;
    d[25] = (double)c->n_stops;
    d[26] = (double)offset;
    d[27] = (double)c->len;
    for (size_t k = 0; k < c->n_stops; k++, stop++) {
      const sofel_color_stop_t *t = &c->stops[k];
      double *e = ss + stop * STOP_FIELDS;
      e[0] = t->offset;
      e[1] = t->color.r;
      e[2] = t->color.g;
      e[3] = t->color.b;
      e[4] = t->color.a;
      e[5] = t->palette_index;
      e[6] = t->alpha;
    }
    if (c->len) memcpy(bs + offset, c->data, c->len);
    offset += c->len;
  }
  sofel_paint_commands_free(&painted);
  *commands = cs;
  *ncommands = n;
  *stops = ss;
  *nstops = total_stops;
  *bytes = bs;
  *nbytes = total_bytes;
  return rc;
}

#define GOLEM_TAG(a, b, c, d) \
  (((uint32_t)(a) << 24) | ((uint32_t)(b) << 16) | ((uint32_t)(c) << 8) | (uint32_t)(d))

/* The image of a glyph in one strike, following sbix dupe records: 1 PNG,
   2 JPEG, 0 another format or none. */
static int strike_image(golem_font *f, uint32_t strike, uint32_t gid, sofel_glyph_bitmap_t *out) {
  for (int hops = 0; hops < 8; hops++) {
    if (gid >= f->num_glyphs || sofel_glyph_bitmap(f->font, strike, gid, out) != SOFEL_OK)
      return 0;
    if (out->tag == GOLEM_TAG('d', 'u', 'p', 'e')) {
      if (out->len < 2) return 0;
      gid = ((uint32_t)out->data[0] << 8) | out->data[1];
      continue;
    }
    if (out->tag == GOLEM_TAG('p', 'n', 'g', ' ') ||
        (out->tag == 0 && out->format >= 17 && out->format <= 19))
      return 1;
    if (out->tag == GOLEM_TAG('j', 'p', 'g', ' ')) return 2;
    return 0;
  }
  return 0;
}

int golem_font_glyph_bitmap(golem_font *f, uint32_t gid, uint8_t **data, size_t *len,
                            int32_t *info) {
  *data = NULL;
  *len = 0;
  if (f->bare_cff) return 0;
  size_t count = strike_count(f);
  if (count == 0) return 0;
  sofel_strike_t *strikes = calloc(count, sizeof *strikes);
  if (!strikes) return -1;
  if (sofel_bitmap_strikes(f->font, strikes, count, &count) != SOFEL_OK) {
    free(strikes);
    return -1;
  }
  int best = 0;
  sofel_glyph_bitmap_t chosen = {0};
  sofel_strike_t chosen_strike = {0};
  for (size_t i = 0; i < count; i++) {
    sofel_glyph_bitmap_t image;
    int kind = strike_image(f, strikes[i].index, gid, &image);
    /* The largest strike wins; the first of equal ones, so that the same
       font gives the same image (root ADR 0594). */
    if (kind && (!best || strikes[i].y_ppem > chosen_strike.y_ppem)) {
      best = kind;
      chosen = image;
      chosen_strike = strikes[i];
    }
  }
  free(strikes);
  if (!best) return 0;
  uint8_t *copy = malloc(chosen.len ? chosen.len : 1);
  if (!copy) return -1;
  if (chosen.len) memcpy(copy, chosen.data, chosen.len);
  int32_t values[] = {chosen.width, chosen.height, chosen.hori_bearing_x, chosen.hori_bearing_y,
                      chosen.hori_advance, chosen.vert_bearing_x, chosen.vert_bearing_y,
                      chosen.vert_advance, chosen_strike.x_ppem, chosen_strike.y_ppem};
  memcpy(info, values, sizeof values);
  *data = copy;
  *len = chosen.len;
  return best;
}

int golem_font_variation_glyph(golem_font *f, uint32_t base, uint32_t selector, uint32_t *out) {
  if (f->bare_cff) return -1;
  return sofel_font_variation_glyph(f->font, base, selector, out);
}

static int read_metrics(golem_font *f, uint32_t gid, int32_t *out) {
  if (f->bare_cff) return read_bare_cff_metrics(f, gid, out);
  int32_t metrics[8];
  if (sofel_font_ft_glyph_metrics(f->font, f->location, gid, metrics) != SOFEL_OK)
    return -1;
  out[0] = metrics[4];
  out[1] = metrics[7];
  out[2] = metrics[2];
  out[3] = metrics[3] - metrics[1];
  out[4] = metrics[2] + metrics[0];
  out[5] = metrics[3];
  if (metrics[0] != 0 || metrics[1] != 0) {
    out[6] = 1;
    return 0;
  }
  out[6] = 0;
  int32_t cbox[4];
  uint32_t overlap = 0;
  if (sofel_outline_load(f->font, f->location, gid, SOFEL_SCALE_NONE, 0, 0,
                         f->outline, cbox, &overlap) == SOFEL_OK) {
    const uint8_t *tags;
    const size_t *ends;
    size_t points, contours;
    if (sofel_outline_tags_and_contours(f->outline, &tags, &points, &ends, &contours) == SOFEL_OK)
      out[6] = contours > 0;
  }
  return 0;
}

int golem_font_glyph_metrics(golem_font *f, uint32_t gid, int32_t *out) {
  if (gid >= f->num_glyphs) return -1;
  if (!f->metrics) {
    pthread_mutex_lock(&f->outline_lock);
    int result = read_metrics(f, gid, out);
    pthread_mutex_unlock(&f->outline_lock);
    return result;
  }
  struct cached_metrics *entry = &f->metrics[gid];
  signed char state = __atomic_load_n(&entry->state, __ATOMIC_ACQUIRE);
  if (!state) {
    pthread_mutex_lock(&f->outline_lock);
    state = __atomic_load_n(&entry->state, __ATOMIC_RELAXED);
    if (!state) {
      state = read_metrics(f, gid, entry->values) == 0 ? 1 : -1;
      __atomic_store_n(&entry->state, state, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&f->outline_lock);
  }
  if (state != 1) return -1;
  memcpy(out, entry->values, sizeof entry->values);
  return 0;
}

void golem_font_v_origin(golem_font *f, uint32_t gid, int32_t *x, int32_t *y) {
  int32_t origin[2] = {0, 0};
  sofel_font_v_origin(f->font, f->location, gid, origin);
  *x = origin[0];
  *y = origin[1];
}

int golem_font_shape(golem_font *f, const char *utf8, int len, const char *script,
                     const char *lang, int vertical, const char *features, int nfeatures,
                     uint32_t *out_gids, uint32_t *out_clusters, int32_t *out_pos,
                     int max_glyphs) {
  if (len < 0 || max_glyphs < 0) return -1;
  sofel_feature_t *parsed = NULL;
  size_t nparsed = 0;
  if (features && *features && nfeatures > 0) {
    parsed = calloc((size_t)nfeatures, sizeof *parsed);
    if (!parsed) return -1;
    const char *start = features;
    while (*start && nparsed < (size_t)nfeatures) {
      const char *end = strchr(start, ',');
      size_t length = end ? (size_t)(end - start) : strlen(start);
      if (sofel_feature_parse(start, length, &parsed[nparsed]) == SOFEL_OK) nparsed++;
      if (!end) break;
      start = end + 1;
    }
  }

  sofel_buffer_t *buffer = NULL;
  sofel_shape_plan_t *plan = NULL;
  struct shape_plan_entry *entry = NULL;
  int result = -1;
  int buffer_reusable = 0;
  int32_t error;
  /* An unspecified language stays unspecified (root ADR 0585). */
  size_t lang_len = (lang && *lang) ? strlen(lang) : 0;
  sofel_segment_t request = {vertical ? SOFEL_DIRECTION_TTB : SOFEL_DIRECTION_LTR, 0, NULL};
  sofel_segment_t segment;
  if (script && *script)
    sofel_script_from_iso15924((const uint8_t *)script, strlen(script), &request.script);
  if (sofel_segment_guess(utf8, (size_t)len, &request, NULL, &segment) != SOFEL_OK)
    goto done;

  uint64_t epoch = 0;
  pthread_mutex_lock(&f->shape_lock);
  entry = shape_plan_find_locked(f, segment.direction, segment.script, lang, lang_len,
                                 parsed, nparsed);
  if (entry) {
    entry->last_use = ++f->shape_plan_clock;
    entry->refcount++;
    plan = entry->plan;
  } else {
    epoch = f->location_epoch;
  }
  buffer = shape_buffer_take_locked(f);
  pthread_mutex_unlock(&f->shape_lock);

  if (!entry) {
    sofel_language_t *language = lang_len ? sofel_language_create(lang, lang_len, &error) : NULL;
    segment.language = language;
    sofel_shape_plan_t *new_plan = sofel_shape_plan_create(f->font, f->location, &segment,
                                                           parsed, nparsed, &error);
    sofel_language_destroy(language);
    if (!new_plan) goto done;

    struct shape_plan_entry *new_entry =
      shape_plan_entry_create(segment.direction, segment.script, lang, lang_len,
                              parsed, nparsed, new_plan);
    if (!new_entry) {
      /* Allocation failed for the cache entry; use the plan once and destroy it. */
      plan = new_plan;
    } else {
      struct shape_plan_entry *discard = NULL;
      struct shape_plan_entry *evicted = NULL;
      pthread_mutex_lock(&f->shape_lock);
      if (f->location_epoch != epoch) {
        new_entry->plan = NULL;
        discard = new_entry;
        plan = new_plan;
      } else {
        struct shape_plan_entry *existing =
          shape_plan_find_locked(f, segment.direction, segment.script, lang, lang_len,
                                 parsed, nparsed);
        if (existing) {
          existing->last_use = ++f->shape_plan_clock;
          existing->refcount++;
          entry = existing;
          plan = existing->plan;
          discard = new_entry;
        } else {
          new_entry->last_use = ++f->shape_plan_clock;
          new_entry->refcount = 1;
          new_entry->next = f->shape_plans;
          f->shape_plans = new_entry;
          f->shape_plan_count++;
          if (f->shape_plan_count > SHAPE_PLAN_CACHE_CAP)
            evicted = shape_plan_evict_lru_locked(f);
          entry = new_entry;
          plan = new_plan;
        }
      }
      pthread_mutex_unlock(&f->shape_lock);
      shape_plan_entry_free(discard);
      shape_plan_entry_free(evicted);
    }
  }

  if (buffer) {
    if (sofel_buffer_clear(buffer) != SOFEL_OK) {
      sofel_buffer_destroy(buffer);
      buffer = sofel_buffer_create();
    }
  } else {
    buffer = sofel_buffer_create();
  }
  if (!buffer) goto done;
  if (sofel_buffer_add_utf8(buffer, utf8, (size_t)len, 0, (size_t)len) != SOFEL_OK ||
      sofel_shape(f->font, f->location, NULL, plan, buffer) != SOFEL_OK)
    goto done;
  int64_t count = sofel_buffer_glyphs(buffer, out_gids, out_clusters, NULL, out_pos, (size_t)max_glyphs);
  if (0 <= count && count < INT_MAX) {
    result = count > max_glyphs ? -(int)count - 1 : (int)count;
    buffer_reusable = (size_t)len <= SHAPE_BUFFER_MAX_REUSE_BYTES;
  }

done:
  shape_buffer_release(f, buffer, buffer_reusable);
  if (entry)
    shape_plan_release(f, entry);
  else
    sofel_shape_plan_destroy(plan);
  free(parsed);
  return result;
}

int golem_font_feature_tags(golem_font *f, uint32_t *out, int max) {
  uint32_t gsub = 0, gpos = 0, written = 0, gpos_written = 0;
  uint32_t capacity = max > 0 ? (uint32_t)max : 0;
  if (sofel_font_feature_tags(f->font, SOFEL_TAG('G','S','U','B'), 0,
                              out, capacity, &written, &gsub) != SOFEL_OK)
    written = gsub = 0;
  if (written > capacity) return -1;
  if (sofel_font_feature_tags(f->font, SOFEL_TAG('G','P','O','S'), 0,
                              out ? out + written : NULL, capacity - written, &gpos_written, &gpos) != SOFEL_OK)
    gpos = 0;
  uint64_t total = (uint64_t)gsub + gpos;
  return total <= INT_MAX ? (int)total : -1;
}

int golem_font_axes(golem_font *f, int32_t *out, int max) {
  size_t count = 0;
  if (sofel_font_ft_mm_var_axis_count(f->font, &count) != SOFEL_OK) return 0;
  if (count > INT_MAX) return -1;
  for (size_t i = 0; i < count && max > 0 && i < (size_t)max; ++i) {
    sofel_ft_axis_info_t axis;
    if (sofel_font_ft_mm_var_axis(f->font, i, &axis) != SOFEL_OK) return -1;
    out[4 * i] = (int32_t)axis.tag;
    out[4 * i + 1] = axis.min;
    out[4 * i + 2] = axis.default_value;
    out[4 * i + 3] = axis.max;
  }
  return (int)count;
}

int golem_font_instances(golem_font *f, int32_t *out, int max) {
  size_t count = 0, axes = 0;
  if (sofel_font_ft_mm_var_axis_count(f->font, &axes) != SOFEL_OK ||
      sofel_font_ft_mm_var_named_style_count(f->font, &count) != SOFEL_OK)
    return 0;
  if (count > INT_MAX || (max > 0 && axes > MAX_AXES)) return -1;
  for (size_t i = 0, k = 0; i < count && max > 0 && k < (size_t)max; ++i) {
    sofel_ft_named_style_info_t style;
    int32_t coords[MAX_AXES];
    size_t written = 0;
    if (sofel_font_ft_mm_var_named_style(f->font, i, &style) != SOFEL_OK ||
        sofel_font_ft_mm_var_named_style_coords(f->font, i, coords, MAX_AXES, &written) != SOFEL_OK ||
        written != axes)
      return -1;
    out[k++] = (int32_t)style.strid;
    for (size_t j = 0; j < axes && k < (size_t)max; ++j)
      out[k++] = coords[j];
  }
  return (int)count;
}

int golem_font_name(golem_font *f, unsigned id, char *buf, int cap) {
  size_t written = 0, total = 0;
  if (id > UINT16_MAX || cap < 0 ||
      sofel_font_name_utf8(f->font, (uint16_t)id, "en", 2, buf, (size_t)cap, &written, &total) != SOFEL_OK ||
      total > INT_MAX)
    return 0;
  return (int)total;
}

int golem_font_set_coords(golem_font *f, const int32_t *coords, int n) {
  if (n <= 0) return 0;
  int32_t axes[4 * MAX_AXES];
  float design[MAX_AXES];
  if (n > MAX_AXES || golem_font_axes(f, axes, MAX_AXES) != n) return -1;
  for (int i = 0; i < n; ++i) design[i] = (float)coords[i] / 65536.f;
  sofel_location_t *location = NULL;
  int32_t error;
  if (sofel_location_create_design(f->font, design, (size_t)n, &location) != SOFEL_OK ||
      sofel_location_ft_error(location, &error) != SOFEL_OK || error != SOFEL_OK) {
    sofel_location_destroy(location);
    return -1;
  }
  shape_plan_invalidate_all(f);
  sofel_location_destroy(f->location);
  f->location = location;
  f->ncoords = (size_t)n;
  for (int i = 0; i < n; ++i) {
    f->axis_tags[i] = (uint32_t)axes[4 * i];
    f->coords[i] = design[i];
  }
  free(f->postscript_name);
  f->postscript_name = read_postscript_name(f, location);
  return 0;
}

static int pin_axes(const golem_font *f, sofel_subset_input_t *input) {
  for (size_t i = 0; i < f->ncoords; ++i)
    if (sofel_subset_input_pin_axis_location(input, f->font, f->axis_tags[i], f->coords[i]) != SOFEL_OK)
      return -1;
  return 0;
}

int golem_font_coords_for(golem_font *f, int use, float *out, int max) {
  if (!f->location) return 0;
  float values[MAX_AXES];
  size_t count = 0;
  if (use == 0) {
    if (sofel_location_coords_design(f->location, values, MAX_AXES, &count) != SOFEL_OK)
      return -1;
  } else if (use == 1) {
    int32_t fixed[MAX_AXES];
    if (sofel_location_ft_design_coords(f->location, fixed, MAX_AXES, &count) != SOFEL_OK ||
        count > MAX_AXES)
      return -1;
    for (size_t i = 0; i < count; ++i) values[i] = (float)fixed[i] / 65536.f;
  } else {
    sofel_subset_input_t *input = NULL;
    if (sofel_subset_input_create(&input) != SOFEL_OK) return -1;
    int error = pin_axes(f, input);
    count = f->ncoords;
    for (size_t i = 0; !error && i < count; ++i) {
      float lo, hi;
      if (sofel_subset_input_get_axis_range(input, f->axis_tags[i], &lo, &hi, &values[i]) != SOFEL_OK)
        error = -1;
    }
    sofel_subset_input_destroy(input);
    if (error) return -1;
  }
  if (count > MAX_AXES) return -1;
  for (size_t i = 0; i < count && max > 0 && i < (size_t)max; ++i) out[i] = values[i];
  return (int)count;
}

uint8_t *golem_font_subset(golem_font *f, const uint32_t *gids, int n, size_t *out_len) {
  sofel_subset_input_t *input = NULL;
  uint8_t *out = NULL;
  sofel_bytes_t bytes = {NULL, 0};
  uint32_t flags = SOFEL_SUBSET_FLAGS_RETAIN_GIDS | (f->cff2 ? SOFEL_SUBSET_FLAGS_DOWNGRADE_CFF2 : 0u);
  int pinned = 0;
  if ((f->bare_cff && !f->cff) || sofel_subset_input_create(&input) != SOFEL_OK) return NULL;
  /* Downgrading CFF2 requires every axis to be pinned (root ADR 0745). */
  pinned = (f->cff2 && f->ncoords == 0)
    ? (sofel_subset_input_pin_all_axes_to_default(input, f->font) == SOFEL_OK ? 0 : -1)
    : pin_axes(f, input);
  if (pinned != 0 ||
      sofel_subset_input_set_flags(input, flags) != SOFEL_OK)
    goto done;
  for (int i = 0; i < n; ++i)
    if (sofel_subset_input_set_add(input, SOFEL_SUBSET_SET_GLYPHS, gids[i]) != SOFEL_OK)
      goto done;
  if (sofel_subset(f->font, input, &bytes) != SOFEL_OK)
    goto done;
  out = malloc(bytes.len ? bytes.len : 1);
  if (out) {
    memcpy(out, bytes.data, bytes.len);
    *out_len = bytes.len;
  }

done:
  sofel_bytes_destroy(&bytes);
  sofel_subset_input_destroy(input);
  return out;
}

uint32_t golem_font_cid(golem_font *f, uint32_t gid) {
  uint32_t cid = 0;
  return f->cid_keyed && sofel_font_cid(f->font, gid, &cid) == SOFEL_OK ? cid : UINT32_MAX;
}

int golem_font_is_cid_keyed(golem_font *f) { return f->cid_keyed; }

int golem_font_ros(golem_font *f, const char **registry, const char **ordering,
                   int *supplement) {
  if (!f->registry || !f->ordering) return -1;
  *registry = f->registry;
  *ordering = f->ordering;
  *supplement = (int)f->supplement;
  return 0;
}

char *golem_font_postscript_name(golem_font *f) {
  return f->postscript_name ? f->postscript_name : (char *)"";
}

void golem_font_free(void *p) { free(p); }

int golem_font_has_colour(golem_font *f) {
  uint32_t formats = 0;
  if (f->bare_cff || sofel_color_formats(f->font, &formats) != SOFEL_OK) return 0;
  return (formats & (SOFEL_COLOR_COLRV0 | SOFEL_COLOR_COLRV1 | SOFEL_COLOR_CBDT | SOFEL_COLOR_SBIX)) != 0;
}

/* OpenType MATH table queries via sofel_math_* in font units (root ADR 0640). */
int golem_font_math_has(golem_font *f) {
  int32_t has = 0;
  if (f->bare_cff || sofel_math_has_data(f->font, &has) != SOFEL_OK) return 0;
  return has != 0;
}

int32_t golem_font_math_constant(golem_font *f, uint32_t index) {
  int32_t v = 0;
  if (f->bare_cff || sofel_math_constant(f->font, f->location, NULL, index, &v) != SOFEL_OK) return 0;
  return v;
}

int32_t golem_font_math_italics(golem_font *f, uint32_t gid) {
  int32_t v = 0;
  if (f->bare_cff || sofel_math_italics_correction(f->font, f->location, NULL, gid, &v) != SOFEL_OK) return 0;
  return v;
}

/* returns INT32_MIN when the glyph has no attachment */
int32_t golem_font_math_top_accent(golem_font *f, uint32_t gid) {
  int32_t v = 0;
  if (f->bare_cff || sofel_math_top_accent_attachment(f->font, f->location, NULL, gid, &v) != SOFEL_OK) return INT32_MIN;
  return v;
}

int golem_font_math_extended(golem_font *f, uint32_t gid) {
  int32_t v = 0;
  if (f->bare_cff || sofel_math_is_extended_shape(f->font, gid, &v) != SOFEL_OK) return 0;
  return v != 0;
}

int32_t golem_font_math_kern(golem_font *f, uint32_t gid, int32_t corner, int32_t height) {
  int32_t v = 0;
  if (f->bare_cff || sofel_math_kerning(f->font, f->location, NULL, gid, corner, height, &v) != SOFEL_OK) return 0;
  return v;
}

int32_t golem_font_math_min_overlap(golem_font *f, int32_t vertical) {
  int32_t v = 0;
  if (f->bare_cff ||
      sofel_math_min_connector_overlap(f->font, f->location, NULL,
                                       vertical ? SOFEL_DIRECTION_VERTICAL : SOFEL_DIRECTION_HORIZONTAL, &v) != SOFEL_OK)
    return 0;
  return v;
}

/* up to cap variants: glyph and advance; returns the count stored */
int golem_font_math_variants(golem_font *f, uint32_t gid, int32_t vertical, uint32_t *glyphs,
                             int32_t *advances, int cap) {
  if (f->bare_cff || cap <= 0) return 0;
  sofel_math_glyph_variant_t buf[64];
  size_t stored = 0, total = 0;
  size_t want = cap < 64 ? (size_t)cap : 64;
  if (sofel_math_variants(f->font, f->location, NULL, gid,
                          vertical ? SOFEL_DIRECTION_VERTICAL : SOFEL_DIRECTION_HORIZONTAL, 0, buf, want,
                          &stored, &total) != SOFEL_OK)
    return 0;
  for (size_t i = 0; i < stored; i++) {
    glyphs[i] = buf[i].glyph;
    advances[i] = buf[i].advance;
  }
  return (int)stored;
}

/* up to cap parts: glyph, start connector, end connector, full advance,
 * extender flag; returns the count stored, the italics correction in *ic */
int golem_font_math_assembly(golem_font *f, uint32_t gid, int32_t vertical, uint32_t *glyphs,
                             int32_t *out4, int cap, int32_t *ic) {
  if (f->bare_cff || cap <= 0) return 0;
  sofel_math_glyph_part_t buf[64];
  size_t stored = 0, total = 0;
  size_t want = cap < 64 ? (size_t)cap : 64;
  *ic = 0;
  if (sofel_math_assembly(f->font, f->location, NULL, gid,
                          vertical ? SOFEL_DIRECTION_VERTICAL : SOFEL_DIRECTION_HORIZONTAL, 0, buf, want,
                          &stored, &total, ic) != SOFEL_OK)
    return 0;
  for (size_t i = 0; i < stored; i++) {
    glyphs[i] = buf[i].glyph;
    out4[4 * i] = buf[i].start_connector_length;
    out4[4 * i + 1] = buf[i].end_connector_length;
    out4[4 * i + 2] = buf[i].full_advance;
    out4[4 * i + 3] = buf[i].flags;
  }
  return (int)stored;
}
