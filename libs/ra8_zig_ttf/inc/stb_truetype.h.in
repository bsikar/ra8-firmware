/**
 * @file stb_truetype.h
 * @brief Clean-room MIT compatibility header backed by `libs/ra8_zig_ttf`.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */
#ifndef RA8_ZIG_TTF_STB_TRUETYPE_H
#define RA8_ZIG_TTF_STB_TRUETYPE_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct stbtt__buf {
    unsigned char* data;
    int cursor;
    int size;
} stbtt__buf;

typedef struct stbtt_fontinfo {
    void* userdata;
    unsigned char* data;
    int fontstart;
    int data_size;
    int numGlyphs;
    int loca, head, glyf, hhea, hmtx, kern, gpos, svg;
    int index_map;
    int indexToLocFormat;
    stbtt__buf cff;
    stbtt__buf charstrings;
    stbtt__buf gsubrs;
    stbtt__buf subrs;
    stbtt__buf fontdicts;
    stbtt__buf fdselect;
} stbtt_fontinfo;

int stbtt_GetNumberOfFonts(const unsigned char* data);
int stbtt_GetFontOffsetForIndex(const unsigned char* data, int index);
int stbtt_InitFont(stbtt_fontinfo* info, const unsigned char* data, int data_size, int offset);

float stbtt_ScaleForPixelHeight(const stbtt_fontinfo* info, float pixels);
float stbtt_ScaleForMappingEmToPixels(const stbtt_fontinfo* info, float pixels);
void stbtt_GetFontVMetrics(const stbtt_fontinfo* info, int* ascent, int* descent, int* lineGap);

int stbtt_FindGlyphIndex(const stbtt_fontinfo* info, int unicode_codepoint);
void stbtt_GetCodepointHMetrics(const stbtt_fontinfo* info, int codepoint, int* advanceWidth, int* leftSideBearing);
void stbtt_GetGlyphHMetrics(const stbtt_fontinfo* info, int glyph_index, int* advanceWidth, int* leftSideBearing);

void stbtt_GetCodepointBitmapBox(
    const stbtt_fontinfo* font, int codepoint, float scale_x, float scale_y,
    int* ix0, int* iy0, int* ix1, int* iy1);
void stbtt_GetGlyphBitmapBox(
    const stbtt_fontinfo* font, int glyph, float scale_x, float scale_y,
    int* ix0, int* iy0, int* ix1, int* iy1);

void stbtt_MakeCodepointBitmap(
    const stbtt_fontinfo* info, unsigned char* output, int out_w, int out_h, int out_stride,
    float scale_x, float scale_y, int codepoint);
void stbtt_MakeGlyphBitmap(
    const stbtt_fontinfo* info, unsigned char* output, int out_w, int out_h, int out_stride,
    float scale_x, float scale_y, int glyph);

unsigned char* stbtt_GetCodepointBitmap(
    const stbtt_fontinfo* info, float scale_x, float scale_y, int codepoint,
    int* width, int* height, int* xoff, int* yoff);

#ifdef __cplusplus
}
#endif

#endif /* RA8_ZIG_TTF_STB_TRUETYPE_H */
