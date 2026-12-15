/* Test-only glyph outlines for golem-pdf ADR 0019, read by sofel apart
   from the golem-font wrapper (root ADR 0495 I3): an OpenType font in
   font units, a bare CFF table at a size of 1000 pixels per em in 26.6.
   Each segment is seven numbers: the tag (0 move, 1 line, 2 quad, 3
   cubic, 4 close) and three points. */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sofel.h>

enum { BARE_CFF_PPEM = 1000 };

struct path {
  int32_t *segments;
  size_t count, capacity;
  int failed;
};

static void append(void *user, int32_t tag, int32_t x1, int32_t y1, int32_t x2,
                   int32_t y2, int32_t x3, int32_t y3) {
  struct path *p = user;
  if (p->failed) return;
  if (p->count == p->capacity) {
    size_t capacity = p->capacity ? p->capacity * 2 : 32;
    int32_t *grown = realloc(p->segments, capacity * 7 * sizeof(int32_t));
    if (!grown) {
      p->failed = 1;
      return;
    }
    p->segments = grown;
    p->capacity = capacity;
  }
  int32_t segment[] = {tag, x1, y1, x2, y2, x3, y3};
  memcpy(p->segments + 7 * p->count++, segment, sizeof segment);
}

static void move_to(void *u, int32_t x, int32_t y) { append(u, 0, x, y, 0, 0, 0, 0); }
static void line_to(void *u, int32_t x, int32_t y) { append(u, 1, x, y, 0, 0, 0, 0); }
static void quad_to(void *u, int32_t cx, int32_t cy, int32_t x, int32_t y) {
  append(u, 2, cx, cy, x, y, 0, 0);
}
static void cubic_to(void *u, int32_t ax, int32_t ay, int32_t bx, int32_t by, int32_t x,
                     int32_t y) {
  append(u, 3, ax, ay, bx, by, x, y);
}
static void close_path(void *u) { append(u, 4, 0, 0, 0, 0, 0, 0); }

/* The outline of a glyph: 0 and the segments in *out (to free with
   golem_test_outline_free) and the units of one em in *units, or -1. */
int golem_test_outline(const uint8_t *bytes, size_t len, uint32_t gid, int32_t **out,
                       size_t *count, uint32_t *units) {
  struct path p = {NULL, 0, 0, 0};
  int32_t box[4], error, rc = -1;
  uint32_t overlap;
  *out = NULL;
  *count = 0;
  sofel_outline_scratch_t *scratch = sofel_outline_scratch_create();
  if (!scratch) return -1;
  sofel_font_t *font = sofel_font_create(bytes, len, 0, &error);
  if (font) {
    uint16_t upem = 0;
    if (sofel_font_units_per_em(font, &upem) == SOFEL_OK && upem) {
      *units = upem;
      rc = sofel_outline_load(font, NULL, gid, SOFEL_SCALE_NONE, 0, 0, scratch, box, &overlap);
      if (rc == SOFEL_OK)
        rc = sofel_outline_decompose(scratch, 0, 0, 1, move_to, line_to, quad_to, cubic_to,
                                     close_path, &p);
    }
    sofel_font_destroy(font);
  } else {
    sofel_face_t *face = sofel_face_create(bytes, len, 0, &error);
    if (face) {
      *units = 64 * BARE_CFF_PPEM;
      rc = sofel_face_outline_draw(face, gid, BARE_CFF_PPEM, scratch, move_to, line_to, quad_to,
                                   cubic_to, close_path, &p, box, &overlap);
      sofel_face_destroy(face);
    }
  }
  sofel_outline_scratch_destroy(scratch);
  if (rc != SOFEL_OK || p.failed) {
    free(p.segments);
    return -1;
  }
  *out = p.segments;
  *count = p.count;
  return 0;
}

void golem_test_outline_free(int32_t *segments) { free(segments); }
