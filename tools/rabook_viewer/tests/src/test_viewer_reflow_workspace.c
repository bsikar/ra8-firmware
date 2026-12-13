/**
 * @file test_viewer_reflow_workspace.c
 * @brief Host integration tests for EPUB and RABOOK open, metadata, and render.
 * @details Synthesizes multi-chapter, multi-page `.epub` / `.epb`, compressed
 * RBKC `.rabook` / `.rbk`, and flat uncompressed `RABOOK1` fixtures plus
 * malformed and decompression-bomb inputs in a scratch directory. Proves
 * exact workspace shortfall reporting, metadata and chapter/page inspection,
 * byte-identical CRC32 parity against direct `reflow` rendering, forward and
 * reverse page turns across chapter boundaries, dirty-workspace failed-open
 * recovery, and clean reader reuse across documents.
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <fcntl.h>
#include <stdalign.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "book.h"
extern const unsigned char g_ra8_font_literata_latin1[];
extern const unsigned int g_ra8_font_literata_latin1_len;
#include "miniz.h"
#include "ra8_attributes.h"
#include "ra8_err.h"
#include "ra8_gfx.h"
#include "ra8_viewer_reader.h"
#include "reflow.h"

/** @brief Fixed test capacities and synthetic fixture limits. */
typedef enum : uint32_t {
  k_test_reader_bytes  = 18U * 1024U * 1024U, /**< Bound reader workspace cap. */
  k_test_fb_pixels     = (uint32_t)k_ra8_viewer_fb_width * (uint32_t)k_ra8_viewer_fb_height,
  k_test_tile_bytes    = k_test_fb_pixels * 2U, /**< RGB565 tile backing extent.       */
  k_test_white_rgb565  = 0xFFFFU,               /**< Pure white RGB565 background.     */
  k_test_bg_rgb888     = 0x00FFFFFFU,           /**< White graphics clear colour.      */
  k_test_body_color    = 0xFF101010U,           /**< Viewer reflow body text ARGB.     */
  k_test_link_color    = 0xFF2A52BEU,           /**< Viewer reflow link text ARGB.     */
  k_test_font_px       = 24U,                   /**< Viewer reflow body font size, px. */
  k_test_zip_cap       = 32768U,                /**< Synthetic EPUB ZIP buffer cap.    */
  k_test_book_cap      = 16384U,                /**< Compressed RBKC stream cap.       */
  k_test_rbkc_cap      = 16384U,                /**< Complete RBKC file buffer cap.    */
  k_test_xhtml_cap     = 16384U,                /**< Reference XHTML serialization.    */
  k_test_path_cap      = 256U,                  /**< Temporary file path capacity.     */
  k_test_chunk_bytes   = 65536U,                /**< RBKC chunk size, bytes.           */
  k_test_bomb_bytes    = 128U * 1024U * 1024U,  /**< Declared total exceeding limits.  */
  k_test_file_mode     = 0600U,                 /**< Scratch fixture POSIX file mode.  */
  k_test_sentinel      = 0xA5U,                 /**< Dirty-workspace fill byte.        */
  k_test_max_pages     = 16U,                   /**< Expected page cap for fixtures.   */
  k_test_chapters      = 2U,                    /**< Multi-chapter fixture count.      */
  k_test_min_pages     = 3U,                    /**< Minimum expected multi-page sum.  */
  k_test_long_repeats  = 45U,                   /**< Repeats to force multi-page flow. */
  k_test_long_text_cap = 8192U,                 /**< Generated long chapter text cap.  */
} viewer_reflow_test_budget_t;

/** @brief Wire-format and encoding constants for synthetic ZIP/RBKC builders. */
typedef enum : uint32_t {
  k_zip_local_sig    = 0x04034B50U, /**< ZIP local file header signature.      */
  k_zip_cd_sig       = 0x02014B50U, /**< ZIP central directory signature.      */
  k_zip_eocd_sig     = 0x06054B50U, /**< ZIP end-of-central-dir signature.     */
  k_zip_local_fixed  = 30U,         /**< Fixed bytes before ZIP local name.    */
  k_zip_cd_fixed     = 46U,         /**< Fixed bytes before ZIP CD name.       */
  k_zip_eocd_fixed   = 22U,         /**< Fixed bytes in ZIP EOCD record.       */
  k_zip_version      = 20U,         /**< ZIP version needed / made by (2.0).   */
  k_zip_max_entries  = 6U,          /**< Max entries in one test EPUB archive. */
  k_rbkc_hdr_prefix  = 40U,         /**< 24-byte RBKC hdr + 2x u64 offsets.    */
  k_tdefl_probes     = 256U,        /**< miniz DEFLATE probe count.            */
  k_byte_mask        = 0xFFU,       /**< Low-byte extraction mask.             */
  k_byte_bits        = 8U,          /**< Bits per byte.                        */
  k_u32_bytes        = 4U,          /**< Byte width of uint32_t.               */
  k_u64_bytes        = 8U,          /**< Byte width of uint64_t.               */
  k_flat_magic_len   = 8U,          /**< Length of "RABOOK1\0" magic.          */
  k_flat_node_count  = 8U,          /**< DOM nodes in 2-chapter flat fixture.  */
  k_flat_strings_cap = 8192U,       /**< String pool capacity for flat book.   */
  k_bad_sample_len   = 12U,         /**< Garbage payload byte length.          */
  k_trunc_divisor    = 3U,          /**< Truncation divisor for corrupt EPUB.  */
} viewer_wire_const_t;

/** @brief Packed two-chapter synthetic flat RABOOK1 test fixture layout. */
typedef struct {
  book_header_t  hdr;                         /**< Fixed 100-byte header.  */
  book_chapter_t chapters[k_test_chapters];   /**< Two spine chapters.     */
  book_node_t    nodes[k_flat_node_count];    /**< Two-chapter DOM tree.   */
  char           strings[k_flat_strings_cap]; /**< NUL-terminated strings. */
} test_flat_book_t;

/** @brief Expected metadata and pagination contract for one test document. */
typedef struct {
  const char* title;         /**< Expected title string.        */
  const char* author;        /**< Expected author string.       */
  const char* language;      /**< Expected language string.     */
  const char* identifier;    /**< Expected identifier string.   */
  uint32_t    chapter_count; /**< Expected spine chapter count. */
  uint32_t    min_pages;     /**< Minimum expected page count.  */
  bool        is_rtl;        /**< Expected RTL direction flag.  */
} test_expected_meta_t;

/** @brief Reference page CRCs rendered directly through `reflow`. */
typedef struct {
  uint32_t page_count;              /**< Total reference pages rendered. */
  uint32_t crc32[k_test_max_pages]; /**< Exact RGB565 CRC32 per page.    */
} test_ref_crcs_t;

/** @brief One uncompressed ZIP archive member. */
typedef struct {
  const char* name;    /**< Archive member name. */
  const char* payload; /**< UTF-8 member body.   */
} test_zip_entry_t;

/** @brief Reader workspace backing. */
alignas(max_align_t) static uint8_t s_reader[k_test_reader_bytes];
/** @brief Caller tile pixel backing. */
alignas(max_align_t) static uint8_t s_tile[k_test_tile_bytes];
/** @brief Direct on-device reference RGB565 framebuffer. */
alignas(max_align_t) static uint16_t s_ref_fb[k_test_fb_pixels];
/** @brief Direct on-device reference reflow engine. */
static reflow_t s_ref_engine;
/** @brief Scratch buffer for chapter XHTML serialization / generation. */
static char s_ref_xhtml[k_test_xhtml_cap];
/** @brief Generated long paragraph text for multi-page chapter 2. */
static char s_long_para[k_test_long_text_cap];
/** @brief Generated multi-page chapter 2 XHTML for EPUB fixture. */
static char s_epub_ch2[k_test_xhtml_cap];
/** @brief Static flat RABOOK1 blob scratch. */
static test_flat_book_t s_flat_book;
/** @brief Static miniz DEFLATE compressor state. */
static tdefl_compressor s_test_tdefl;
/** @brief Static compressed RBKC stream scratch. */
static uint8_t s_comp_buf[k_test_book_cap];
/** @brief Static complete RBKC file scratch. */
static uint8_t s_rbkc_buf[k_test_rbkc_cap];
/** @brief Static EPUB ZIP archive scratch. */
static uint8_t s_zip_buf[k_test_zip_cap];

/** @brief Check whether any rendered pixel differs from pure white. */
RA8_INTERNAL static bool internal_has_content(const uint16_t* pixels, size_t count)
{
  for (size_t idx = 0U; idx < count; ++idx) {
    if (pixels[idx] != (uint16_t)k_test_white_rgb565) {
      return true;
    }
  }
  return false;
}

/** @brief Compute IEEE CRC32 over one rendered RGB565 framebuffer. */
RA8_INTERNAL static uint32_t internal_crc_pixels(const uint16_t* pixels, size_t pixel_count)
{
  return (uint32_t)mz_crc32(MZ_CRC32_INIT, (const uint8_t*)pixels, pixel_count * sizeof(uint16_t));
}

/** @brief Write exact byte span to @p path. */
RA8_INTERNAL static bool internal_write_file(const char* path, const uint8_t* data, size_t len)
{
  const int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, (mode_t)k_test_file_mode);
  if (fd < 0) {
    return false;
  }
  size_t off = 0U;
  while (off < len) {
    const ssize_t wrote = write(fd, &data[off], len - off);
    if (wrote <= 0) {
      (void)close(fd);
      return false;
    }
    off += (size_t)wrote;
  }
  return close(fd) == 0;
}

/** @brief Append 16-bit little-endian integer. */
RA8_INTERNAL static void internal_put_u16(uint8_t* dst, size_t* pos, uint16_t v)
{
  dst[(*pos)++] = (uint8_t)(v & (uint16_t)k_byte_mask);
  dst[(*pos)++] = (uint8_t)((v >> (uint16_t)k_byte_bits) & (uint16_t)k_byte_mask);
}

/** @brief Append 32-bit little-endian integer. */
RA8_INTERNAL static void internal_put_u32(uint8_t* dst, size_t* pos, uint32_t v)
{
  for (uint32_t i = 0U; i < (uint32_t)k_u32_bytes; ++i) {
    dst[(*pos)++] = (uint8_t)((v >> (i * (uint32_t)k_byte_bits)) & (uint32_t)k_byte_mask);
  }
}

/** @brief Append 64-bit little-endian integer. */
RA8_INTERNAL static void internal_put_u64(uint8_t* dst, size_t* pos, uint64_t v)
{
  for (uint32_t i = 0U; i < (uint32_t)k_u64_bytes; ++i) {
    dst[(*pos)++] = (uint8_t)((v >> (i * (uint32_t)k_byte_bits)) & (uint64_t)k_byte_mask);
  }
}

/** @brief Append a local file header and stored payload; record its offset. */
RA8_INTERNAL static bool internal_append_zip_local(uint8_t*                buf,
                                                   size_t                  cap,
                                                   size_t*                 pos,
                                                   const test_zip_entry_t* ent,
                                                   uint32_t*               out_off,
                                                   uint32_t*               out_crc,
                                                   uint32_t*               out_len)
{
  const uint32_t nlen = (uint32_t)strlen(ent->name);
  const uint32_t dlen = (uint32_t)strlen(ent->payload);
  if ((*pos + (size_t)k_zip_local_fixed + (size_t)nlen + (size_t)dlen) > cap) {
    return false;
  }
  const uint32_t crc = (uint32_t)mz_crc32(MZ_CRC32_INIT, (const uint8_t*)ent->payload, dlen);
  *out_off           = (uint32_t)*pos;
  *out_crc           = crc;
  *out_len           = dlen;
  internal_put_u32(buf, pos, (uint32_t)k_zip_local_sig);
  internal_put_u16(buf, pos, (uint16_t)k_zip_version);
  internal_put_u16(buf, pos, 0U);
  internal_put_u16(buf, pos, 0U);
  internal_put_u16(buf, pos, 0U);
  internal_put_u16(buf, pos, 0U);
  internal_put_u32(buf, pos, crc);
  internal_put_u32(buf, pos, dlen);
  internal_put_u32(buf, pos, dlen);
  internal_put_u16(buf, pos, (uint16_t)nlen);
  internal_put_u16(buf, pos, 0U);
  (void)memcpy(&buf[*pos], ent->name, nlen);
  *pos += nlen;
  (void)memcpy(&buf[*pos], ent->payload, dlen);
  *pos += dlen;
  return true;
}

/** @brief Append a central-directory record for a stored ZIP member. */
RA8_INTERNAL static bool internal_append_zip_cd(uint8_t*    buf,
                                                size_t      cap,
                                                size_t*     pos,
                                                const char* name,
                                                uint32_t    crc,
                                                uint32_t    len,
                                                uint32_t    off)
{
  const uint32_t nlen = (uint32_t)strlen(name);
  if ((*pos + (size_t)k_zip_cd_fixed + (size_t)nlen) > cap) {
    return false;
  }
  internal_put_u32(buf, pos, (uint32_t)k_zip_cd_sig);
  internal_put_u16(buf, pos, (uint16_t)k_zip_version);
  internal_put_u16(buf, pos, (uint16_t)k_zip_version);
  internal_put_u16(buf, pos, 0U);
  internal_put_u16(buf, pos, 0U);
  internal_put_u16(buf, pos, 0U);
  internal_put_u16(buf, pos, 0U);
  internal_put_u32(buf, pos, crc);
  internal_put_u32(buf, pos, len);
  internal_put_u32(buf, pos, len);
  internal_put_u16(buf, pos, (uint16_t)nlen);
  internal_put_u16(buf, pos, 0U);
  internal_put_u16(buf, pos, 0U);
  internal_put_u16(buf, pos, 0U);
  internal_put_u16(buf, pos, 0U);
  internal_put_u32(buf, pos, 0U);
  internal_put_u32(buf, pos, off);
  (void)memcpy(&buf[*pos], name, nlen);
  *pos += nlen;
  return true;
}

/** @brief Pack an array of stored entries into ::s_zip_buf and return length. */
RA8_INTERNAL static size_t internal_pack_zip(const test_zip_entry_t* entries, size_t count)
{
  if ((entries == nullptr) || (count == 0U) || (count > (size_t)k_zip_max_entries)) {
    return 0U;
  }
  uint32_t offs[k_zip_max_entries] = {};
  uint32_t crcs[k_zip_max_entries] = {};
  uint32_t lens[k_zip_max_entries] = {};
  size_t   pos                     = 0U;
  for (size_t i = 0U; i < count; ++i) {
    if (!internal_append_zip_local(s_zip_buf,
                                   sizeof(s_zip_buf),
                                   &pos,
                                   &entries[i],
                                   &offs[i],
                                   &crcs[i],
                                   &lens[i])) {
      return 0U;
    }
  }
  const uint32_t cd_off = (uint32_t)pos;
  for (size_t i = 0U; i < count; ++i) {
    if (!internal_append_zip_cd(s_zip_buf,
                                sizeof(s_zip_buf),
                                &pos,
                                entries[i].name,
                                crcs[i],
                                lens[i],
                                offs[i])) {
      return 0U;
    }
  }
  const uint32_t cd_len = (uint32_t)(pos - cd_off);
  if ((pos + (size_t)k_zip_eocd_fixed) > sizeof(s_zip_buf)) {
    return 0U;
  }
  internal_put_u32(s_zip_buf, &pos, (uint32_t)k_zip_eocd_sig);
  internal_put_u16(s_zip_buf, &pos, 0U);
  internal_put_u16(s_zip_buf, &pos, 0U);
  internal_put_u16(s_zip_buf, &pos, (uint16_t)count);
  internal_put_u16(s_zip_buf, &pos, (uint16_t)count);
  internal_put_u32(s_zip_buf, &pos, cd_len);
  internal_put_u32(s_zip_buf, &pos, cd_off);
  internal_put_u16(s_zip_buf, &pos, 0U);
  return pos;
}

/** @brief Build deterministic multi-page prose inside ::s_long_para and ::s_epub_ch2. */
RA8_INTERNAL static bool internal_prepare_long_text(void)
{
  static const char k_sentence[] =
    "Deterministic reflow pagination across multiple pages ensures every glyph "
    "lands at the exact baseline coordinate on host and target readers alike. ";
  const size_t slen = sizeof(k_sentence) - 1U;
  size_t       pos  = 0U;
  for (uint32_t i = 0U; i < (uint32_t)k_test_long_repeats; ++i) {
    if ((pos + slen + 1U) > sizeof(s_long_para)) {
      return false;
    }
    (void)memcpy(&s_long_para[pos], k_sentence, slen);
    pos += slen;
  }
  s_long_para[pos] = '\0';
  const int n      = snprintf(s_epub_ch2,
                              sizeof(s_epub_ch2),
                              "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
                              "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body>"
                              "<h1>Chapter 2</h1><p>%s</p></body></html>\n",
                              s_long_para);
  return (n > 0) && ((size_t)n < sizeof(s_epub_ch2));
}

/** @brief Static chapter 1 XHTML shared by EPUB builder and direct reference render. */
static const char k_epub_ch1_xhtml[] =
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
  "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body>"
  "<h1>Chapter 1</h1><p>EPUB integration fixture opening chapter.</p></body></html>\n";

/** @brief Build a two-chapter multi-page stored EPUB into ::s_zip_buf. */
RA8_INTERNAL static size_t internal_build_epub_bytes(void)
{
  const test_zip_entry_t entries[5] = {
    {"mimetype", "application/epub+zip"},
    {"META-INF/container.xml",
     "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
     "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n"
     "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" "
     "media-type=\"application/oebps-package+xml\"/></rootfiles></container>\n"},
    {"OEBPS/content.opf",
     "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
     "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n"
     "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">"
     "<dc:identifier id=\"id\">urn:uuid:viewer-reflow-epub</dc:identifier>"
     "<dc:title>Reflow Integration EPUB</dc:title>"
     "<dc:creator>Fixture Author</dc:creator>"
     "<dc:language>en</dc:language></metadata>\n"
     "<manifest>"
     "<item id=\"c1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>"
     "<item id=\"c2\" href=\"ch2.xhtml\" media-type=\"application/xhtml+xml\"/>"
     "</manifest>\n"
     "<spine><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine></package>\n"},
    {"OEBPS/ch1.xhtml", k_epub_ch1_xhtml},
    {"OEBPS/ch2.xhtml", s_epub_ch2},
  };
  return internal_pack_zip(entries, 5U);
}

/** @brief Build a valid ZIP EPUB with zero spine chapters for refusal testing. */
RA8_INTERNAL static size_t internal_build_empty_spine_epub(void)
{
  const test_zip_entry_t entries[3] = {
    {"mimetype", "application/epub+zip"},
    {"META-INF/container.xml",
     "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
     "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n"
     "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" "
     "media-type=\"application/oebps-package+xml\"/></rootfiles></container>\n"},
    {"OEBPS/content.opf",
     "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
     "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n"
     "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">"
     "<dc:identifier id=\"id\">urn:uuid:empty</dc:identifier>"
     "<dc:title>Empty</dc:title><dc:language>en</dc:language></metadata>\n"
     "<manifest></manifest><spine></spine></package>\n"},
  };
  return internal_pack_zip(entries, 3U);
}

/** @brief Append a NUL-terminated string into a flat book string pool. */
RA8_INTERNAL static bool
internal_pool_add(char* pool, size_t cap, size_t* cursor, const char* text, uint32_t* out_off)
{
  const size_t len = strlen(text) + 1U;
  if ((*cursor + len) > cap) {
    return false;
  }
  *out_off = (uint32_t)*cursor;
  (void)memcpy(&pool[*cursor], text, len);
  *cursor += len;
  return true;
}

/** @brief String-pool offsets for the two-chapter flat RABOOK1 fixture. */
typedef struct {
  uint32_t tit;  /**< Book title offset.     */
  uint32_t auth; /**< Book author offset.    */
  uint32_t lang; /**< Language offset.       */
  uint32_t id;   /**< Identifier offset.     */
  uint32_t ch1;  /**< Chapter 1 href offset. */
  uint32_t ch2;  /**< Chapter 2 href offset. */
  uint32_t body; /**< Tag "body" offset.     */
  uint32_t h1;   /**< Tag "h1" offset.       */
  uint32_t p;    /**< Tag "p" offset.        */
  uint32_t t1;   /**< Chapter 1 text offset. */
  uint32_t t2;   /**< Chapter 2 text offset. */
} flat_str_offs_t;

/** @brief Populate the flat book string pool and record all offsets. */
RA8_INTERNAL static bool internal_fill_flat_strings(flat_str_offs_t* o)
{
  char*  pool = s_flat_book.strings;
  size_t cap  = sizeof(s_flat_book.strings);
  size_t cur  = 0U;
  return internal_pool_add(pool, cap, &cur, "Compiled Book", &o->tit) &&
         internal_pool_add(pool, cap, &cur, "Book Author", &o->auth) &&
         internal_pool_add(pool, cap, &cur, "en", &o->lang) &&
         internal_pool_add(pool, cap, &cur, "urn:rabook-multi", &o->id) &&
         internal_pool_add(pool, cap, &cur, "ch1.xhtml", &o->ch1) &&
         internal_pool_add(pool, cap, &cur, "ch2.xhtml", &o->ch2) &&
         internal_pool_add(pool, cap, &cur, "body", &o->body) &&
         internal_pool_add(pool, cap, &cur, "h1", &o->h1) &&
         internal_pool_add(pool, cap, &cur, "p", &o->p) &&
         internal_pool_add(pool, cap, &cur, "Chapter One Opening", &o->t1) &&
         internal_pool_add(pool, cap, &cur, s_long_para, &o->t2);
}

/** @brief Populate chapter descriptors and DOM nodes for ::s_flat_book. */
RA8_INTERNAL static void internal_fill_flat_nodes(const flat_str_offs_t* o)
{
  s_flat_book.chapters[0] =
    (book_chapter_t){.title_off = o->t1, .href_off = o->ch1, .root_node = 0U};
  s_flat_book.chapters[1] =
    (book_chapter_t){.title_off = o->tit, .href_off = o->ch2, .root_node = 3U};
  const book_node_t k_init[k_flat_node_count] = {
    {.kind         = k_book_node_element,
     .name_off     = o->body,
     .first_attr   = k_book_nil,
     .first_child  = 1U,
     .next_sibling = k_book_nil},
    {.kind         = k_book_node_element,
     .name_off     = o->h1,
     .first_attr   = k_book_nil,
     .first_child  = 2U,
     .next_sibling = k_book_nil},
    {.kind         = k_book_node_text,
     .text_off     = o->t1,
     .first_attr   = k_book_nil,
     .first_child  = k_book_nil,
     .next_sibling = k_book_nil},
    {.kind         = k_book_node_element,
     .name_off     = o->body,
     .first_attr   = k_book_nil,
     .first_child  = 4U,
     .next_sibling = k_book_nil},
    {.kind         = k_book_node_element,
     .name_off     = o->h1,
     .first_attr   = k_book_nil,
     .first_child  = 5U,
     .next_sibling = 6U},
    {.kind         = k_book_node_text,
     .text_off     = o->tit,
     .first_attr   = k_book_nil,
     .first_child  = k_book_nil,
     .next_sibling = k_book_nil},
    {.kind         = k_book_node_element,
     .name_off     = o->p,
     .first_attr   = k_book_nil,
     .first_child  = 7U,
     .next_sibling = k_book_nil},
    {.kind         = k_book_node_text,
     .text_off     = o->t2,
     .first_attr   = k_book_nil,
     .first_child  = k_book_nil,
     .next_sibling = k_book_nil},
  };
  (void)memcpy(s_flat_book.nodes, k_init, sizeof(k_init));
}

/** @brief Build a two-chapter multi-page flat RABOOK1 blob into ::s_flat_book. */
RA8_INTERNAL static bool
internal_build_flat_book(uint32_t flags, uint32_t chapter_count, bool corrupt_crc)
{
  s_flat_book       = (test_flat_book_t){};
  flat_str_offs_t o = {};
  if (!internal_fill_flat_strings(&o)) {
    return false;
  }
  (void)memcpy(s_flat_book.hdr.magic, "RABOOK1\0", (size_t)k_flat_magic_len);
  s_flat_book.hdr.format_version    = (uint32_t)k_book_format_version;
  s_flat_book.hdr.total_size        = (uint32_t)sizeof(s_flat_book);
  s_flat_book.hdr.flags             = flags;
  s_flat_book.hdr.title_off         = o.tit;
  s_flat_book.hdr.author_off        = o.auth;
  s_flat_book.hdr.language_off      = o.lang;
  s_flat_book.hdr.identifier_off    = o.id;
  s_flat_book.hdr.cover_image_index = (uint32_t)k_book_nil;
  s_flat_book.hdr.chapter_count     = chapter_count;
  s_flat_book.hdr.chapter_off       = (uint32_t)offsetof(test_flat_book_t, chapters);
  s_flat_book.hdr.node_count        = (uint32_t)k_flat_node_count;
  s_flat_book.hdr.node_off          = (uint32_t)offsetof(test_flat_book_t, nodes);
  s_flat_book.hdr.attr_off          = (uint32_t)offsetof(test_flat_book_t, strings);
  s_flat_book.hdr.stylesheet_off    = (uint32_t)offsetof(test_flat_book_t, strings);
  s_flat_book.hdr.image_off         = (uint32_t)offsetof(test_flat_book_t, strings);
  s_flat_book.hdr.string_off        = (uint32_t)offsetof(test_flat_book_t, strings);
  s_flat_book.hdr.string_size       = (uint32_t)sizeof(s_flat_book.strings);
  s_flat_book.hdr.image_pool_off    = (uint32_t)sizeof(s_flat_book);
  internal_fill_flat_nodes(&o);
  const uint8_t* body = (const uint8_t*)&s_flat_book + sizeof(book_header_t);
  uint32_t       crc =
    (uint32_t)mz_crc32(MZ_CRC32_INIT, body, sizeof(s_flat_book) - sizeof(book_header_t));
  if (corrupt_crc) {
    crc ^= 1U;
  }
  s_flat_book.hdr.crc32_val = crc;
  return true;
}

/** @brief Pack ::s_flat_book into a compressed RBKC container in ::s_rbkc_buf. */
RA8_INTERNAL static size_t internal_pack_rbkc(uint64_t declared_override, bool corrupt_stream)
{
  if (tdefl_init(&s_test_tdefl, nullptr, nullptr, TDEFL_WRITE_ZLIB_HEADER | (int)k_tdefl_probes) !=
      TDEFL_STATUS_OKAY) {
    return 0U;
  }
  size_t in_len  = sizeof(s_flat_book);
  size_t out_len = sizeof(s_comp_buf);
  if ((tdefl_compress(&s_test_tdefl, &s_flat_book, &in_len, s_comp_buf, &out_len, TDEFL_FINISH) !=
       TDEFL_STATUS_DONE) ||
      (in_len != sizeof(s_flat_book)) ||
      (((size_t)k_rbkc_hdr_prefix + out_len) > sizeof(s_rbkc_buf))) {
    return 0U;
  }
  if (corrupt_stream && (out_len > 2U)) {
    s_comp_buf[out_len / 2U] ^= (uint8_t)k_test_sentinel;
  }
  size_t pos = 0U;
  (void)memcpy(&s_rbkc_buf[pos], "RBKC", (size_t)k_book_container_magic_len);
  pos += (size_t)k_book_container_magic_len;
  internal_put_u32(s_rbkc_buf, &pos, (uint32_t)k_test_chunk_bytes);
  const uint64_t total =
    (declared_override != UINT64_MAX) ? declared_override : sizeof(s_flat_book);
  internal_put_u64(s_rbkc_buf, &pos, total);
  internal_put_u32(s_rbkc_buf, &pos, 1U);
  internal_put_u32(s_rbkc_buf, &pos, 0U);
  internal_put_u64(s_rbkc_buf, &pos, 0U);
  internal_put_u64(s_rbkc_buf, &pos, (uint64_t)out_len);
  (void)memcpy(&s_rbkc_buf[pos], s_comp_buf, out_len);
  return pos + out_len;
}

/** @brief Render one XHTML chapter directly via `reflow` and append page CRCs. */
RA8_INTERNAL static bool
internal_ref_render_chapter(const uint8_t* xhtml, size_t len, test_ref_crcs_t* out)
{
  uint32_t local_pages = 0U;
  if ((reflow_layout_chapter(&s_ref_engine, xhtml, len, &local_pages) != k_ra8_ok) ||
      (local_pages == 0U)) {
    return false;
  }
  for (uint32_t lp = 0U; lp < local_pages; ++lp) {
    if (out->page_count >= (uint32_t)k_test_max_pages) {
      return false;
    }
    if ((ra8_gfx_init(s_ref_fb,
                      (uint16_t)k_ra8_viewer_fb_width,
                      (uint16_t)k_ra8_viewer_fb_height,
                      k_ra8_gfx_format_rgb565) != k_ra8_ok) ||
        (ra8_gfx_clear((uint32_t)k_test_bg_rgb888) != k_ra8_ok) ||
        (reflow_render_page(&s_ref_engine, lp, s_ref_fb) != k_ra8_ok) ||
        !internal_has_content(s_ref_fb, (size_t)k_test_fb_pixels)) {
      return false;
    }
    out->crc32[out->page_count++] = internal_crc_pixels(s_ref_fb, (size_t)k_test_fb_pixels);
  }
  return true;
}

/** @brief Compute direct on-device reference CRCs for the 2-chapter EPUB. */
RA8_INTERNAL static bool internal_compute_epub_ref_crcs(test_ref_crcs_t* out)
{
  *out = (test_ref_crcs_t){};
  if (reflow_init((uint16_t)k_ra8_viewer_fb_width,
                  (uint16_t)k_ra8_viewer_fb_height,
                  g_ra8_font_literata_latin1,
                  (size_t)g_ra8_font_literata_latin1_len,
                  (uint16_t)k_test_font_px,
                  (uint32_t)k_test_body_color,
                  (uint32_t)k_test_link_color,
                  &s_ref_engine) != k_ra8_ok) {
    return false;
  }
  const bool ok =
    internal_ref_render_chapter((const uint8_t*)k_epub_ch1_xhtml, strlen(k_epub_ch1_xhtml), out) &&
    internal_ref_render_chapter((const uint8_t*)s_epub_ch2, strlen(s_epub_ch2), out);
  (void)reflow_close(&s_ref_engine);
  return ok && (out->page_count >= (uint32_t)k_test_min_pages);
}

/** @brief Compute direct on-device reference CRCs for ::s_flat_book. */
RA8_INTERNAL static bool internal_compute_rabook_ref_crcs(test_ref_crcs_t* out)
{
  *out = (test_ref_crcs_t){};
  if ((book_validate(&s_flat_book, sizeof(s_flat_book)) != k_ra8_ok) ||
      (reflow_init((uint16_t)k_ra8_viewer_fb_width,
                   (uint16_t)k_ra8_viewer_fb_height,
                   g_ra8_font_literata_latin1,
                   (size_t)g_ra8_font_literata_latin1_len,
                   (uint16_t)k_test_font_px,
                   (uint32_t)k_test_body_color,
                   (uint32_t)k_test_link_color,
                   &s_ref_engine) != k_ra8_ok)) {
    return false;
  }
  bool           ok       = true;
  const uint32_t chapters = book_header(&s_flat_book)->chapter_count;
  for (uint32_t ch = 0U; ok && (ch < chapters); ++ch) {
    size_t xlen = 0U;
    ok = (book_chapter_to_xhtml(&s_flat_book, ch, s_ref_xhtml, sizeof(s_ref_xhtml), &xlen) ==
          k_ra8_ok) &&
         internal_ref_render_chapter((const uint8_t*)s_ref_xhtml, xlen, out);
  }
  (void)reflow_close(&s_ref_engine);
  return ok && (out->page_count >= (uint32_t)k_test_min_pages);
}

/** @brief Verify 1-byte-short workspace shortfall refusal leaves bytes untouched. */
RA8_INTERNAL static bool internal_check_short_bind(const ra8_viewer_reader_requirements_t* need)
{
  if ((need->required_bytes == 0U) || (need->required_bytes > sizeof(s_reader))) {
    return false;
  }
  (void)memset(s_reader, (int)k_test_sentinel, need->required_bytes);
  ra8_viewer_reader_t*          reader = (ra8_viewer_reader_t*)(uintptr_t)1U;
  ra8_viewer_workspace_report_t report = {};
  const ra8_err_t               error =
    ra8_viewer_reader_bind(&reader, s_reader, need->required_bytes - 1U, need, &report);
  return (error == k_ra8_err_invalid_size) && (reader == nullptr) &&
         (report.required_bytes == need->required_bytes) &&
         (report.supplied_bytes == (need->required_bytes - 1U)) &&
         (s_reader[0U] == (uint8_t)k_test_sentinel) &&
         (s_reader[need->required_bytes - 1U] == (uint8_t)k_test_sentinel);
}

/** @brief Verify metadata fields match expected book identity and counts. */
RA8_INTERNAL static bool internal_check_metadata(const ra8_viewer_reader_t*  reader,
                                                 const test_expected_meta_t* want)
{
  ra8_viewer_book_metadata_t meta = {};
  if (ra8_viewer_book_metadata(reader, &meta) != k_ra8_ok) {
    return false;
  }
  return (strcmp(meta.title, want->title) == 0) && (strcmp(meta.author, want->author) == 0) &&
         (strcmp(meta.language, want->language) == 0) &&
         (strcmp(meta.identifier, want->identifier) == 0) &&
         (meta.chapter_count == want->chapter_count) &&
         (meta.page_count == ra8_viewer_page_count(reader)) &&
         (meta.page_count >= want->min_pages) && (meta.is_rtl == want->is_rtl);
}

/** @brief Render one page through tile565 and assert exact CRC32 parity. */
RA8_INTERNAL static bool
internal_verify_page_crc(ra8_viewer_reader_t* reader, uint32_t page, uint32_t want_crc)
{
  uint32_t                      width  = 0U;
  uint32_t                      height = 0U;
  uint16_t*                     pixels = nullptr;
  ra8_viewer_workspace_report_t report = {};
  if ((ra8_viewer_render_page(reader, page) != k_ra8_ok) ||
      (ra8_viewer_render_tile565(reader,
                                 page,
                                 s_tile,
                                 sizeof(s_tile),
                                 &width,
                                 &height,
                                 &pixels,
                                 &report) != k_ra8_ok)) {
    return false;
  }
  const uint32_t got_crc = internal_crc_pixels(pixels, (size_t)width * (size_t)height);
  return (pixels == (uint16_t*)s_tile) && (width == (uint32_t)k_ra8_viewer_fb_width) &&
         (height == (uint32_t)k_ra8_viewer_fb_height) &&
         internal_has_content(pixels, (size_t)width * (size_t)height) && (got_crc == want_crc);
}

/** @brief Check out-of-range page, short tile, and container refusal guards. */
RA8_INTERNAL static bool internal_check_open_guards(ra8_viewer_reader_t* reader, uint32_t pages)
{
  size_t required  = 0U;
  size_t alignment = 0U;
  if ((ra8_viewer_tile_requirements(reader, 0U, &required, &alignment) != k_ra8_ok) ||
      (required != sizeof(s_tile)) || (alignment > alignof(max_align_t))) {
    return false;
  }
  uint32_t                      width        = 0U;
  uint32_t                      height       = 0U;
  uint16_t*                     pixels       = nullptr;
  ra8_viewer_workspace_report_t short_report = {};
  ra8_imgdec_name_t             cname        = {};
  return (ra8_viewer_render_page(reader, pages) == k_ra8_err_out_of_range) &&
         (ra8_viewer_render_tile565(reader,
                                    0U,
                                    s_tile,
                                    required - 1U,
                                    &width,
                                    &height,
                                    &pixels,
                                    &short_report) == k_ra8_err_invalid_size) &&
         (pixels == nullptr) && (short_report.required_bytes == required) &&
         (ra8_viewer_page_container(reader, 0U, &cname) == k_ra8_err_not_supported);
}

/** @brief Bind, open, verify metadata, forward/reverse page CRCs, and close. */
RA8_INTERNAL static bool internal_verify_document(const char*                 path,
                                                  const test_expected_meta_t* want_meta,
                                                  const test_ref_crcs_t*      ref_crcs)
{
  ra8_viewer_reader_requirements_t need = {};
  if ((ra8_viewer_reader_requirements(path, &need) != k_ra8_ok) ||
      (need.engine != (uint32_t)k_ra8_viewer_engine_reflow) || !internal_check_short_bind(&need)) {
    return false;
  }
  ra8_viewer_reader_t*          reader = nullptr;
  ra8_viewer_workspace_report_t report = {};
  if ((ra8_viewer_reader_bind(&reader, s_reader, sizeof(s_reader), &need, &report) != k_ra8_ok) ||
      (ra8_viewer_open(reader, path) != k_ra8_ok)) {
    ra8_viewer_close(reader);
    return false;
  }
  const uint32_t pages = ra8_viewer_page_count(reader);
  bool ok = (pages == ref_crcs->page_count) && internal_check_metadata(reader, want_meta) &&
            internal_check_open_guards(reader, pages);
  /* Forward sweep across every chapter and page. */
  for (uint32_t p = 0U; ok && (p < pages); ++p) {
    ok = internal_verify_page_crc(reader, p, ref_crcs->crc32[p]);
  }
  /* Reverse sweep proves deterministic chapter reload when turning back. */
  for (uint32_t i = 0U; ok && (i < pages); ++i) {
    const uint32_t p = pages - 1U - i;
    ok               = internal_verify_page_crc(reader, p, ref_crcs->crc32[p]);
  }
  /* Distinct pages must produce distinct pixel digests. */
  ok = ok && (ref_crcs->crc32[0U] != ref_crcs->crc32[1U]) &&
       (ref_crcs->crc32[1U] != ref_crcs->crc32[pages - 1U]);
  ra8_viewer_close(reader);
  ra8_viewer_book_metadata_t closed_meta = {};
  return ok && (ra8_viewer_page_count(reader) == 0U) &&
         (ra8_viewer_book_metadata(reader, &closed_meta) == k_ra8_err_invalid_state) &&
         (ra8_viewer_book_metadata(nullptr, &closed_meta) == k_ra8_err_null_ptr) &&
         (ra8_viewer_book_metadata(reader, nullptr) == k_ra8_err_null_ptr);
}

/** @brief Verify malformed document fails cleanly on a dirty workspace. */
RA8_INTERNAL static bool internal_verify_refusal(const char* path)
{
  ra8_viewer_reader_requirements_t need = {};
  if ((ra8_viewer_reader_requirements(path, &need) != k_ra8_ok) ||
      (need.required_bytes > sizeof(s_reader))) {
    return false;
  }
  (void)memset(s_reader, (int)k_test_sentinel, need.required_bytes);
  ra8_viewer_reader_t*          reader = nullptr;
  ra8_viewer_workspace_report_t report = {};
  if (ra8_viewer_reader_bind(&reader, s_reader, sizeof(s_reader), &need, &report) != k_ra8_ok) {
    return false;
  }
  const ra8_err_t open_err = ra8_viewer_open(reader, path);
  ra8_viewer_close(reader);
  return (open_err != k_ra8_ok) && (ra8_viewer_page_count(reader) == 0U);
}

/** @brief Verify dirty-workspace failed open recovers cleanly to open both formats. */
RA8_INTERNAL static bool internal_verify_dirty_recovery(const char*            bad_path,
                                                        const char*            rabook_path,
                                                        const test_ref_crcs_t* rbk_crcs,
                                                        const char*            epub_path,
                                                        const test_ref_crcs_t* epub_crcs)
{
  ra8_viewer_reader_requirements_t need = {};
  if (ra8_viewer_reader_requirements(rabook_path, &need) != k_ra8_ok) {
    return false;
  }
  (void)memset(s_reader, (int)k_test_sentinel, need.required_bytes);
  ra8_viewer_reader_t*          reader = nullptr;
  ra8_viewer_workspace_report_t report = {};
  if (ra8_viewer_reader_bind(&reader, s_reader, sizeof(s_reader), &need, &report) != k_ra8_ok) {
    return false;
  }
  if ((ra8_viewer_open(reader, bad_path) == k_ra8_ok) || (ra8_viewer_page_count(reader) != 0U)) {
    ra8_viewer_close(reader);
    return false;
  }
  bool ok = (ra8_viewer_open(reader, rabook_path) == k_ra8_ok) &&
            internal_verify_page_crc(reader, 0U, rbk_crcs->crc32[0U]);
  ra8_viewer_close(reader);
  ok = ok && (ra8_viewer_open(reader, epub_path) == k_ra8_ok) &&
       internal_verify_page_crc(reader, 0U, epub_crcs->crc32[0U]);
  ra8_viewer_close(reader);
  return ok && (ra8_viewer_page_count(reader) == 0U);
}

/** @brief Write one scratch refusal fixture, assert rejection, and unlink it. */
RA8_INTERNAL static bool
internal_refuse_blob(const char* dir, const char* name, const uint8_t* data, size_t len)
{
  char path[k_test_path_cap];
  (void)snprintf(path, sizeof(path), "%s/%s", dir, name);
  const bool ok =
    (len > 0U) && internal_write_file(path, data, len) && internal_verify_refusal(path);
  (void)unlink(path);
  return ok;
}

/** @brief Emit all malformed EPUB/RABOOK fixtures and assert clean refusal. */
RA8_INTERNAL static bool internal_run_refusal_suite(const char* dir, size_t valid_epub_len)
{
  static const uint8_t k_bad_bytes[k_bad_sample_len] =
    {'B', 'A', 'D', '_', 'D', 'A', 'T', 'A', 0U, 1U, 2U, 3U};
  static const uint8_t k_trunc_rbkc[k_book_container_header_len] = {'R', 'B', 'K', 'C'};
  bool                 ok =
    internal_refuse_blob(dir, "bad.epub", k_bad_bytes, sizeof(k_bad_bytes)) &&
    internal_refuse_blob(dir, "trunc.epub", s_zip_buf, valid_epub_len / (size_t)k_trunc_divisor) &&
    internal_refuse_blob(dir, "empty_spine.epub", s_zip_buf, internal_build_empty_spine_epub()) &&
    internal_refuse_blob(dir, "bad.rabook", k_bad_bytes, sizeof(k_bad_bytes)) &&
    internal_refuse_blob(dir, "trunc_rbkc.rabook", k_trunc_rbkc, sizeof(k_trunc_rbkc));
  if (!ok || !internal_build_flat_book(0U, (uint32_t)k_test_chapters, false)) {
    return false;
  }
  ok =
    ok && internal_refuse_blob(dir, "zero_rbkc.rabook", s_rbkc_buf, internal_pack_rbkc(0U, false));
  ok = ok && internal_refuse_blob(dir,
                                  "bomb_rbkc.rabook",
                                  s_rbkc_buf,
                                  internal_pack_rbkc((uint64_t)k_test_bomb_bytes, false));
  ok = ok && internal_refuse_blob(dir,
                                  "corrupt_zlib.rabook",
                                  s_rbkc_buf,
                                  internal_pack_rbkc(UINT64_MAX, true));
  ok = ok && internal_build_flat_book(0U, (uint32_t)k_test_chapters, true) &&
       internal_refuse_blob(dir,
                            "bad_crc_flat.rabook",
                            (const uint8_t*)&s_flat_book,
                            sizeof(s_flat_book));
  ok = ok && internal_build_flat_book(0U, 0U, false) &&
       internal_refuse_blob(dir,
                            "zero_chap_flat.rabook",
                            (const uint8_t*)&s_flat_book,
                            sizeof(s_flat_book));
  return ok;
}

/** @brief Run all positive EPUB, RBKC, flat-RTL, and dirty-recovery checks. */
RA8_INTERNAL static bool internal_run_positive_suite(const char*      dir_tpl,
                                                     size_t*          out_epub_len,
                                                     test_ref_crcs_t* epub_crcs,
                                                     test_ref_crcs_t* rbk_crcs)
{
  char epub_path[k_test_path_cap];
  char epb_path[k_test_path_cap];
  char rbkc_path[k_test_path_cap];
  char rbk_path[k_test_path_cap];
  char flat_path[k_test_path_cap];
  char bad_path[k_test_path_cap];
  (void)snprintf(epub_path, sizeof(epub_path), "%s/sample.epub", dir_tpl);
  (void)snprintf(epb_path, sizeof(epb_path), "%s/alias.epb", dir_tpl);
  (void)snprintf(rbkc_path, sizeof(rbkc_path), "%s/sample.rabook", dir_tpl);
  (void)snprintf(rbk_path, sizeof(rbk_path), "%s/alias.rbk", dir_tpl);
  (void)snprintf(flat_path, sizeof(flat_path), "%s/flat_rtl.rabook", dir_tpl);
  (void)snprintf(bad_path, sizeof(bad_path), "%s/bad_recover.rabook", dir_tpl);

  *out_epub_len                        = internal_build_epub_bytes();
  const test_expected_meta_t epub_meta = {"Reflow Integration EPUB",
                                          "Fixture Author",
                                          "en",
                                          "urn:uuid:viewer-reflow-epub",
                                          (uint32_t)k_test_chapters,
                                          (uint32_t)k_test_min_pages,
                                          false};
  const test_expected_meta_t rbk_meta  = {"Compiled Book",
                                          "Book Author",
                                          "en",
                                          "urn:rabook-multi",
                                          (uint32_t)k_test_chapters,
                                          (uint32_t)k_test_min_pages,
                                          false};
  test_expected_meta_t       flat_meta = rbk_meta;
  flat_meta.is_rtl                     = true;

  bool ok = (*out_epub_len > 0U) && internal_write_file(epub_path, s_zip_buf, *out_epub_len) &&
            internal_write_file(epb_path, s_zip_buf, *out_epub_len) &&
            internal_compute_epub_ref_crcs(epub_crcs) &&
            internal_verify_document(epub_path, &epub_meta, epub_crcs) &&
            internal_verify_document(epb_path, &epub_meta, epub_crcs);
  ok      = ok && internal_build_flat_book(0U, (uint32_t)k_test_chapters, false);
  const size_t rbkc_len = ok ? internal_pack_rbkc(UINT64_MAX, false) : 0U;
  ok = ok && (rbkc_len > 0U) && internal_write_file(rbkc_path, s_rbkc_buf, rbkc_len) &&
       internal_write_file(rbk_path, s_rbkc_buf, rbkc_len) &&
       internal_compute_rabook_ref_crcs(rbk_crcs) &&
       internal_verify_document(rbkc_path, &rbk_meta, rbk_crcs) &&
       internal_verify_document(rbk_path, &rbk_meta, rbk_crcs) &&
       internal_build_flat_book((uint32_t)k_book_flag_rtl, (uint32_t)k_test_chapters, false) &&
       internal_write_file(flat_path, (const uint8_t*)&s_flat_book, sizeof(s_flat_book)) &&
       internal_verify_document(flat_path, &flat_meta, rbk_crcs);
  static const uint8_t k_bad_rec[k_bad_sample_len] =
    {'N', 'O', 'P', 'E', 0U, 1U, 2U, 3U, 4U, 5U, 6U, 7U};
  ok = ok && internal_write_file(bad_path, k_bad_rec, sizeof(k_bad_rec)) &&
       internal_verify_dirty_recovery(bad_path, rbkc_path, rbk_crcs, epub_path, epub_crcs);
  (void)unlink(epub_path);
  (void)unlink(epb_path);
  (void)unlink(rbkc_path);
  (void)unlink(rbk_path);
  (void)unlink(flat_path);
  (void)unlink(bad_path);
  return ok;
}

/** @brief Program entry point: build EPUB/RABOOK fixtures and run integration checks. */
int main(void)
{
  if (!internal_prepare_long_text()) {
    return 1;
  }
  char dir_tpl[] = "/tmp/ra8_viewer_reflow_XXXXXX";
  if (mkdtemp(dir_tpl) == nullptr) {
    return 1;
  }
  size_t          epub_len  = 0U;
  test_ref_crcs_t epub_crcs = {};
  test_ref_crcs_t rbk_crcs  = {};
  const bool      ok = internal_run_positive_suite(dir_tpl, &epub_len, &epub_crcs, &rbk_crcs) &&
                       internal_run_refusal_suite(dir_tpl, epub_len);
  if (ok) {
    (void)printf("test_viewer_reflow_workspace: epub pages=%u crc0=0x%08x crcLast=0x%08x | "
                 "rabook pages=%u crc0=0x%08x crcLast=0x%08x\n",
                 epub_crcs.page_count,
                 epub_crcs.crc32[0U],
                 epub_crcs.crc32[epub_crcs.page_count - 1U],
                 rbk_crcs.page_count,
                 rbk_crcs.crc32[0U],
                 rbk_crcs.crc32[rbk_crcs.page_count - 1U]);
  }
  (void)rmdir(dir_tpl);
  return ok ? 0 : 1;
}
