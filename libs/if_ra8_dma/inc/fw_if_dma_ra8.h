/**
 * @file fw_if_dma_ra8.h
 * @brief RA8 DMAC0 chip adapter for the neutral `fw_if_dma` port.
 * @ingroup grp_fw_dma
 *
 * @par Tag
 * [Ring 3 / HAL] {World: S}
 *
 * @details
 * Fills the two `fw_dma_iface_t` ops over `ra8_hal`'s DMAC0 channel driver
 * (`ra8_dmac_start_block`, `ra8_dmac_software_trigger`, `ra8_dmac_wait_idle`,
 * `ra8_dmac_stop`).
 *
 * @par What "chan" means here
 * In this chip adapter, the `uint8_t chan` parameter is the chip DMAC0
 * channel number `0..7`. Dense zero-based board numbering and ELC trigger
 * wiring are the board layer's responsibility; a board binding wraps this chip
 * adapter and maps board channel indices onto chip channels.
 *
 * @par Blocking transfer and chunking
 * Each `fw_dma_transfer` call enforces that `len` is a whole multiple of the
 * channel's configured unit width (1, 2, or 4 bytes) and that both `src` and
 * `dst` are aligned to that width. Because DMAC0's block-mode DMCRA field
 * encodes up to 1023 units per block, larger transfers are split into bounded
 * blocks of at most 1023 units, triggering and waiting for idle on each block
 * and releasing the channel's MSTP reference via `ra8_dmac_stop` on every exit
 * path.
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

#include "fw_if_dma.h"
#include "ra8_err.h"

/**
 * @enum fw_dma_ra8_limits_t
 * @brief DMAC0 channel geometry and transfer limits.
 */
typedef enum : uint32_t {
  k_fw_dma_ra8_channel_count   = 8U,       /**< DMAC0 channels 0..7.         */
  k_fw_dma_ra8_max_block_units = 1023U,    /**< Max 10-bit DMCRA block size. */
  k_fw_dma_ra8_poll_limit      = 200000U,  /**< Bounded DMSTS.ACT poll cap.  */
} fw_dma_ra8_limits_t;

/**
 * @brief The ops struct this adapter fills.
 *
 * @details
 * Static storage with no context: the RA8 DMAC0 controller is a chip
 * singleton, so ::fw_dma_bind is called with a NULL `ctx` and the ops ignore
 * it.
 *
 * @return Borrowed ops struct, never NULL.
 * @since 0.1.0
 */
const fw_dma_iface_t* fw_dma_ra8_iface(void);

/**
 * @brief Bind a handle to this chip adapter.
 *
 * @details
 * Convenience over `fw_dma_bind(dma, fw_dma_ra8_iface(), nullptr)`.
 *
 * @param[out] dma Caller-owned handle, contents ignored on entry.
 * @return As ::fw_dma_bind.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_dma_ra8_bind(fw_dma_t* dma);

/**
 * @brief Clear this adapter's remembered configuration for one DMAC0 channel.
 *
 * @param[in] chan DMAC0 channel index `0..7`.
 * @return ::k_ra8_ok, ::k_ra8_err_not_found when @p chan >= 8, or
 *         ::k_ra8_err_invalid_state when @p chan was not configured.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_dma_ra8_reset(uint8_t chan);

#ifdef __cplusplus
}
#endif
