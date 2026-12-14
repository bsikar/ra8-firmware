/**
 * @file stb_image.h
 * @brief Clean-room MIT compatibility header backed by `libs/ra8_zig_imgdec`.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */
#ifndef RA8_ZIG_IMGDEC_STB_IMAGE_H
#define RA8_ZIG_IMGDEC_STB_IMAGE_H

#ifdef __cplusplus
extern "C" {
#endif

typedef unsigned char stbi_uc;

enum {
    STBI_default    = 0,
    STBI_grey       = 1,
    STBI_grey_alpha = 2,
    STBI_rgb        = 3,
    STBI_rgb_alpha  = 4
};

int stbi_info_from_memory(stbi_uc const* buffer, int len, int* x, int* y, int* comp);

stbi_uc* stbi_load_from_memory(
    stbi_uc const* buffer, int len, int* x, int* y, int* channels_in_file, int desired_channels);

void stbi_image_free(void* retval_from_stbi_load);

const char* stbi_failure_reason(void);

#ifdef __cplusplus
}
#endif

#endif /* RA8_ZIG_IMGDEC_STB_IMAGE_H */
