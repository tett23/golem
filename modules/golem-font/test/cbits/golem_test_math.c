/* Test-only direct OpenType MATH queries through sofel, independent of
   Golem.Font's memoization cache (root ADR 0758 I1, I6). */
#include <limits.h>
#include <stdint.h>
#include <sofel.h>

static sofel_font_t *open_font(const unsigned char *bytes, size_t len) {
  int32_t error = 0;
  return sofel_font_create(bytes, len, 0, &error);
}

int golem_test_math_has(const unsigned char *bytes, size_t len) {
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return 0;
  int32_t has = 0;
  int32_t rc = sofel_math_has_data(font, &has);
  sofel_font_destroy(font);
  return rc == SOFEL_OK && has != 0;
}

int32_t golem_test_math_constant(const unsigned char *bytes, size_t len, uint32_t index) {
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return 0;
  int32_t v = 0;
  if (sofel_math_constant(font, NULL, NULL, index, &v) != SOFEL_OK) v = 0;
  sofel_font_destroy(font);
  return v;
}

int32_t golem_test_math_italics(const unsigned char *bytes, size_t len, uint32_t gid) {
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return 0;
  int32_t v = 0;
  if (sofel_math_italics_correction(font, NULL, NULL, gid, &v) != SOFEL_OK) v = 0;
  sofel_font_destroy(font);
  return v;
}

int32_t golem_test_math_top_accent(const unsigned char *bytes, size_t len, uint32_t gid) {
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return INT32_MIN;
  int32_t v = 0;
  int32_t rc = sofel_math_top_accent_attachment(font, NULL, NULL, gid, &v);
  sofel_font_destroy(font);
  return rc == SOFEL_OK ? v : INT32_MIN;
}

int golem_test_math_extended(const unsigned char *bytes, size_t len, uint32_t gid) {
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return 0;
  int32_t v = 0;
  int32_t rc = sofel_math_is_extended_shape(font, gid, &v);
  sofel_font_destroy(font);
  return rc == SOFEL_OK && v != 0;
}

int32_t golem_test_math_kern(const unsigned char *bytes, size_t len, uint32_t gid,
                             int32_t corner, int32_t height) {
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return 0;
  int32_t v = 0;
  if (sofel_math_kerning(font, NULL, NULL, gid, corner, height, &v) != SOFEL_OK) v = 0;
  sofel_font_destroy(font);
  return v;
}

int32_t golem_test_math_min_overlap(const unsigned char *bytes, size_t len, int32_t vertical) {
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return 0;
  int32_t v = 0;
  int32_t dir = vertical ? SOFEL_DIRECTION_VERTICAL : SOFEL_DIRECTION_HORIZONTAL;
  if (sofel_math_min_connector_overlap(font, NULL, NULL, dir, &v) != SOFEL_OK) v = 0;
  sofel_font_destroy(font);
  return v;
}

int golem_test_math_variants(const unsigned char *bytes, size_t len, uint32_t gid,
                             int32_t vertical, uint32_t *glyphs, int32_t *advances, int cap) {
  if (cap <= 0) return 0;
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return 0;
  sofel_math_glyph_variant_t buf[64];
  size_t stored = 0, total = 0;
  size_t want = cap < 64 ? (size_t)cap : 64;
  int32_t dir = vertical ? SOFEL_DIRECTION_VERTICAL : SOFEL_DIRECTION_HORIZONTAL;
  int32_t rc = sofel_math_variants(font, NULL, NULL, gid, dir, 0, buf, want, &stored, &total);
  sofel_font_destroy(font);
  if (rc != SOFEL_OK) return 0;
  for (size_t i = 0; i < stored; i++) {
    glyphs[i] = buf[i].glyph;
    advances[i] = buf[i].advance;
  }
  return (int)stored;
}

int golem_test_math_assembly(const unsigned char *bytes, size_t len, uint32_t gid,
                             int32_t vertical, uint32_t *glyphs, int32_t *out4, int cap,
                             int32_t *ic) {
  *ic = 0;
  if (cap <= 0) return 0;
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return 0;
  sofel_math_glyph_part_t buf[64];
  size_t stored = 0, total = 0;
  size_t want = cap < 64 ? (size_t)cap : 64;
  int32_t dir = vertical ? SOFEL_DIRECTION_VERTICAL : SOFEL_DIRECTION_HORIZONTAL;
  int32_t rc = sofel_math_assembly(font, NULL, NULL, gid, dir, 0, buf, want, &stored, &total, ic);
  sofel_font_destroy(font);
  if (rc != SOFEL_OK) return 0;
  for (size_t i = 0; i < stored; i++) {
    glyphs[i] = buf[i].glyph;
    out4[4 * i] = buf[i].start_connector_length;
    out4[4 * i + 1] = buf[i].end_connector_length;
    out4[4 * i + 2] = buf[i].full_advance;
    out4[4 * i + 3] = buf[i].flags;
  }
  return (int)stored;
}

int32_t golem_test_math_kern_batch(const unsigned char *bytes, size_t len, uint32_t gid,
                                   int32_t corner, const int32_t *heights, int32_t *out,
                                   int count) {
  sofel_font_t *font = open_font(bytes, len);
  if (!font) return -1;
  for (int i = 0; i < count; i++) {
    int32_t v = 0;
    if (sofel_math_kerning(font, NULL, NULL, gid, corner, heights[i], &v) != SOFEL_OK) v = 0;
    out[i] = v;
  }
  sofel_font_destroy(font);
  return 0;
}
