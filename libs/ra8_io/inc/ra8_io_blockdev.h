/**
 * @file ra8_io_blockdev.h
 * @brief ra8_io block-device fabric -- one LBA vtable across every storage medium.
 * @ingroup grp_io
 *
 * @par Tag
 * [Ring 4 / PAL] {World: NS}
 *
 * @details
 * A block device exposes fixed-size logical blocks (sectors) addressed by a
 * Logical Block Address (LBA). This header defines the single block-device
 * interface every storage backend implements -- SD-over-SPI, native SDHI,
 * OSPI NOR flash, MRAM, an SDRAM ramdisk, a hosted USB mass-storage device,
 * and a pure-RAM scratch device -- so the layers above (filesystem, cache,
 * VFS) never name a peripheral.
 *
 * The interface generalises the `ra8_fs_backend_t` seam the FAT filesystem
 * already runs on: it keeps the same 512-byte logical block but adds an
 * explicit capability query (erase granularity, program size, erase value,
 * read-only, must-erase-before-write) so the filesystem and the write-back
 * cache can do correct read-modify-write on flash media. `ra8_io_blockdev_as_fs_backend()`
 * bridges any backend back to an `ra8_fs_backend_t`, so existing `ra8_fs` mounts
 * unchanged on top of any medium.
 *
 * ## Backend model
 *
 * The handle (::ra8_io_blockdev_t) is caller-allocated -- declare one per device
 * and bind a backend into it with that backend's `_init()` helper (see
 * `ra8_io_blockdev_ram.h` and friends). No dynamic allocation occurs; backends
 * keep their state in caller-provided storage. Multiple devices coexist because
 * each owns its own handle and context.
 *
 * @code
 * static uint8_t s_disk[64U * 512U];
 * static ra8_io_blockdev_ram_state_t s_state;
 * ra8_io_blockdev_t bd = {};
 * (void)ra8_io_blockdev_ram_init(&bd, &s_state, s_disk, 64U);
 *
 * ra8_fs_backend_t be = {};
 * (void)ra8_io_blockdev_as_fs_backend(&bd, &be);   // FAT now runs on the ramdisk
 * @endcode
 *
 * ## Boundary with ra8_vsource
 *
 * This block device is the read/write/erase storage seam at [Ring 4 / PAL]. It
 * is deliberately distinct from `ra8_vsource` (`ra8_vsource.h`, [Ring 2 / Core]),
 * the read-only byte-offset view that feeds the page cache. The split is
 * intentional, not drift: a Ring-2 source must not depend on this Ring-4 fabric,
 * since that would invert ring ordering (see `docs/RING_AND_WORLD.md`). The
 * sanctioned bridge is the Ring-4 adapter `ra8_io_blockdev_vsource.h`, which
 * exposes a bound block device as a `ra8_vsource_read_fn` so it can be wired into
 * the page cache via `ra8_vsource_add_paged`.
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

#include "fw_if_fs_types.h"
#include "ra8_err.h"
#include "ra8_fs.h"

/* =============================================================================
 * Constants
 * =============================================================================
 */

/**
 * @enum ra8_io_block_size_t
 * @brief Logical block size of the fabric.
 *
 * @details
 * The fabric, like `ra8_fs`, addresses storage in 512-byte logical blocks. A
 * backend whose medium has a different native sector or page size adapts to
 * this logical size internally (e.g. NOR flash buffers a program/erase unit).
 *
 * @since 0.1.0
 */

/* =============================================================================
 * Public API
 * =============================================================================
 */

/**
 * @brief Read `count` logical blocks starting at `lba` into `buf`.
 *
 * @details
 * Forwards to the bound backend's read primitive. `buf` must hold at least
 * `count * k_ra8_io_block_size_bytes` bytes. Reading past the device capacity is
 * rejected by the backend, not silently truncated.
 *
 * @param[in]  bd    Bound block-device handle.
 * @param[in]  lba   First logical block address to read.
 * @param[in]  count Number of consecutive blocks to read.
 * @param[out] buf   Destination buffer (>= `count * 512` bytes).
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                  Blocks read into `buf`.
 * @retval k_ra8_err_null_ptr        `bd` or `buf` was NULL.
 * @retval k_ra8_err_not_initialized No backend is bound to `bd`.
 * @retval k_ra8_err_out_of_range    `lba + count` exceeds the device capacity.
 * @retval k_ra8_err_invalid_arg     Backend rejected the request.
 *
 * @pre A backend has been bound into `bd`.
 * @pre `buf` is writable for `count * 512` bytes.
 * @post On success `buf[0 .. count*512)` mirrors the device contents.
 * @post On any non-ok return `buf` is left unchanged by the fabric.
 *
 * @note Not thread-safe with respect to the same device.
 *
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t
ra8_io_blockdev_read(const ra8_io_blockdev_t* bd, uint32_t lba, uint32_t count, uint8_t* buf);

/**
 * @brief Write `count` logical blocks from `buf` starting at `lba`.
 *
 * @details
 * Forwards to the bound backend's write primitive. On media that require an
 * erase before programming the backend performs the necessary read-modify-write
 * or erase internally; callers that want erase-aligned efficiency should use
 * ::ra8_io_blockdev_erase plus aligned writes.
 *
 * @param[in] bd    Bound block-device handle.
 * @param[in] lba   First logical block address to write.
 * @param[in] count Number of consecutive blocks to write.
 * @param[in] buf   Source buffer (>= `count * 512` bytes).
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                  Blocks written.
 * @retval k_ra8_err_null_ptr        `bd` or `buf` was NULL.
 * @retval k_ra8_err_not_initialized No backend is bound to `bd`.
 * @retval k_ra8_err_out_of_range    `lba + count` exceeds the device capacity.
 * @retval k_ra8_err_not_supported   The device is read-only.
 *
 * @pre A backend has been bound into `bd`.
 * @pre `buf` is readable for `count * 512` bytes.
 * @post On success the device blocks `[lba, lba+count)` equal `buf`.
 * @post On any non-ok return the device is left unchanged by the fabric.
 *
 * @note Not thread-safe with respect to the same device.
 *
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_io_blockdev_write(const ra8_io_blockdev_t* bd,
                                              uint32_t                 lba,
                                              uint32_t                 count,
                                              const uint8_t*           buf);

/**
 * @brief Erase `count` blocks starting at `lba` to the medium's erase value.
 *
 * @details
 * After a successful erase the range reads back as `caps.erase_value` (zero for
 * RAM media, all-ones for NOR/MRAM). Backends whose medium has no erase concept
 * may omit the operation, in which case this returns ::k_ra8_err_not_supported.
 *
 * @param[in] bd    Bound block-device handle.
 * @param[in] lba   First logical block address to erase.
 * @param[in] count Number of consecutive blocks to erase.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                  Range erased.
 * @retval k_ra8_err_null_ptr        `bd` was NULL.
 * @retval k_ra8_err_not_initialized No backend is bound to `bd`.
 * @retval k_ra8_err_not_supported   The backend has no erase primitive.
 * @retval k_ra8_err_out_of_range    `lba + count` exceeds the device capacity.
 *
 * @pre A backend has been bound into `bd`.
 * @pre `count` is non-zero for any observable effect.
 * @post On success the range reads back as `caps.erase_value`.
 * @post On any non-ok return the device is left unchanged by the fabric.
 *
 * @note Not thread-safe with respect to the same device.
 *
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t
ra8_io_blockdev_erase(const ra8_io_blockdev_t* bd, uint32_t lba, uint32_t count);

/**
 * @brief Report the bound backend's medium capabilities.
 *
 * @param[in]  bd  Bound block-device handle.
 * @param[out] out Capabilities snapshot.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                  `*out` populated.
 * @retval k_ra8_err_null_ptr        `bd` or `out` was NULL.
 * @retval k_ra8_err_not_initialized No backend is bound to `bd`.
 *
 * @pre A backend has been bound into `bd`.
 * @pre `out` is writable.
 * @post On success `*out` describes the bound medium.
 * @post No device or handle state is mutated.
 *
 * @note Thread-safe (pure read of immutable backend state).
 *
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_io_blockdev_get_caps(const ra8_io_blockdev_t* bd,
                                                 ra8_io_blockdev_caps_t*  out);

/**
 * @brief Flush any backend write buffering to the medium.
 *
 * @details
 * For buffered backends (e.g. a NOR write-coalescing shim) this commits pending
 * data. Backends with no buffering treat it as a successful no-op.
 *
 * @param[in] bd Bound block-device handle.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                  Pending writes committed (or none pending).
 * @retval k_ra8_err_null_ptr        `bd` was NULL.
 * @retval k_ra8_err_not_initialized No backend is bound to `bd`.
 *
 * @pre A backend has been bound into `bd`.
 * @pre The device is idle (no concurrent access).
 * @post On success the medium reflects every prior successful write.
 * @post No handle state is mutated.
 *
 * @note Not thread-safe with respect to the same device.
 *
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_io_blockdev_sync(const ra8_io_blockdev_t* bd);

/**
 * @brief Expose a bound block device as an `ra8_fs_backend_t` for `ra8_fs`.
 *
 * @details
 * Fills `out` with trampolines that forward `ra8_fs`'s `read_block` /
 * `write_block` / `get_capacity` / `erase_blocks` calls into this fabric, with
 * `out->ctx` pointing at `bd`. The erase trampoline advertises itself to the
 * formatter only when the medium erases to zero (`ra8_fs` requires erased ranges
 * to read back as `0x00`); on all-ones flash it returns ::k_ra8_err_not_supported
 * so the formatter falls back to writing zeros. After this call any existing
 * `ra8_fs` API (`ra8_fs_mount`, `ra8_fs_format`, ...) works on the bound medium.
 *
 * @param[in]  bd  Bound block-device handle (must out-live the filesystem use).
 * @param[out] out `ra8_fs_backend_t` to populate.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                  `*out` wired to `bd`.
 * @retval k_ra8_err_null_ptr        `bd` or `out` was NULL.
 * @retval k_ra8_err_not_initialized No backend is bound to `bd`.
 *
 * @pre A backend has been bound into `bd`.
 * @pre `out` is writable and out-lives every filesystem call.
 * @post On success `out`'s callbacks and `ctx` reference `bd`.
 * @post No device or handle state is mutated.
 *
 * @note `bd` must remain valid for the entire lifetime of the resulting mount.
 *
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_io_blockdev_as_fs_backend(const ra8_io_blockdev_t* bd,
                                                      ra8_fs_backend_t*        out);

#ifdef __cplusplus
}
#endif
