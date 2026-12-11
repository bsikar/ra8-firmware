/**
 * @file ra8_io_blockdev_mram.h
 * @brief ra8_io block-device backend over a fenced upper Code-MRAM scratch region.
 * @ingroup grp_io
 *
 * @par Tag
 * [Ring 4 / PAL] {World: NS}
 *
 * @details
 * The MRAM backend exposes a hard-fenced window inside the upper 512 KiB of the
 * RA8D2 on-chip Code-MRAM array as an array of 512-byte logical blocks on top
 * of the ::ra8_io_blockdev_iface fabric. It wraps the `ra8_flash` HAL driver:
 * reads `memcpy` directly from the memory-mapped Code-MRAM array, writes route
 * through `ra8_flash_write_block` (chunked into 32-byte MRAM program units over
 * the Secure `MRCPC1` gate with interrupts masked and payload staged in SRAM,
 * HUM Ch 59.4.2 Figure 59.4 p 3548), and erases program sixteen 32-byte pages
 * of `0xFF` per 512-byte logical block.
 *
 * The lower 512 KiB of Code MRAM (`0x0200_0000..0x0207_FFFF`) holds the running
 * firmware's `.vectors`, `.text`, and `.rodata`, and the Extra-MRAM region
 * (`0x02E0_7600..0x02E1_79F0`) is write-once option-setting / OTP memory with
 * no erase operation. ::ra8_io_blockdev_mram_init therefore refuses any window
 * outside the upper Code-MRAM scratch region
 * (`[k_ra8_io_mram_scratch_start, k_ra8_io_mram_scratch_start + k_ra8_io_mram_scratch_size)`).
 * The fence is enforced at bind time and the per-call bounds check keeps every
 * access inside the bound window, so no operation can touch lower Code MRAM or
 * write-once OTP fuses.
 *
 * Callers running out of Code MRAM must link `ra8_flash.c` into `.sram_text`
 * (via `SRAM_TEXT ra8_flash.c` in `ra8_add_app()`) so no instruction fetch
 * hits Code MRAM while a 32-byte page program is committing.
 *
 * MRAM erases to all-ones (`0xFF`) and requires an erase before a program can
 * change a bit from 0 to 1, so the reported capabilities advertise
 * `must_erase_before_write = true` and `erase_value = 0xFF`.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stdint.h>

#include "ra8_err.h"
#include "ra8_io_blockdev.h"

/**
 * @enum ra8_io_blockdev_mram_fence_t
 * @brief Fenced upper Code-MRAM scratch region bounds accepted by ::ra8_io_blockdev_mram_init.
 *
 * @details
 * The lower 512 KiB of the 1 MiB Code-MRAM array (`0x0200_0000..0x0207_FFFF`)
 * is reserved for the running firmware's `.vectors`, `.text`, and `.rodata`.
 * ::ra8_io_blockdev_mram_init accepts only windows wholly inside the upper
 * 512 KiB rewritable Code-MRAM scratch region (`0x0208_0000..0x020F_FFFF`,
 * HUM Ch 59.1 "Address Map" p 3543).
 *
 * @invariant `k_ra8_io_mram_scratch_start` is 32-byte aligned inside Code MRAM.
 * @invariant `k_ra8_io_mram_scratch_start + k_ra8_io_mram_scratch_size` equals
 *            the top of the 1 MiB Code-MRAM array (`0x0210_0000`).
 * @since 0.1.0
 */
typedef enum : uintptr_t {
  k_ra8_io_mram_scratch_start = 0x02080000UL, /**< First legal scratch address (upper 512 KiB). */
  k_ra8_io_mram_scratch_size  = 0x00080000UL, /**< 512 KiB upper Code-MRAM scratch span.        */
} ra8_io_blockdev_mram_fence_t;

/**
 * @struct ra8_io_blockdev_mram_state_t
 * @brief Caller-owned private state for an MRAM block device.
 *
 * @details
 * Zero-initialise (`= {}`) and pass to ::ra8_io_blockdev_mram_init, which
 * validates the window, fills this state, and binds it into a
 * ::ra8_io_blockdev_t. Treat the fields as private. This state must out-live
 * every call made through the device.
 *
 * @invariant `base` is aligned to the MRAM erase-block size and lies inside the
 *            fenced upper Code-MRAM scratch region.
 * @invariant `block_count * k_ra8_io_block_size_bytes` is a multiple of the MRAM
 *            erase-block size and fits within the upper Code-MRAM scratch region.
 *
 * @since 0.1.0
 */
typedef struct {
  uintptr_t base;        /**< First MRAM byte address of the window (private).  */
  uint32_t  block_count; /**< Number of 512-byte logical blocks (private).      */
  bool      read_only;   /**< true => writes and erases are rejected (private). */
} ra8_io_blockdev_mram_state_t;

/**
 * @brief Bind a hard-fenced Code-MRAM block-device backend into a caller handle.
 *
 * @details
 * Validates the requested window aggressively, records it in `state`, marks it
 * read-only per `read_only`, and points `bd` at the MRAM vtable with `state` as
 * its context. No allocation occurs; the caller owns both `bd` and `state`.
 *
 * The window `[base_addr, base_addr + block_count * 512)` must be erase-block
 * aligned, an integral number of erase blocks, and wholly inside the fenced
 * upper Code-MRAM scratch region (`0x0208_0000..0x020F_FFFF`). Any violation
 * (including lower Code MRAM or write-once Extra-MRAM OTP addresses) leaves
 * `bd` and `state` untouched and returns ::k_ra8_err_invalid_arg.
 *
 * @param[out] bd          Handle to bind (zero-initialised by the caller).
 * @param[out] state       Caller-owned backend state to populate.
 * @param[in]  base_addr   First MRAM byte address of the window (erase aligned).
 * @param[in]  block_count Number of 512-byte logical blocks (>= 1).
 * @param[in]  read_only   true to reject writes and erases on this device.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok              Backend bound; `bd` is usable.
 * @retval k_ra8_err_null_ptr    `bd` or `state` was NULL.
 * @retval k_ra8_err_invalid_arg `block_count` was zero, the window was
 *                              misaligned, not a whole number of erase blocks,
 *                              or outside the fenced upper Code-MRAM scratch
 *                              region.
 *
 * @pre `bd` and `state` out-live every call made through the device.
 * @pre `ra8_flash_init` (or `ra8_flash_open`) has been called before any write,
 *      and `ra8_flash.c` is linked into `.sram_text` on target.
 * @post On success `bd` dispatches to the MRAM backend over the fenced window.
 * @post On any non-ok return `bd` and `state` are left unbound/untouched.
 *
 * @note Not thread-safe with respect to the same device.
 * @warning The bound window is the ONLY range this device can ever touch; the
 *          caller must also verify its firmware image ends below `base_addr`.
 *
 * @see ra8_io_blockdev_ram_init
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_io_blockdev_mram_init(ra8_io_blockdev_t*            bd,
                                                  ra8_io_blockdev_mram_state_t* state,
                                                  uintptr_t                     base_addr,
                                                  uint32_t                      block_count,
                                                  bool                          read_only);

#ifdef __cplusplus
}
#endif
