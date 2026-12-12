/**
 * @file test_ra8_io_blockdev_backends.c
 * @brief Unit tests for the ra8_io hardware block-device backends.
 *
 * @details
 * Exercises the backends that are reachable under `RA8_OFF_TARGET`:
 *   - sdram: full read/write/erase/caps over the fake SDRAM window.
 *   - xspi : geometry validation plus a NOR read-modify-write round-trip over
 *            the register-level NOR model in `tests/mocks/src/ra8_fake_xspi_flash.c`,
 *            including the property that a write preserves untouched blocks in
 *            the same sector.
 *   - mram : the data-MRAM fence (reject mis-aligned / out-of-region windows),
 *            capabilities, and a memory-mapped read of poked data.
 *   - sdspi / sdhi: bind + NULL-guard (the data path needs a real card, so it
 *            is exercised by ra8_emulator / HIL, not here).
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#include <stdint.h>
#include <string.h>

#include "ra8_attributes.h"
#include "ra8_err.h"
#include "ra8_fake_mmio.h"
#include "ra8_fake_xspi_flash.h"
#include "ra8_flash_regs.h"
#include "ra8_io_blockdev.h"
#include "ra8_io_blockdev_mram.h"
#include "ra8_io_blockdev_ram.h"
#include "ra8_io_blockdev_sdhi.h"
#include "ra8_io_blockdev_sdram.h"
#include "ra8_io_blockdev_sdspi.h"
#include "ra8_io_blockdev_xspi.h"
#include "ra8_ospi_regs.h"
#include "ra8_xspi.h"
#include "unity_minimal.h"

/** @brief Distinguishable payloads across the interchangeable backends. */
typedef enum : uint8_t {
  k_bdb_fill_payload = 0xAAU, /**< Written then read back through a backend. */
  k_bdb_fill_second  = 0x3CU, /**< Second pattern, proving no stale cache.   */
} bdb_fill_t;

/**
 * @enum io_blockdev_backends_fixture_t
 * @brief The payload generators and their seeds, plus protocol and on-disk field offsets, and the byte-level helpers.
 */
typedef enum : uint8_t {
  k_bd_pattern_stride = 5U, /**< Stride of the first backend's generator, `i * 5 + 1`. */
  k_bd_pattern_xor =
    0x5AU, /**< XOR mask of the second backend's generator, so same-index backends differ. */
  k_bd_pattern_offset =
    9U, /**< Offset of the windowed backend's generator, proving a shifted-range window mapping. */
  /** Low-byte mask used to split the connection handle little-endian. */
  k_byte_mask = 0xFFU,
} io_blockdev_backends_fixture_t;

/**
 * @enum t_backend_const_t
 * @brief Fixture sizes.
 */
typedef enum : uint32_t {
  k_t_sdram_blocks   = 64,     /**< 32 KiB inside the fake SDRAM window.                */
  k_t_xspi_blocks    = 8,      /**< 4 KiB == one NOR sector of the model.               */
  k_t_mram_blocks    = 4,      /**< 2 KiB inside the upper Code-MRAM scratch window.    */
  k_t_mram_oversize  = 2048,   /**< > 512 KiB / 512 -- past the upper Code-MRAM window. */
  k_t_sdram_oversize = 200000, /**< > 64 MiB / 512 -- rejected by sdram init.           */
} t_backend_const_t;

/* =============================================================================
 * sdram
 * =============================================================================
 */

/**
 * @par MC/DC:
 * (no compound decisions under test -- sdram init rejects NULL/zero/oversize via
 * independent single-condition guards, then a read/write/erase round-trip) @brief Verify sdram backend behavior. @details Executes the sdram backend scenario with bounded fixture state and asserts the contract-specific result. @pre Fixed-capacity fixture storage required by this operation is available. @pre Arguments follow the interface contract exercised by this helper. @post Documented outputs contain the exercised result when the operation succeeds. @post Mutations remain confined to documented outputs and file-local fixture state. @note File-local helper; no ownership escapes this focused test executable. @since 0.1.0 */
RA8_INTERNAL static void internal_test_sdram_backend(void)
{
  TEST_BEGIN("sdram backend");
  ra8_io_blockdev_t           bd    = {};
  ra8_io_blockdev_ram_state_t state = {};
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_io_blockdev_sdram_init(nullptr, &state, k_t_sdram_blocks));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_io_blockdev_sdram_init(&bd, nullptr, k_t_sdram_blocks));
  TEST_ASSERT_EQ(k_ra8_err_invalid_size, ra8_io_blockdev_sdram_init(&bd, &state, 0));
  TEST_ASSERT_EQ(k_ra8_err_invalid_size,
                 ra8_io_blockdev_sdram_init(&bd, &state, k_t_sdram_oversize));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_sdram_init(&bd, &state, k_t_sdram_blocks));

  ra8_io_blockdev_caps_t caps = {};
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_get_caps(&bd, &caps));
  TEST_ASSERT_EQ(k_t_sdram_blocks, caps.block_count);
  TEST_ASSERT_EQ(k_ra8_io_erase_value_zero, caps.erase_value);

  uint8_t out[(size_t)k_ra8_io_block_size_bytes];
  for (uint32_t i = 0; i < (uint32_t)k_ra8_io_block_size_bytes; ++i) {
    out[i] = (uint8_t)(((i * k_bd_pattern_stride) + 1U) & k_byte_mask);
  }
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_write(&bd, 3, 1, out));
  uint8_t in[(size_t)k_ra8_io_block_size_bytes] = {};
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_read(&bd, 3, 1, in));
  TEST_ASSERT(memcmp(in, out, sizeof(in)) == 0);

  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_erase(&bd, 3, 1));
  (void)memset(in, k_bdb_fill_payload, sizeof(in));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_read(&bd, 3, 1, in));
  TEST_ASSERT_EQ(0, in[0]);
  TEST_ASSERT_EQ(0, in[(size_t)k_ra8_io_block_size_bytes - 1U]);
  TEST_END("sdram backend");
}

/* =============================================================================
 * xspi (OSPI NOR) -- read-modify-write over the tests/mocks NOR model
 * =============================================================================
 */

/**
 * @par MC/DC:
 * (no compound decisions under test -- xspi geometry init rejects each bad
 * argument via independent single-condition guards) @brief Verify xspi geom behavior. @details Executes the xspi geom scenario with bounded fixture state and asserts the contract-specific result. @pre Fixed-capacity fixture storage required by this operation is available. @pre Arguments follow the interface contract exercised by this helper. @post Documented outputs contain the exercised result when the operation succeeds. @post Mutations remain confined to documented outputs and file-local fixture state. @note File-local helper; no ownership escapes this focused test executable. @since 0.1.0 */
RA8_INTERNAL static void internal_test_xspi_geom(void)
{
  TEST_BEGIN("xspi geom validation");
  ra8_io_blockdev_t            bd    = {};
  ra8_io_blockdev_xspi_state_t state = {};
  /* instance out of range */
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_io_blockdev_xspi_init(&bd, &state, 2, 0, 8, false));
  /* base offset not sector-aligned */
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_io_blockdev_xspi_init(&bd, &state, 0, 1, 8, false));
  /* block_count not a whole number of sectors */
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_io_blockdev_xspi_init(&bd, &state, 0, 0, 5, false));
  /* zero block_count */
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_io_blockdev_xspi_init(&bd, &state, 0, 0, 0, false));
  /* NULL guards */
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_io_blockdev_xspi_init(nullptr, &state, 0, 0, 8, false));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_io_blockdev_xspi_init(&bd, nullptr, 0, 0, 8, false));
  TEST_END("xspi geom validation");
}

/**
 * @par MC/DC:
 * (no compound decisions under test -- erase the sector, write one block, read
 * it back; write a different pair of blocks and confirm the first block is
 * preserved by the whole-sector read-modify-write) @brief Verify xspi rmw roundtrip behavior. @details Executes the xspi rmw roundtrip scenario with bounded fixture state and asserts the contract-specific result. @pre Fixed-capacity fixture storage required by this operation is available. @pre Arguments follow the interface contract exercised by this helper. @post Documented outputs contain the exercised result when the operation succeeds. @post Mutations remain confined to documented outputs and file-local fixture state. @note File-local helper; no ownership escapes this focused test executable. @since 0.1.0 */
RA8_INTERNAL static void internal_test_xspi_rmw_roundtrip(void)
{
  TEST_BEGIN("xspi RMW round-trip");
  /* The driver's real register sequence needs the tests/mocks NOR model
   * to service each TRREQ kick and back the flash data. */
  ra8_fake_mmio_reset();
  ra8_fake_xspi_flash_install();
  TEST_ASSERT_EQ(k_ra8_ok, ra8_xspi_init(0, k_ra8_xspi_lio_1s1s1s));
  ra8_io_blockdev_t            bd    = {};
  ra8_io_blockdev_xspi_state_t state = {};
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_xspi_init(&bd, &state, 0, 0, k_t_xspi_blocks, false));

  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_erase(&bd, 0, k_t_xspi_blocks));

  uint8_t a[(size_t)k_ra8_io_block_size_bytes];
  for (uint32_t i = 0; i < (uint32_t)k_ra8_io_block_size_bytes; ++i) {
    a[i] = (uint8_t)((i ^ k_bd_pattern_xor) & k_byte_mask);
  }
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_write(&bd, 2, 1, a));

  uint8_t got[(size_t)k_ra8_io_block_size_bytes] = {};
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_read(&bd, 2, 1, got));
  TEST_ASSERT(memcmp(got, a, sizeof(got)) == 0);

  /* Write blocks 5..6 (same 4 KiB sector); block 2 must survive the RMW. */
  uint8_t b[(size_t)k_ra8_io_block_size_bytes * 2U];
  (void)memset(b, k_bdb_fill_second, sizeof(b));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_write(&bd, 5, 2, b));

  (void)memset(got, 0, sizeof(got));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_read(&bd, 2, 1, got));
  TEST_ASSERT(memcmp(got, a, sizeof(got)) == 0);
  uint8_t got2[(size_t)k_ra8_io_block_size_bytes * 2U] = {};
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_read(&bd, 5, 2, got2));
  TEST_ASSERT(memcmp(got2, b, sizeof(got2)) == 0);
  TEST_END("xspi RMW round-trip");
}

/* =============================================================================
 * mram -- fence + caps + memory-mapped read
 * =============================================================================
 */

/**
 * @par MC/DC:
 * (no compound decisions under test -- the fence is a chain of single-condition
 * guards; each rejection and the accept path is hit) @brief Verify mram fence behavior. @details Executes the mram fence scenario with bounded fixture state and asserts the contract-specific result. @pre Fixed-capacity fixture storage required by this operation is available. @pre Arguments follow the interface contract exercised by this helper. @post Documented outputs contain the exercised result when the operation succeeds. @post Mutations remain confined to documented outputs and file-local fixture state. @note File-local helper; no ownership escapes this focused test executable. @since 0.1.0 */
RA8_INTERNAL static void internal_test_mram_fence(void)
{
  TEST_BEGIN("mram fence");
  ra8_io_blockdev_t            bd    = {};
  ra8_io_blockdev_mram_state_t state = {};
  const uintptr_t              base  = (uintptr_t)k_ra8_io_mram_scratch_start;

  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_io_blockdev_mram_init(nullptr, &state, base, k_t_mram_blocks, false));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_io_blockdev_mram_init(&bd, nullptr, base, k_t_mram_blocks, false));
  /* misaligned base (not 32-byte aligned) */
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg,
                 ra8_io_blockdev_mram_init(&bd, &state, base + 1U, k_t_mram_blocks, false));
  /* base in the reserved lower Code-MRAM firmware region */
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg,
                 ra8_io_blockdev_mram_init(&bd,
                                           &state,
                                           (uintptr_t)k_ra8_flash_code_start,
                                           k_t_mram_blocks,
                                           false));
  /* base in the write-once Extra-MRAM OTP region */
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg,
                 ra8_io_blockdev_mram_init(&bd,
                                           &state,
                                           (uintptr_t)k_ra8_flash_extra_start,
                                           k_t_mram_blocks,
                                           false));
  /* window runs past the upper Code-MRAM scratch window */
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg,
                 ra8_io_blockdev_mram_init(&bd, &state, base, k_t_mram_oversize, false));
  /* valid */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_mram_init(&bd, &state, base, k_t_mram_blocks, false));

  ra8_io_blockdev_caps_t caps = {};
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_get_caps(&bd, &caps));
  TEST_ASSERT_EQ(k_t_mram_blocks, caps.block_count);
  TEST_ASSERT_EQ(k_ra8_io_erase_value_ones, caps.erase_value);
  TEST_ASSERT(caps.must_erase_before_write);

  /* memory-mapped read: poke known bytes into the window, read them back */
  volatile uint8_t* win = (volatile uint8_t*)base;
  for (uint32_t i = 0; i < (uint32_t)k_ra8_io_block_size_bytes; ++i) {
    win[i] = (uint8_t)((i + k_bd_pattern_offset) & k_byte_mask);
  }
  uint8_t got[(size_t)k_ra8_io_block_size_bytes] = {};
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_read(&bd, 0, 1, got));
  for (uint32_t i = 0; i < (uint32_t)k_ra8_io_block_size_bytes; ++i) {
    TEST_ASSERT_EQ(((i + (uint32_t)k_bd_pattern_offset) & (uint32_t)k_byte_mask), got[i]);
  }
  TEST_END("mram fence");
}

/* =============================================================================
 * mram -- OOB bounds, extended fence, zero block_count
 * =============================================================================
 */

/**
 * @par MC/DC:
 * (no compound decisions under test -- each rejection guard is a single-condition
 * check; exercises count-overflow, lba-overflow, base-above-region, and zero
 * block_count init guards) @brief Verify mram oob and init ext behavior. @details Executes the mram oob and init ext scenario with bounded fixture state and asserts the contract-specific result. @pre Fixed-capacity fixture storage required by this operation is available. @pre Arguments follow the interface contract exercised by this helper. @post Documented outputs contain the exercised result when the operation succeeds. @post Mutations remain confined to documented outputs and file-local fixture state. @note File-local helper; no ownership escapes this focused test executable. @since 0.1.0 */
RA8_INTERNAL static void internal_test_mram_oob_and_init_ext(void)
{
  TEST_BEGIN("mram oob and init extended");
  ra8_io_blockdev_t            bd    = {};
  ra8_io_blockdev_mram_state_t state = {};
  const uintptr_t              base  = (uintptr_t)k_ra8_io_mram_scratch_start;

  /* zero block_count */
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_io_blockdev_mram_init(&bd, &state, base, 0U, false));

  /* base exactly at the upper bound of Code MRAM */
  const uintptr_t scratch_end = base + (uintptr_t)k_ra8_io_mram_scratch_size;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg,
                 ra8_io_blockdev_mram_init(&bd, &state, scratch_end, 1U, false));

  /* valid init -- needed for the bounds probes below */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_mram_init(&bd, &state, base, k_t_mram_blocks, false));

  uint8_t got[(size_t)k_ra8_io_block_size_bytes] = {};

  /* count > block_count */
  TEST_ASSERT_EQ(k_ra8_err_out_of_range,
                 ra8_io_blockdev_read(&bd, 0U, (uint32_t)k_t_mram_blocks + 1U, got));

  /* lba + count overflows */
  TEST_ASSERT_EQ(k_ra8_err_out_of_range,
                 ra8_io_blockdev_read(&bd, (uint32_t)k_t_mram_blocks - 1U, 2U, got));

  TEST_END("mram oob and init extended");
}

/* =============================================================================
 * mram -- write and erase paths (read-only, OOB, happy-path, chunk-error)
 * =============================================================================
 */

/**
 * @par MC/DC:
 * (no compound decisions under test -- each branch is a single-condition check;
 * the write-chunk-error and erase-chunk-error paths are exercised by leaving
 * MRCPS busy so ra8_flash_write_block times out, then MRCPS.ABUFEMP is armed
 * for full erase (0xFF fill) + program + read-back verification) @brief Verify mram write and erase behavior. @details Executes the mram write and erase scenario with bounded fixture state and asserts the contract-specific result. @pre Fixed-capacity fixture storage required by this operation is available. @pre Arguments follow the interface contract exercised by this helper. @post Documented outputs contain the exercised result when the operation succeeds. @post Mutations remain confined to documented outputs and file-local fixture state. @note File-local helper; no ownership escapes this focused test executable. @since 0.1.0 */
RA8_INTERNAL static void internal_test_mram_write_and_erase(void)
{
  TEST_BEGIN("mram write and erase");

  const uintptr_t base                                   = (uintptr_t)k_ra8_io_mram_scratch_start;
  uint8_t         src[(size_t)k_ra8_io_block_size_bytes] = {};
  uint8_t         got[(size_t)k_ra8_io_block_size_bytes] = {};
  for (uint32_t i = 0U; i < (uint32_t)k_ra8_io_block_size_bytes; ++i) {
    src[i] = (uint8_t)(((i * (uint32_t)k_bd_pattern_stride) ^ (uint32_t)k_bd_pattern_xor) &
                       (uint32_t)k_byte_mask);
  }

  /* Leave MRCPS busy so the first write times out on chunk 0. */
  /* HUM Ch 59.5.36 "MRCPS : Code MRAM Program Status Register" p 3577 */
  *ra8_mram_reg8((uint16_t)k_ra8_mram_off_mrcps) = (uint8_t)k_ra8_mrcps_mask_prgbsyc;

  ra8_io_blockdev_t            bd    = {};
  ra8_io_blockdev_mram_state_t state = {};
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_mram_init(&bd, &state, base, k_t_mram_blocks, false));

  /* Write chunk times out */
  TEST_ASSERT_EQ(k_ra8_err_hw_timeout, ra8_io_blockdev_write(&bd, 0U, 1U, src));

  /* Arm MRCPS (buffer empty, not busy, no errors) so Code-MRAM writes succeed. */
  /* HUM Ch 59.5.36 "MRCPS : Code MRAM Program Status Register" p 3577 */
  *ra8_mram_reg8((uint16_t)k_ra8_mram_off_mrcps) = (uint8_t)k_ra8_mrcps_mask_abufemp;

  /* Read-only device: write rejected before touching medium */
  ra8_io_blockdev_t            bd_ro    = {};
  ra8_io_blockdev_mram_state_t state_ro = {};
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_io_blockdev_mram_init(&bd_ro, &state_ro, base, k_t_mram_blocks, true));
  TEST_ASSERT_EQ(k_ra8_err_not_supported, ra8_io_blockdev_write(&bd_ro, 0U, 1U, src));

  /* OOB write rejected by bounds */
  TEST_ASSERT_EQ(k_ra8_err_out_of_range,
                 ra8_io_blockdev_write(&bd, 0U, (uint32_t)k_t_mram_blocks + 1U, src));

  /* Happy-path write + read-back verification */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_write(&bd, 0U, 1U, src));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_read(&bd, 0U, 1U, got));
  TEST_ASSERT(memcmp(got, src, sizeof(src)) == 0);

  /* Mark MRCPS busy to probe the erase-chunk-fails path. */
  /* HUM Ch 59.5.36 "MRCPS : Code MRAM Program Status Register" p 3577 */
  *ra8_mram_reg8((uint16_t)k_ra8_mram_off_mrcps) = (uint8_t)k_ra8_mrcps_mask_prgbsyc;

  /* Erase chunk times out */
  TEST_ASSERT_EQ(k_ra8_err_hw_timeout, ra8_io_blockdev_erase(&bd, 0U, 1U));

  /* Re-arm MRCPS for the remaining erase checks. */
  /* HUM Ch 59.5.36 "MRCPS : Code MRAM Program Status Register" p 3577 */
  *ra8_mram_reg8((uint16_t)k_ra8_mram_off_mrcps) = (uint8_t)k_ra8_mrcps_mask_abufemp;

  /* Read-only device: erase rejected */
  TEST_ASSERT_EQ(k_ra8_err_not_supported, ra8_io_blockdev_erase(&bd_ro, 0U, 1U));

  /* OOB erase rejected by bounds */
  TEST_ASSERT_EQ(k_ra8_err_out_of_range,
                 ra8_io_blockdev_erase(&bd, 0U, (uint32_t)k_t_mram_blocks + 1U));

  /* Happy-path erase: fills block 0 with 0xFF and reads back all-ones */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_erase(&bd, 0U, 1U));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_read(&bd, 0U, 1U, got));
  for (uint32_t i = 0U; i < (uint32_t)k_ra8_io_block_size_bytes; ++i) {
    TEST_ASSERT_EQ((uint32_t)k_ra8_io_erase_value_ones, got[i]);
  }

  TEST_END("mram write and erase");
}

/* =============================================================================
 * sdspi / sdhi -- bind + NULL guard (data path is ra8_emulator / HIL)
 * =============================================================================
 */

/**
 * @par MC/DC:
 * (no compound decisions under test -- each init rejects NULL and binds a valid
 * handle) @brief Verify sdspi sdhi bind behavior. @details Executes the sdspi sdhi bind scenario with bounded fixture state and asserts the contract-specific result. @pre Fixed-capacity fixture storage required by this operation is available. @pre Arguments follow the interface contract exercised by this helper. @post Documented outputs contain the exercised result when the operation succeeds. @post Mutations remain confined to documented outputs and file-local fixture state. @note File-local helper; no ownership escapes this focused test executable. @since 0.1.0 */
RA8_INTERNAL static void internal_test_sdspi_sdhi_bind(void)
{
  TEST_BEGIN("sdspi/sdhi bind");
  ra8_io_blockdev_t bd = {};
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_io_blockdev_sdspi_init(nullptr));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_sdspi_init(&bd));
  ra8_io_blockdev_t bd2 = {};
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_io_blockdev_sdhi_init(nullptr));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_io_blockdev_sdhi_init(&bd2));
  TEST_END("sdspi/sdhi bind");
}

int main(void)
{
  internal_test_sdram_backend();
  internal_test_xspi_geom();
  internal_test_xspi_rmw_roundtrip();
  internal_test_mram_fence();
  internal_test_mram_oob_and_init_ext();
  internal_test_mram_write_and_erase();
  internal_test_sdspi_sdhi_bind();
  return 0;
}
