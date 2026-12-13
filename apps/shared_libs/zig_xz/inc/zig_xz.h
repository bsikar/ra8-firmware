/**
 * @file zig_xz.h
 * @brief Freestanding bounded-memory XZ/LZMA2 decoder C ABI (first-party Zig).
 *
 * Zero dynamic allocation: both the decoder state (~31 KiB) and the LZMA2
 * sliding-window dictionary live inside a single caller-supplied scratch buffer.
 * Supports XZ stream/block headers, CRC32 & CRC64-ECMA verification, LZMA2
 * chunks, ARM/ARM-Thumb BCJ filters, and strict decompression-bomb limits.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
  ZIG_XZ_OK                     = 0,
  ZIG_XZ_ERR_NULL_PTR           = 1,
  ZIG_XZ_ERR_INVALID_SIZE       = 2,
  ZIG_XZ_ERR_INVALID_STATE      = 3,
  ZIG_XZ_ERR_INVALID_ARG        = 4,
  ZIG_XZ_ERR_NO_MEM             = 5,
  ZIG_XZ_ERR_NOT_SUPPORTED      = 6,
  ZIG_XZ_ERR_DATA_ERROR         = 7,
  ZIG_XZ_ERR_CHECK_FAILED       = 8,
  ZIG_XZ_ERR_DECOMP_OUTPUT_CAP  = 9,
  ZIG_XZ_ERR_DECOMP_RATIO       = 10,
  ZIG_XZ_ERR_DECOMP_ITERATIONS  = 11,
} zig_xz_err_t;

typedef struct {
  uint64_t max_output_bytes;
  uint32_t max_ratio;
  uint32_t ratio_grace_bytes;
  uint32_t max_iterations;
} zig_xz_limits_t;

typedef struct {
  zig_xz_limits_t limits;
  bool            allow_concatenated;
  bool            allow_check_none;
  bool            allow_bcj;
} zig_xz_config_t;

typedef struct {
  void* dec;
  bool  live;
} zig_xz_stream_t;

typedef size_t (*zig_xz_read_fn)(void* ctx, uint64_t offset, void* buf, size_t len);

bool     zig_xz_magic(const uint8_t* sig, size_t sig_len);
size_t   zig_xz_decoder_size(void);
size_t   zig_xz_decoder_align(void);

uint16_t zig_xz_stream_begin(zig_xz_stream_t*       xs,
                             void*                  scratch,
                             size_t                 scratch_len,
                             const zig_xz_config_t* cfg);

uint16_t zig_xz_stream_run(zig_xz_stream_t* xs,
                           const uint8_t*   in,
                           size_t           in_len,
                           size_t*          in_used,
                           uint8_t*         out,
                           size_t           out_cap,
                           size_t*          out_used,
                           bool*            ended);

void zig_xz_stream_end(zig_xz_stream_t* xs);

uint16_t zig_xz_unwrap(zig_xz_read_fn         read_fn,
                       void*                  ctx,
                       uint64_t               size,
                       uint8_t*               out,
                       size_t                 out_cap,
                       void*                  scratch,
                       size_t                 scratch_len,
                       const zig_xz_config_t* cfg,
                       size_t*                out_len);

#ifdef __cplusplus
}
#endif
