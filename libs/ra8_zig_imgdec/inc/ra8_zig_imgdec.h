/**
 * @file ra8_zig_imgdec.h
 * @brief Bind the first-party Zig PNG/JPEG/BMP decoder as an `ra8_imgdec`
 *        backend (RA8FW-1608).
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stddef.h>
#include <stdint.h>

#include "ra8_err.h"
#include "ra8_imgdec.h"
#include "ra8_imgdec_scratch.h"

/**
 * @brief Default recommended scratch budget (bytes) for BMP, non-interlaced
 *        PNG, and baseline JPEG row-streaming decode.
 */
#define RA8_ZIG_IMGDEC_DEFAULT_SCRATCH_BYTES (128U * 1024U)

/**
 * @brief Bind the first-party Zig PNG/JPEG/BMP decoder into an ::ra8_imgdec_t
 *        handle using a caller-owned ::ra8_imgdec_scratch_t buffer.
 *
 * @param[out] out     Handle to bind. Overwritten whole on success.
 * @param[in]  scratch Caller-owned scratch buffer. Must outlive @p out.
 *
 * @return ra8_err_t ::k_ra8_ok when bound.
 * @retval k_ra8_err_null_ptr @p out or @p scratch was NULL.
 */
[[nodiscard]] ra8_err_t ra8_zig_imgdec_bind(ra8_imgdec_t*         out,
                                            ra8_imgdec_scratch_t* scratch);

#ifdef __cplusplus
}
#endif
