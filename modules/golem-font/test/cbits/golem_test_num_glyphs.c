/* The number of the glyphs that FreeType counts in a font in memory, for the
 * tests that go through every glyph of a font (root ADR 0495, I3): the
 * library reads the number while loading and keeps no field of it, so the
 * test suite reads it itself, from face 0 as golem_font_open does. -1 when
 * FreeType cannot open the font. */
#include <stddef.h>
#include <ft2build.h>
#include FT_FREETYPE_H

int golem_test_num_glyphs(const unsigned char *bytes, size_t len) {
  FT_Library lib;
  FT_Face face;
  int n;
  if (FT_Init_FreeType(&lib)) return -1;
  if (FT_New_Memory_Face(lib, bytes, (FT_Long)len, 0, &face)) {
    FT_Done_FreeType(lib);
    return -1;
  }
  n = (int)face->num_glyphs;
  FT_Done_Face(face);
  FT_Done_FreeType(lib);
  return n;
}
