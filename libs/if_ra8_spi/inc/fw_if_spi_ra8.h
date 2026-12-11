/**
 * @file fw_if_spi_ra8.h
 * @brief RA8 SPI_B chip adapter for the neutral `fw_if_spi` port.
 * @ingroup grp_fw_spi
 *
 * @par Tag
 * [Ring 3 / HAL] {World: NS}
 *
 * @details
 * Fills the three `fw_spi_iface_t` ops over `ra8_hal`'s SPI_B controller
 * driver (`ra8_spi_init`, `ra8_spi_deinit`, `ra8_spi_write`,
 * `ra8_spi_write_read`) using 8-bit MSB-first frames, reading PCLKA from
 * `ra8_cgc_get_clock_hz(k_ra8_clock_id_pclka, ...)`.
 *
 * @par What "dev" means here
 * In this chip adapter, the `uint8_t dev` parameter is the chip SPI_B
 * channel number `0..1` (`SPI0`, `SPI1`). Dense zero-based board numbering,
 * PFS pin routing, and Chip Select (CS) GPIO assertion are board policy; a
 * board binding wraps this chip adapter to drive CS around transfers and map
 * board device indices onto chip channels.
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

#include "fw_if_spi.h"
#include "ra8_err.h"

/**
 * @enum fw_spi_ra8_limits_t
 * @brief SPI_B channel geometry supported by this chip adapter.
 */
typedef enum : uint8_t {
  k_fw_spi_ra8_channel_count = 2U, /**< SPI0 and SPI1 on RA8D2. */
} fw_spi_ra8_limits_t;

/**
 * @brief The ops struct this adapter fills.
 *
 * @details
 * Static storage with no context: the RA8 SPI_B channels are chip singletons,
 * so ::fw_spi_bind is called with a NULL `ctx` and the ops ignore it.
 *
 * @return Borrowed ops struct, never NULL.
 * @since 0.1.0
 */
const fw_spi_iface_t* fw_spi_ra8_iface(void);

/**
 * @brief Bind a handle to this chip adapter.
 *
 * @details
 * Convenience over `fw_spi_bind(dev, fw_spi_ra8_iface(), nullptr)`.
 *
 * @param[out] dev Caller-owned handle, contents ignored on entry.
 * @return As ::fw_spi_bind.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_spi_ra8_bind(fw_spi_t* dev);

/**
 * @brief Tear down a previously configured SPI_B channel.
 *
 * @param[in] channel SPI_B channel index `0..1`.
 * @return ::k_ra8_ok, ::k_ra8_err_not_found when @p channel >= 2,
 *         ::k_ra8_err_invalid_state when not open, or whatever
 *         `ra8_spi_deinit` reported.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_spi_ra8_close(uint8_t channel);

#ifdef __cplusplus
}
#endif
