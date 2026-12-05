/* Test-only glyph count from face 0, independent of the golem-font wrapper
   (root ADR 0495 I3). */
#include <limits.h>
#include <sofel.h>

int golem_test_num_glyphs(const unsigned char *bytes, size_t len) {
  int32_t error;
  uint32_t count = 0;
  sofel_font_t *font = sofel_font_create(bytes, len, 0, &error);
  if (!font) return -1;
  error = sofel_font_num_glyphs(font, &count);
  sofel_font_destroy(font);
  if (error != SOFEL_OK || count > (uint32_t)INT_MAX) return -1;
  return (int)count;
}
