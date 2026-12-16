#ifndef GOLEM_FONT_H
#define GOLEM_FONT_H
#include <stddef.h>
#include <stdint.h>

typedef struct golem_font golem_font;

/* The font is copied; NULL when sofel cannot read it. The ppem argument
   supplies the drawing scale of standalone CFF and is ignored for sfnt. */
golem_font *golem_font_open(const uint8_t *data, size_t len, uint16_t bare_cff_ppem);
void golem_font_close(golem_font *f);

int golem_font_upem(golem_font *f);
int golem_font_fstype(golem_font *f);
int golem_font_is_cff(golem_font *f);
/* Whether the font has a CFF2 table (golem-font ADR 0003). */
int golem_font_is_cff2(golem_font *f);
int golem_font_num_glyphs(golem_font *f);
/* ascender, descender, cap height; font units */
void golem_font_extents(golem_font *f, int32_t *asc, int32_t *desc, int32_t *cap);
/* The height of the centre of the ideographic em box above the baseline
   (ideoEmboxCentral baseline, horizontal, script hani); font
   units. Falls back to the library's estimate without a BASE table. */
int golem_font_embox_central(golem_font *f);
/* advance (h, v), bbox (xmin, ymin, xmax, ymax) in font units, and a
   nonempty outline flag. 0 on success. */
int golem_font_glyph_metrics(golem_font *f, uint32_t gid, int32_t *out7);

/* 0: owned segment array; 1: color glyph; 2: bitmap glyph; negative: read failure. */
int golem_font_glyph_outline(golem_font *f, uint32_t gid, int32_t **out,
                             size_t *count, uint32_t *units);

/* The outline of a glyph as a layer or clip of a colour glyph: as
   golem_font_glyph_outline, without returning 1 for colour glyphs. */
int golem_font_glyph_layer_outline(golem_font *f, uint32_t gid, int32_t **out,
                                   size_t *count, uint32_t *units);

/* The paint commands of a colour glyph at the font's location, with CPAL
   palette 0 and the largest bitmap strike (root ADR 0596), copied so that
   they outlive sofel's list: 28 values a command (kind, glyph, mode, palette
   index, r, g, b, a, alpha, values[9], has_extents, extents[4], width,
   height, stops, data offset, data length), 7 a stop (offset, r, g, b, a,
   palette index, alpha), and the image bytes. Free the three arrays with
   golem_font_free. Returns SOFEL_PAINTED_* (0 for a glyph without colour),
   or -1. */
int golem_font_paint_glyph(golem_font *f, uint32_t gid, double **commands, size_t *ncommands,
                           double **stops, size_t *nstops, uint8_t **bytes, size_t *nbytes);

/* The PNG or JPEG of a glyph in the largest strike that has one, sbix dupe
   records followed (root ADR 0594): 1 PNG, 2 JPEG, 0 none, -1 failure. The
   bytes are malloc'd (free with golem_font_free); info gets width, height,
   horizontal bearing x and y, horizontal advance, vertical bearing x and y,
   vertical advance (pixels), x ppem and y ppem. */
int golem_font_glyph_bitmap(golem_font *f, uint32_t gid, uint8_t **data, size_t *len,
                            int32_t *info);

/* A glyph explicitly covered by cmap format 14. Zero on success. */
int golem_font_variation_glyph(golem_font *f, uint32_t base, uint32_t selector, uint32_t *out);

/* The vertical origin of a glyph: the point that vertical shaping subtracts from each glyph's offsets; font units. */
void golem_font_v_origin(golem_font *f, uint32_t gid, int32_t *x, int32_t *y);

/* Shapes UTF-8 text. vertical: 0 or 1. features: comma-separated
   OpenType feature strings or NULL, nfeatures of them, with no limit
   (docs/adr/0268). Returns the glyph count, or -1.
   The arrays must hold max_glyphs entries; out_pos holds 4 per glyph
   (x_advance, y_advance, x_offset, y_offset) in font units. */
int golem_font_shape(golem_font *f, const char *utf8, int len, const char *script,
                     const char *lang, int vertical, const char *features, int nfeatures,
                     uint32_t *out_gids, uint32_t *out_clusters, int32_t *out_pos,
                     int max_glyphs);

/* The tags of the FeatureList of GSUB and GPOS, of every script and
   language system: the first max to out; returns the number of them all. */
int golem_font_feature_tags(golem_font *f, uint32_t *out, int max);

/* Subsets to the glyphs, keeping glyph ids. Returns a malloc'd buffer
   (free with golem_font_free) and its length, or NULL. */
uint8_t *golem_font_subset(golem_font *f, const uint32_t *gids, int n, size_t *out_len);
char *golem_font_postscript_name(golem_font *f);
uint32_t golem_font_cid(golem_font *f, uint32_t gid);
int golem_font_is_cid_keyed(golem_font *f);
/* The ROS of a CID-keyed CFF font (the strings belong to the font).
   0 on success; -1 for any other font. */
int golem_font_ros(golem_font *f, const char **registry, const char **ordering,
                   int *supplement);
void golem_font_free(void *p);
/* Whether the font has COLR, CBDT or sbix glyphs (root ADR 0596, root ADR 0594): 1 or 0. */
int golem_font_has_colour(golem_font *f);

/* Variable fonts (Golem ADR 0358). The axes of fvar, 4 values each (tag,
   minimum, default, maximum; 16.16): the first max to out; returns the
   number of axes, 0 for a font that is not variable. */
int golem_font_axes(golem_font *f, int32_t *out, int max);
/* The named instances of fvar, 1 + axes values each (the subfamily name
   ID, then the coordinates in 16.16): the first max values to out; returns
   the number of instances. */
int golem_font_instances(golem_font *f, int32_t *out, int max);
/* The English name of a name ID in UTF-8: the first cap - 1 bytes and a NUL
   to buf; returns the length of the whole name. */
int golem_font_name(golem_font *f, unsigned id, char *buf, int cap);
/* Sets the coordinates of every axis (16.16, in the order of fvar) for
   shaping, the metrics and the subset; before the font is used. 0 on
   success. */
int golem_font_set_coords(golem_font *f, const int32_t *coords, int n);
/* The coordinates as the shaping (0), the metrics (1) or the subset (2)
   holds them, as floats: the first max to out; returns their number. */
int golem_font_coords_for(golem_font *f, int use, float *out, int max);
/* OpenType MATH table queries through sofel_math_* in font units (root ADR 0640). */
int golem_font_math_has(golem_font *f);
int32_t golem_font_math_constant(golem_font *f, uint32_t index);
int32_t golem_font_math_italics(golem_font *f, uint32_t gid);
int32_t golem_font_math_top_accent(golem_font *f, uint32_t gid);
int golem_font_math_extended(golem_font *f, uint32_t gid);
int32_t golem_font_math_kern(golem_font *f, uint32_t gid, int32_t corner, int32_t height);
int32_t golem_font_math_min_overlap(golem_font *f, int32_t vertical);
int golem_font_math_variants(golem_font *f, uint32_t gid, int32_t vertical, uint32_t *glyphs,
                             int32_t *advances, int cap);
int golem_font_math_assembly(golem_font *f, uint32_t gid, int32_t vertical, uint32_t *glyphs,
                             int32_t *out4, int cap, int32_t *ic);
#endif
