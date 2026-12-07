/* The C bridge preserves golem-font's integer font units and ownership
   rules while using the pinned sofel C ABI (root ADR 0581). A font and
   its location are immutable after opening and choosing an instance.
   Shaping and subsetting allocate their own work areas. The outline
   work area and cached CFF metrics belong to the font and are locked. */
#include "golem_font.h"

#include <limits.h>
#include <locale.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sofel.h>

enum { MAX_AXES = 64, BARE_CFF_EM = 1000 };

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
  int32_t cid_keyed;
  char *postscript_name;
  char *registry;
  char *ordering;
  int32_t supplement;
  size_t ncoords;
  uint32_t axis_tags[MAX_AXES];
  float coords[MAX_AXES];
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

void golem_font_close(golem_font *f) {
  if (!f) return;
  sofel_outline_scratch_destroy(f->outline);
  sofel_location_destroy(f->location);
  sofel_font_destroy(f->font);
  sofel_face_destroy(f->bare_cff);
  pthread_mutex_destroy(&f->outline_lock);
  free(f->metrics);
  free(f->postscript_name);
  free(f->registry);
  free(f->ordering);
  free(f->bytes);
  free(f);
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

static int has_bitmap(golem_font *f, uint32_t gid) {
  size_t count = 0;
  if (sofel_bitmap_strikes(f->font, NULL, 0, &count) != SOFEL_OK) return 0;
  for (size_t i = 0; i < count; i++) {
    sofel_glyph_bitmap_t glyph;
    if (sofel_glyph_bitmap(f->font, (uint32_t)i, gid, &glyph) == SOFEL_OK)
      return 1;
  }
  return 0;
}
int golem_font_glyph_outline(golem_font *f, uint32_t gid, int32_t **out,
                              size_t *count, uint32_t *units) {
  *out = NULL;
  *count = 0;
  if (gid >= f->num_glyphs) return -1;
  uint32_t format;
  if (!f->bare_cff && sofel_glyph_color_format(f->font, gid, &format) == SOFEL_OK)
    return format == SOFEL_PAINTED_CBDT || format == SOFEL_PAINTED_SBIX ? 2 : 1;
  if (!f->bare_cff) {
    /* An OpenType SVG glyph is a colour glyph too (root ADR 0598). */
    const uint8_t *svg = NULL;
    size_t svg_len = 0;
    uint32_t index = 0, range[2];
    if (sofel_svg_document(f->font, gid, &svg, &svg_len, &index, range) == SOFEL_OK && svg_len > 0)
      return 1;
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
  pthread_mutex_lock(&f->outline_lock);
  int result;
  if (!f->metrics) {
    result = read_metrics(f, gid, out);
  } else {
    struct cached_metrics *entry = &f->metrics[gid];
    if (!entry->state)
      entry->state = read_metrics(f, gid, entry->values) == 0 ? 1 : -1;
    result = entry->state == 1 ? 0 : -1;
    if (!result) memcpy(out, entry->values, sizeof entry->values);
  }
  pthread_mutex_unlock(&f->outline_lock);
  return result;
}

void golem_font_v_origin(golem_font *f, uint32_t gid, int32_t *x, int32_t *y) {
  int32_t origin[2] = {0, 0};
  sofel_font_v_origin(f->font, f->location, gid, origin);
  *x = origin[0];
  *y = origin[1];
}

/* HarfBuzz's default language was the first LC_CTYPE of the process.
   Keep the same 63-byte tag limit and snapshot it once before shaping. */
static pthread_once_t shaping_locale_once = PTHREAD_ONCE_INIT;
static char shaping_locale[64];

static void read_shaping_locale(void) {
  const char *locale = setlocale(LC_CTYPE, NULL);
  if (locale) {
    size_t len = strlen(locale);
    if (len >= sizeof shaping_locale) len = sizeof shaping_locale - 1;
    memcpy(shaping_locale, locale, len);
  }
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

  sofel_language_t *language = NULL;
  sofel_buffer_t *buffer = NULL;
  sofel_shape_plan_t *plan = NULL;
  int result = -1;
  int32_t error;
  if (!lang || !*lang) {
    pthread_once(&shaping_locale_once, read_shaping_locale);
    lang = shaping_locale;
  }
  if (*lang) language = sofel_language_create(lang, strlen(lang), &error);
  sofel_segment_t request = {vertical ? SOFEL_DIRECTION_TTB : SOFEL_DIRECTION_LTR, 0, language};
  sofel_segment_t segment;
  if (script && *script)
    sofel_script_from_iso15924((const uint8_t *)script, strlen(script), &request.script);
  if (sofel_segment_guess(utf8, (size_t)len, &request, NULL, &segment) != SOFEL_OK)
    goto done;
  plan = sofel_shape_plan_create(f->font, f->location, &segment, parsed, nparsed, &error);
  buffer = sofel_buffer_create();
  if (!plan || !buffer) goto done;
  if (sofel_buffer_add_utf8(buffer, utf8, (size_t)len, 0, (size_t)len) != SOFEL_OK ||
      sofel_shape(f->font, f->location, NULL, plan, buffer) != SOFEL_OK)
    goto done;
  int64_t count = sofel_buffer_glyphs(buffer, out_gids, out_clusters, NULL, out_pos, (size_t)max_glyphs);
  if (0 <= count && count < INT_MAX)
    result = count > max_glyphs ? -(int)count - 1 : (int)count;

done:
  sofel_buffer_destroy(buffer);
  sofel_shape_plan_destroy(plan);
  sofel_language_destroy(language);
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
  if ((f->bare_cff && !f->cff) || sofel_subset_input_create(&input) != SOFEL_OK) return NULL;
  if (pin_axes(f, input) != 0 ||
      sofel_subset_input_set_flags(input, SOFEL_SUBSET_FLAGS_RETAIN_GIDS) != SOFEL_OK)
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
