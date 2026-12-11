/* SPDX-License-Identifier: MIT */
/* Copyright (c) 2026 Brighton Sikarskie
 *
 * Host test helper returning C sizeof/alignof of miniz tdefl_compressor so
 * Zig package tests assert exact C/Zig layout parity against the vendored
 * miniz.h header.
 */

#include <stddef.h>
#include <stdint.h>

#define MINIZ_NO_STDIO
#define MINIZ_NO_TIME
#define MINIZ_NO_ARCHIVE_APIS
#define MINIZ_NO_MALLOC
#include "miniz.h"

uint32_t ra8_test_c_tdefl_sizeof(void)
{
  return (uint32_t)sizeof(tdefl_compressor);
}

uint32_t ra8_test_c_tdefl_alignof(void)
{
  return (uint32_t)alignof(tdefl_compressor);
}
