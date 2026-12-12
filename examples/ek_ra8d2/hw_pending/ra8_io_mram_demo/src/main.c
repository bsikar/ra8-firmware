/**
 * @file examples/ek_ra8d2/hw_pending/ra8_io_mram_demo/src/main.c
 * @brief ra8_io fabric over a fenced upper Code-MRAM scratch window.
 *
 * @par Tag
 * [Ring 6 / APP] {World: S}
 *
 * @details
 * Proves the ra8_io fabric over a rewritable 16 KiB scratch window at the top
 * of the RA8D2's 1 MiB on-chip Code MRAM (``0x020F_C000..0x020F_FFFF``,
 * HUM Ch 59.1 "Address Map" p 3543) -- programmed through the direct Code-MRAM
 * path (``ra8_flash_write_block`` over the Secure ``MRCPC1`` gate,
 * HUM Ch 59.4.2 Figure 59.4 p 3548) with ``ra8_flash.c`` linked into
 * ``.sram_text`` so instruction fetches never touch MRAM while a 32-byte page
 * is committing. Same block-device vtable as the other ra8_io demos; only the
 * backend differs (``ra8_io_blockdev_mram`` instead of RAM/SD/OSPI).
 *
 * Unlike the write-once option-setting / OTP Extra-MRAM region
 * (``0x02E0_7600..0x02E1_79F0``), Code MRAM is infinitely rewritable and never
 * burns OTP fuses. Compile-time ``static_assert`` checks and a runtime guard
 * against the linker image bounds (``g_ra8_ls_etext`` and the ``.data`` load
 * image) verify that the scratch window lies strictly above the running
 * firmware, and ``ra8_flash_set_window`` enforces the same fence inside the
 * HAL driver.
 *
 * The demo exercises the backend directly through the ra8_io block-device layer:
 *   1. Verify the scratch window lies above the firmware image in Code MRAM,
 *      initialise the MRAM controller (``ra8_flash_init``), and install the
 *      HAL soft fence (``ra8_flash_set_window``).
 *   2. Bind ``ra8_io_blockdev_mram`` over the fenced 16 KiB window (32 blocks).
 *   3. Erase logical block 0, verify every byte reads back ``0xFF``, program
 *      pattern A, read back and byte-compare, then re-erase, verify ``0xFF``,
 *      program pattern B, and read back and byte-compare -- proving true
 *      rewritable Code-MRAM erase + program + read behaviour.
 *   4. Report on the SCI8 console through a ra8_io UART stream sink; ra8_log is
 *      routed into the same stream so any failing step is visible.
 *
 * A successful run prints
 * `ra8_io_mram_demo: 512-byte block erase/program/read on Code MRAM PASS`.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#include <stdint.h>
#include <string.h>

#include "fw_if_clock.h"
#include "ra8_attributes.h"
#include "ra8_board_ek_ra8d2.h"
#include "ra8_board_ek_ra8d2_clock_profile.h"
#include "ra8_board_ek_ra8d2_console_stream.h"
#include "ra8_boot_entry.h"
#include "ra8_cgc.h"
#include "ra8_check.h"
#include "ra8_err.h"
#include "ra8_flash.h"
#include "ra8_io.h"
#include "ra8_log.h"
#include "ra8_time.h"

/** @brief Linker-exported firmware image bounds in Code MRAM / SRAM. */
extern const uint8_t g_ra8_ls_etext[];
extern const uint8_t g_ra8_ls_sdata[];
extern const uint8_t g_ra8_ls_edata[];
extern const uint8_t g_ra8_ls_sidata[];

/** @enum demo_addr_t @brief Fenced Code-MRAM scratch window address constants. */
typedef enum : uintptr_t {
  k_demo_mram_window_bytes = 0x00004000UL, /**< 16 KiB scratch window (32 x 512 B). */
  k_demo_mram_base         = (k_ra8_flash_code_start + k_ra8_flash_code_size) -
                             k_demo_mram_window_bytes, /**< Top 16 KiB of Code MRAM (0x020FC000). */
} demo_addr_t;

/** @enum demo_const_t @brief Console + volume + MRAM knobs (no magic numbers). */
typedef enum : uint32_t {
  k_demo_uart_baud   = 115200U, /**< Console baud.                      */
  k_demo_disk_blocks = 32U,     /**< 16 KiB scratch (32 x 512 B).       */
  k_demo_test_lba    = 0U,      /**< Logical block under test.          */
  k_demo_block_count = 1U,      /**< Blocks erased/written/read.        */
  k_demo_payload     = 512U,    /**< One 512-byte block round-tripped.  */
  k_demo_seed_mul_a  = 5U,      /**< First pass pattern multiplier.     */
  k_demo_seed_add_a  = 3U,      /**< First pass pattern additive bias.  */
  k_demo_seed_mul_b  = 11U,     /**< Second pass pattern multiplier.    */
  k_demo_seed_add_b  = 0x5AU,   /**< Second pass pattern additive bias. */
  k_demo_mrcfreq_mhz = 250U,    /**< Code-MRAM advertised clock (MHz).  */
  k_demo_mrefreq_mhz = 125U,    /**< Extra-MRAM advertised clock (MHz). */
} demo_const_t;

static_assert(((uintptr_t)k_demo_mram_base >= (uintptr_t)k_ra8_io_mram_scratch_start),
              "scratch window must lie inside the fenced upper Code-MRAM region");
static_assert((((uintptr_t)k_demo_mram_base + (uintptr_t)k_demo_mram_window_bytes) <=
               ((uintptr_t)k_ra8_flash_code_start + (uintptr_t)k_ra8_flash_code_size)),
              "scratch window must not exceed 1 MiB Code MRAM");
static_assert((((uintptr_t)k_demo_mram_base % (uintptr_t)k_ra8_mram_block_size_bytes) == 0U),
              "scratch window base must be 32-byte MRAM page aligned");
static_assert((((uintptr_t)k_demo_disk_blocks * (uintptr_t)k_demo_payload) ==
               (uintptr_t)k_demo_mram_window_bytes),
              "disk block count must match scratch window size");

/** @brief Block-device handle + its MRAM backend state. */
static ra8_io_blockdev_t            s_bd;
static ra8_io_blockdev_mram_state_t s_mstate;
/** @brief Console output stream; the board owns the sink behind it. */
static ra8_io_stream_t s_uart;

/** @brief Module log tag. */
static const char* const s_tag = "ra8_io_mram_demo";

/**
 * @brief Print a NUL-terminated string on the demo's UART stream.
 *
 * @details Thin wrapper over ::ra8_io_stream_puts bound to ::s_uart.
 *
 * @param[in] msg NUL-terminated ASCII string (CR/LF supplied by the caller).
 *
 * @return None.
 *
 * @pre ::s_uart was bound by ::ra8_board_console_stream.
 * @pre @p msg is non-NULL and NUL-terminated.
 * @post The bytes of @p msg are queued on the UART stream.
 * @post No other state changes.
 *
 * @note Blocking polled TX; not interrupt-safe.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_demo_print(const char* msg)
{
  (void)ra8_io_stream_puts(&s_uart, msg);
}

/**
 * @brief Bring up CGC + SysTick + the board console; halt forever on failure.
 *
 * @details Initialises clocks, reads the CPU rate, starts the time base, and
 *          hands the console over to the BSP -- which owns the channel, the
 *          PD02 / PD03 routing and the live-PCLKA bit-rate solve -- then binds
 *          it as an ra8_io stream.
 *
 * @return None.
 *
 * @pre SystemInit configured VTOR / FPU / priority grouping.
 * @pre Runs single-threaded during early boot.
 * @post On success the console is open at ::k_demo_uart_baud, bound into
 *       ::s_uart, and the time base runs.
 * @post On any failure the function never returns (infinite halt loop).
 *
 * @note Not thread-safe; boot-context only.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_demo_setup_or_halt(void)
{
  const ra8_board_bringup_cfg_t bringup_cfg = {
    .console_baud = (uint32_t)k_demo_uart_baud,
  };
  ra8_board_bringup_out_t bringup_out = {};
  if ((ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) ||
      (ra8_board_console_stream(&s_uart) != k_ra8_ok)) {
    while (true) {
    }
  }
}

/**
 * @brief Verify that the Code-MRAM scratch window sits strictly above the firmware image.
 *
 * @details Compares ::k_demo_mram_base against both ``g_ra8_ls_etext`` and the
 *          end of ``.data``'s load image in Code MRAM so an oversized build can
 *          never erase or overwrite its own instructions or initialisers.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok             Scratch base lies strictly above the loaded image.
 * @retval k_ra8_err_out_of_range Loaded image reaches or overlaps ::k_demo_mram_base.
 *
 * @pre Linker symbols ``g_ra8_ls_etext``, ``g_ra8_ls_sdata``, ``g_ra8_ls_edata``,
 *      and ``g_ra8_ls_sidata`` are provided by the board linker script.
 * @pre ::k_demo_mram_base lies inside the 1 MiB Code-MRAM array.
 * @post No hardware or driver state is mutated.
 * @post Returning ::k_ra8_ok guarantees no firmware byte sits at or above ::k_demo_mram_base.
 *
 * @note Pure address check; thread-safe.
 * @since 0.1.0
 */
RA8_INTERNAL static ra8_err_t internal_demo_verify_scratch_fence(void)
{
  const uintptr_t etext_addr = (uintptr_t)g_ra8_ls_etext;
  const uintptr_t sdata_addr = (uintptr_t)g_ra8_ls_sdata;
  const uintptr_t edata_addr = (uintptr_t)g_ra8_ls_edata;
  if (edata_addr < sdata_addr) {
    return k_ra8_err_invalid_state;
  }
  const uintptr_t idata_end = (uintptr_t)g_ra8_ls_sidata + (edata_addr - sdata_addr);
  const uintptr_t image_end = (idata_end > etext_addr) ? idata_end : etext_addr;
  if ((uintptr_t)k_demo_mram_base < image_end) {
    return k_ra8_err_out_of_range;
  }
  return k_ra8_ok;
}

/**
 * @brief Bring up the MRAM controller and bind the Code-MRAM block device.
 *
 * @details Checks the runtime image fence, initialises the MRAM controller
 *          (``ra8_flash_init``), fences the HAL driver to the 16 KiB scratch
 *          window (``ra8_flash_set_window``), and binds an erase-before-write
 *          block device over ``0x020F_C000..0x020F_FFFF``.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok The MRAM block device ::s_bd is ready.
 * @retval (other) The first failing bring-up step's error code.
 *
 * @pre ::internal_demo_setup_or_halt has run (clocks + console up).
 * @pre ``ra8_flash.c`` is linked into ``.sram_text``.
 * @post On success ::s_bd reads/writes/erases the fenced Code-MRAM scratch window.
 * @post On any non-ok return ::s_bd is left unbound.
 *
 * @note Not thread-safe; single-caller boot context.
 * @since 0.1.0
 */
RA8_INTERNAL static ra8_err_t internal_demo_open(void)
{
  RA8_RETURN_ON_ERROR(internal_demo_verify_scratch_fence(), s_tag, "scratch fence");
  const ra8_flash_cfg_t fcfg = {.mrcfreq_mhz        = (uint16_t)k_demo_mrcfreq_mhz,
                                .mrefreq_mhz        = (uint8_t)k_demo_mrefreq_mhz,
                                .prefetch_en        = true,
                                .ecc_encoder_enable = true,
                                .ecc_decoder_enable = true};
  RA8_RETURN_ON_ERROR(ra8_flash_init(&fcfg), s_tag, "flash init");
  RA8_RETURN_ON_ERROR(
    ra8_flash_set_window((uintptr_t)k_demo_mram_base,
                         (uintptr_t)k_demo_mram_base + (uintptr_t)k_demo_mram_window_bytes),
    s_tag,
    "flash window");
  RA8_RETURN_ON_ERROR(ra8_io_blockdev_mram_init(&s_bd,
                                                &s_mstate,
                                                (uintptr_t)k_demo_mram_base,
                                                (uint32_t)k_demo_disk_blocks,
                                                false),
                      s_tag,
                      "mram blockdev init");
  return k_ra8_ok;
}

/**
 * @brief Run one erase -> verify-0xFF -> program -> read-verify pass on block 0.
 *
 * @details Drives the ra8_io block-device layer through a full erase, blank
 *          verification, program, and byte-exact read-back comparison using the
 *          caller-selected pattern parameters.
 *
 * @param[in] seed_mul Multiplicative seed for the deterministic payload.
 * @param[in] seed_add Additive bias for the deterministic payload.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                    The block erased to 0xFF and round-tripped intact.
 * @retval k_ra8_err_checksum_mismatch Blank check or read-back differed from expected bytes.
 * @retval (other)                    The first failing block-device call's code.
 *
 * @pre ::internal_demo_open returned k_ra8_ok; ::s_bd is bound.
 * @pre ::k_demo_test_lba + ::k_demo_block_count is within the window.
 * @post On success block ::k_demo_test_lba holds the verified pattern.
 * @post No resource is leaked on any return path.
 *
 * @note Not thread-safe; single-caller boot context.
 * @since 0.1.0
 */
RA8_INTERNAL static ra8_err_t internal_demo_pass(uint32_t seed_mul, uint32_t seed_add)
{
  RA8_RETURN_ON_ERROR(
    ra8_io_blockdev_erase(&s_bd, (uint32_t)k_demo_test_lba, (uint32_t)k_demo_block_count),
    s_tag,
    "erase");
  uint8_t got[(size_t)k_demo_payload] = {};
  RA8_RETURN_ON_ERROR(
    ra8_io_blockdev_read(&s_bd, (uint32_t)k_demo_test_lba, (uint32_t)k_demo_block_count, got),
    s_tag,
    "read erased");
  for (uint32_t i = 0U; i < (uint32_t)k_demo_payload; ++i) {
    if (got[i] != (uint8_t)k_ra8_io_erase_value_ones) {
      return k_ra8_err_checksum_mismatch;
    }
  }
  uint8_t data[(size_t)k_demo_payload] = {};
  for (uint32_t i = 0U; i < (uint32_t)k_demo_payload; ++i) {
    data[i] = (uint8_t)((i * seed_mul) + seed_add);
  }
  RA8_RETURN_ON_ERROR(
    ra8_io_blockdev_write(&s_bd, (uint32_t)k_demo_test_lba, (uint32_t)k_demo_block_count, data),
    s_tag,
    "write");
  RA8_RETURN_ON_ERROR(
    ra8_io_blockdev_read(&s_bd, (uint32_t)k_demo_test_lba, (uint32_t)k_demo_block_count, got),
    s_tag,
    "read");
  if (memcmp(got, data, sizeof(data)) != 0) {
    return k_ra8_err_checksum_mismatch;
  }
  return k_ra8_ok;
}

/**
 * @brief Run two distinct erase/program/read cycles to prove rewritable Code MRAM.
 *
 * @details Executes ::internal_demo_pass twice with distinct payloads on the
 *          same logical block so the test proves both 1->0 and 0->1 bit
 *          transitions (impossible on write-once OTP Extra MRAM).
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                    Both passes round-tripped intact.
 * @retval k_ra8_err_checksum_mismatch A blank check or read-back comparison failed.
 * @retval (other)                    The first failing block-device call's code.
 *
 * @pre ::internal_demo_open returned k_ra8_ok; ::s_bd is bound.
 * @pre ::k_demo_test_lba + ::k_demo_block_count is within the window.
 * @post On success block ::k_demo_test_lba holds the second verified pattern.
 * @post No resource is leaked on any return path.
 *
 * @note Not thread-safe; single-caller boot context.
 * @since 0.1.0
 */
RA8_INTERNAL static ra8_err_t internal_demo_roundtrip(void)
{
  RA8_RETURN_ON_ERROR(internal_demo_pass((uint32_t)k_demo_seed_mul_a, (uint32_t)k_demo_seed_add_a),
                      s_tag,
                      "pass A");
  RA8_RETURN_ON_ERROR(internal_demo_pass((uint32_t)k_demo_seed_mul_b, (uint32_t)k_demo_seed_add_b),
                      s_tag,
                      "pass B");
  return k_ra8_ok;
}

/**
 * @brief Firmware entry point.
 *
 * @details Initialises logging + console, brings up the fenced Code-MRAM volume,
 *          runs the two-pass erase/program/read round-trip, and prints a single
 *          PASS/FAIL verdict.
 *
 * @pre SystemInit configured VTOR / FPU / priority grouping.
 * @pre ``ra8_flash.c`` is linked into ``.sram_text`` for Code-MRAM writes.
 * @post Exactly one PASS or FAIL verdict line has been queued on SCI8.
 * @post Control parks in an infinite loop; the function never returns.
 *
 * @note Single-threaded; runs to the park loop on the main stack.
 * @since 0.1.0
 */
void main(void)
{
  ra8_log_init();
  internal_demo_setup_or_halt();
  (void)ra8_io_log_attach(&s_uart); /* route ra8_log into the console stream too */
  internal_demo_print("ra8_io_mram_demo: boot\r\n");

  ra8_err_t e = internal_demo_open();
  if (e == k_ra8_ok) {
    e = internal_demo_roundtrip();
  }
  if (e == k_ra8_ok) {
    internal_demo_print(
      "ra8_io_mram_demo: 512-byte block erase/program/read on Code MRAM PASS\r\n");
  } else {
    internal_demo_print("ra8_io_mram_demo: FAIL\r\n");
  }
  (void)ra8_board_uart_console_flush();
  while (true) {
  }
}
