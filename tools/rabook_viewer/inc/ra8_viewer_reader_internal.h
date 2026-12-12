/**
 * @file ra8_viewer_reader_internal.h
 * @brief Cross-translation-unit state for the bounded JOF/comic viewer.
 * @details Shares only caller-bound reader state and explicitly attributed
 * RA8_PRIV engine seams between dispatch, JOF, and comic translation units.
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */
#pragma once

#include <stddef.h>
#include <stdint.h>

#include "comic.h"
#include "epub.h"
#include "jof.h"
#include "longstrip.h"
#include "ra8_attributes.h"
#include "ra8_decomp_limits.h"
#include "ra8_err.h"
#include "ra8_fmt_io.h"
#include "ra8_tile_cache.h"
#include "ra8_viewer_reader.h"
#include "reflow.h"

#ifdef __cplusplus
extern "C" {
#endif

/** @brief Stable constants used by requirements and bind. */
typedef enum : uint32_t {
  k_viewer_jof_cells      = 1U,          /**< One decoded band resident.       */
  k_viewer_jof_buckets    = 64U,         /**< Power-of-two cache bucket count. */
  k_viewer_layout_version = 0x56570003U, /**< Workspace layout ABI guard.      */
  k_viewer_background     = 0x00FFFFFFU, /**< White graphics clear colour.     */
  k_viewer_white_byte     = 0xFFU,       /**< Byte fill for white RGB565.      */
} ra8_viewer_budget_t;

/** @brief Fixed caller-workspace budgets for EPUB/RABOOK reflow. */
typedef enum : uint32_t {
  k_viewer_reflow_page_cap    = 2048U,              /**< Maximum indexed pages.        */
  k_viewer_reflow_xhtml_bytes = 512U * 1024U,       /**< Per-chapter XHTML staging.    */
  k_viewer_reflow_file_bytes  = 4U * 1024U * 1024U, /**< Max raw .rabook container.    */
  k_viewer_reflow_book_bytes  = 8U * 1024U * 1024U, /**< Max inflated .rabook blob.    */
  k_viewer_reflow_font_px     = 24U,                /**< Reader body font size, px.    */
  k_viewer_reflow_body_color  = 0xFF101010U,        /**< Body text colour (ARGB).      */
  k_viewer_reflow_link_color  = 0xFF2A52BEU,        /**< Hyperlink text colour (ARGB). */
} ra8_viewer_reflow_budget_t;

/** @brief Fixed bounded slices for the bare comic engine. */
typedef enum : uint32_t {
  k_viewer_comic_page_cap    = 8192U,              /**< Maximum indexed pages.     */
  k_viewer_comic_name_bytes  = 512U * 1024U,       /**< Member-name arena bytes.   */
  k_viewer_comic_page_bytes  = 4U * 1024U * 1024U, /**< Encoded-page resident cap. */
  k_viewer_comic_arena_bytes = 8U * 1024U * 1024U, /**< stb decode arena capacity. */
} ra8_viewer_comic_budget_t;

/** @brief Raw host descriptor behind the reusable positional-read callback. */
typedef struct {
  uint64_t size;    /**< Document length in bytes.    */
  int      fd;      /**< Owned descriptor while open. */
  bool     is_open; /**< Descriptor ownership flag.   */
} viewer_file_ctx_t;

/** @brief Optional cleanup hook for caller/host-owned source handles. */
typedef void (*viewer_source_close_fn)(void* ctx);

/** @brief Caller-bound JOF engine and one-band cache backing. */
typedef struct {
  /** JOF decoder callback state. */
  longstrip_decode_ctx_t dctx;
  /** One-band keyed cache. */
  ra8_tile_cache_t cache;
  /** Scroll/composite engine. */
  longstrip_t strip;
  /** One decoded-band buffer. */
  uint8_t* cells;
  /** Single cache metadata entry. */
  ra8_keycache_cell_t* meta;
  /** Single cache key. */
  ra8_tile_key_t* keys;
  /** Single cache dimensions entry. */
  ra8_tile_dims_t* dims;
  /** Hash bucket heads. */
  int32_t* buckets;
  /** Compressed-band staging. */
  uint8_t* scratch;
  /** Bound decoded-band bytes. */
  size_t cell_cap;
  /** Bound compressed staging bytes. */
  size_t scratch_cap;
  /** Page height on the strip. */
  uint32_t viewport_h;
  /** Horizontal target centring. */
  int32_t x_off;
} viewer_jof_t;

/** @brief Bare comic engine and every caller-bound backing slice. */
typedef struct {
  comic_t       archive;   /**< Open CBZ/CBR/CBT facade.         */
  comic_page_t* pages;     /**< Resident sorted page index.      */
  char*         names;     /**< Resident member-name arena.      */
  uint8_t*      page;      /**< Resident encoded-image bytes.    */
  uint8_t*      arena;     /**< stb caller-owned decode arena.   */
  size_t        page_cap;  /**< Encoded-image capacity in bytes. */
  size_t        arena_cap; /**< Decode-arena capacity in bytes.  */
} viewer_comic_t;

/** @brief Maps one global book page back to its chapter and local page. */
typedef struct {
  uint32_t chapter;    /**< Spine chapter index.          */
  uint32_t local_page; /**< Page index within @p chapter. */
} viewer_reflow_page_t;

/** @brief Caller-bound EPUB and RABOOK reflow engine backing. */
typedef struct {
  epub_book_t*          epub;           /**< Bound EPUB reader handle.       */
  reflow_t*             engine;         /**< Bound reflow pagination handle. */
  viewer_reflow_page_t* pages;          /**< Global-to-chapter page map.     */
  uint8_t*              xhtml;          /**< Per-chapter XHTML staging.      */
  uint8_t*              file_buf;       /**< Raw .rabook container storage.  */
  uint8_t*              book_buf;       /**< Inflated .rabook blob storage.  */
  size_t                xhtml_cap;      /**< XHTML capacity in bytes.        */
  size_t                file_cap;       /**< Container capacity in bytes.    */
  size_t                book_cap;       /**< Inflated blob capacity, bytes.  */
  const void*           book_base;      /**< Validated flat RABOOK1 blob.    */
  size_t                book_size;      /**< Validated flat blob size.       */
  uint32_t              chapter_count;  /**< Total spine chapters.           */
  uint32_t              page_count;     /**< Total paginated pages.          */
  uint32_t              loaded_chapter; /**< Currently laid-out chapter.     */
  bool                  is_epub;        /**< True for EPUB; false RABOOK.    */
} viewer_reflow_t;

/** @brief Bound reader state; every buffer is borrowed from one workspace. */
struct ra8_viewer_reader {
  ra8_fmt_source_t       source;       /**< Active positioned-read source.      */
  viewer_source_close_fn source_close; /**< Optional cleanup for @p source.ctx. */
  viewer_file_ctx_t      host_file;    /**< Host-fd storage for path opens.     */
  bool                   is_bound;     /**< Successful workspace bind flag.     */
  bool                   is_open;      /**< Successful engine-open flag.        */
  uint32_t               engine;       /**< ::ra8_viewer_reader_engine_t value. */
  ra8_decomp_limits_t    limits;       /**< Shared untrusted-input policy.      */
  uint16_t*              fb;           /**< Fixed headless framebuffer.         */
  uint32_t*              tile_wpx;     /**< Native width per viewport tile.     */
  uint32_t*              tile_hpx;     /**< Native height per viewport tile.    */
  uint32_t               tile_cap;     /**< Bound dimension entries.            */
  uint32_t               tile_n;       /**< Populated dimension entries.        */
  uint16_t*              rt565;        /**< Current composite target.           */
  uint32_t               rt_w;         /**< Current target width.               */
  uint32_t               rt_h;         /**< Current target height.              */
  viewer_jof_t           jof;          /**< JOF engine and caller-bound cache.  */
  viewer_comic_t         comic;        /**< Comic engine and caller slices.     */
  viewer_reflow_t        reflow;       /**< EPUB/RABOOK reflow engine slices.   */
};

/** @brief JOF positional-reader seam over an active source or reader. */
RA8_PRIV [[nodiscard]] ra8_err_t
priv_viewer_pread(void* ctx, uint64_t offset, uint8_t* buffer, size_t length, size_t* out_read);

/** @brief Check whether @p format selects the engine frozen at bind time. */
RA8_PRIV [[nodiscard]] bool priv_viewer_engine_matches(const ra8_viewer_reader_t* reader,
                                                       ra8_viewer_format_t        format);

/** @brief Open the engine with caller-supplied source and optional closer. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_open_bound_source(ra8_viewer_reader_t*    reader,
                                                               ra8_viewer_format_t     format,
                                                               const ra8_fmt_source_t* source,
                                                               viewer_source_close_fn  close_fn);

/** @brief Open and wire the JOF engine over a bound reader. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_open_jof(ra8_viewer_reader_t* reader);

/**
 * @brief Adapt exact descriptor reads to the comic size-returning seam.
 * @details Delegates to the reader's positional I/O contract and converts a
 * successful exact read to its byte count, while every failure becomes zero.
 * @param[in] ctx Bound ::viewer_file_ctx_t.
 * @param[in] offset Absolute source offset.
 * @param[out] buffer Destination for exactly @p length bytes.
 * @param[in] length Requested byte count.
 * @return Exact bytes read or zero on any descriptor/read failure.
 * @retval 0 The positional read failed or could not complete exactly.
 * @pre @p ctx is non-NULL and names an open viewer descriptor.
 * @pre @p buffer spans @p length writable bytes when length is non-zero.
 * @post Success initializes exactly @p length destination bytes.
 * @post Failure publishes no partial byte count to the comic facade.
 * @note Not thread-safe; shares descriptor state with the reader.
 * @since 0.1.0
 */
RA8_PRIV size_t priv_viewer_comic_read(void* ctx, uint64_t offset, void* buffer, size_t length);

/** @brief Open a bare CBZ/CBR/CBT engine over a bound reader. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_open_comic(ra8_viewer_reader_t* reader);

/** @brief Render one JOF viewport into the fixed framebuffer. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_render_jof(ra8_viewer_reader_t* reader, uint32_t page);

/** @brief Render one comic page into the fixed framebuffer. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_render_comic(ra8_viewer_reader_t* reader,
                                                          uint32_t             page);

/** @brief Render one JOF viewport into caller-owned RGB565 output. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_tile_jof(ra8_viewer_reader_t* reader,
                                                      uint32_t             index,
                                                      uint16_t*            pixels,
                                                      size_t               pixel_bytes,
                                                      uint32_t*            width,
                                                      uint32_t*            height);

/** @brief Render one comic page into caller-owned RGB565 storage. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_tile_comic(ra8_viewer_reader_t* reader,
                                                        uint32_t             index,
                                                        uint16_t*            pixels,
                                                        size_t               pixel_bytes,
                                                        uint32_t*            width,
                                                        uint32_t*            height);

/** @brief Validate, open, and paginate an EPUB or RABOOK document. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_open_reflow(ra8_viewer_reader_t* reader);

/** @brief Release EPUB/reflow engine state owned by @p reader. */
RA8_PRIV void priv_viewer_close_reflow(ra8_viewer_reader_t* reader);

/** @brief Render one reflow page into the fixed framebuffer. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_render_reflow(ra8_viewer_reader_t* reader,
                                                           uint32_t             page);

/** @brief Render one reflow page into caller-owned RGB565 storage. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_tile_reflow(ra8_viewer_reader_t* reader,
                                                         uint32_t             index,
                                                         uint16_t*            pixels,
                                                         size_t               pixel_bytes,
                                                         uint32_t*            width,
                                                         uint32_t*            height);

/** @brief Populate borrowed metadata and chapter/page counts for a reflow book. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_reflow_metadata(const ra8_viewer_reader_t*  reader,
                                                             ra8_viewer_book_metadata_t* out);

/**
 * @brief Name the container one comic page holds.
 * @details Re-extracts the page into the resident slice and answers from
 * ::ra8_imgdec_identify, the one naming table in the tree. It makes no claim
 * about whether the bound decoder can open what it names.
 * @param[in,out] reader Open comic reader.
 * @param[in] page Page index below the comic page count.
 * @param[out] out Receives the container and its borrowed canonical names.
 * @return Naming status.
 * @retval k_ra8_ok @p out holds a complete naming record.
 * @retval k_ra8_err_not_found The page carries no recognised signature.
 * @pre @p reader owns an open comic and @p page is in range.
 * @pre @p out is writable.
 * @post On any non-ok return `*out` is zeroed.
 * @post The resident encoded-page slice holds @p page on success.
 * @note Not thread-safe; reuses the one resident page slice.
 * @since 0.1.0
 */
RA8_PRIV [[nodiscard]] ra8_err_t
priv_viewer_comic_container(ra8_viewer_reader_t* reader, uint32_t page, ra8_imgdec_name_t* out);

/** @brief Probe every comic page into the bound dimension arrays. */
RA8_PRIV [[nodiscard]] ra8_err_t priv_viewer_size_comic_tiles(ra8_viewer_reader_t* reader);

/**
 * @brief Populate native tile dimensions after the strip opens.
 * @details Clips the last viewport to the remaining canvas rows.
 * @param[in,out] reader Open JOF reader.
 * @param[in] count Number of dimension entries to populate.
 * @pre @p reader has parsed JOF geometry.
 * @pre @p count does not exceed the bound tile capacity.
 * @post Every width equals the strip width.
 * @post Every height is non-zero and at most the viewport height.
 * @note Not thread-safe; mutates reader dimension arrays.
 * @since 0.1.0
 */
RA8_PRIV void priv_viewer_size_jof_tiles(ra8_viewer_reader_t* reader, uint32_t count);

#ifdef __cplusplus
}
#endif
