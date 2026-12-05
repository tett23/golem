/* Count the charmaps kept by sofel's FreeType-style interface. */
#include <limits.h>
#include <sofel.h>

int golem_test_num_charmaps(const unsigned char *bytes, size_t len) {
  int32_t error;
  size_t count = 0;
  sofel_font_t *font = sofel_font_create(bytes, len, 0, &error);
  if (!font) return -1;
  error = sofel_font_ft_charmaps(font, NULL, 0, &count);
  sofel_font_destroy(font);
  if ((error != SOFEL_OK && error != SOFEL_ERROR_BUFFER_TOO_SMALL) || count > INT_MAX)
    return -1;
  return (int)count;
}
