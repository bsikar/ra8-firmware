/**
 * @file fw_if_i2c_ra8.h
 * @brief RA8 IIC (RIIC) chip adapter for the neutral `fw_if_i2c` port.
 * @ingroup grp_fw_i2c
 *
 * @par Tag
 * [Ring 3 / HAL] {World: NS}
 *
 * @details
 * Fills the three `fw_i2c_iface_t` ops over `ra8_hal`'s RIIC controller driver
 * (`ra8_i2c_init`, `ra8_i2c_deinit`, `ra8_i2c_write`, `ra8_i2c_read`), reading
 * PCLKB from `ra8_cgc_get_clock_hz(k_ra8_clock_id_pclkb, ...)`.
 *
 * @par What "bus" means here
 * In this chip adapter, the `uint8_t bus` parameter is the chip IIC channel
 * number `0..2` (`IIC0`, `IIC1`, `IIC2`). Dense zero-based board numbering and
 * PFS pin routing are the board layer's responsibility; a board binding wraps
 * this chip adapter and maps board bus indices onto chip channels.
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

#include "fw_if_i2c.h"
#include "ra8_err.h"

/**
 * @enum fw_i2c_ra8_limits_t
 * @brief IIC channel geometry supported by this chip adapter.
 */
typedef enum : uint8_t {
  k_fw_i2c_ra8_channel_count = 3U, /**< IIC0, IIC1, IIC2 on RA8D2. */
} fw_i2c_ra8_limits_t;

/**
 * @brief The ops struct this adapter fills.
 *
 * @details
 * Static storage with no context: the RA8 IIC channels are chip singletons,
 * so ::fw_i2c_bind is called with a NULL `ctx` and the ops ignore it.
 *
 * @return Borrowed ops struct, never NULL.
 * @since 0.1.0
 */
const fw_i2c_iface_t* fw_i2c_ra8_iface(void);

/**
 * @brief Bind a handle to this chip adapter.
 *
 * @details
 * Convenience over `fw_i2c_bind(bus, fw_i2c_ra8_iface(), nullptr)`.
 *
 * @param[out] bus Caller-owned handle, contents ignored on entry.
 * @return As ::fw_i2c_bind.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_i2c_ra8_bind(fw_i2c_t* bus);

/**
 * @brief Tear down a previously configured IIC channel.
 *
 * @param[in] channel IIC channel index `0..2`.
 * @return ::k_ra8_ok, ::k_ra8_err_not_found when @p channel >= 3,
 *         ::k_ra8_err_invalid_state when not open, or whatever
 *         `ra8_i2c_deinit` reported.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_i2c_ra8_close(uint8_t channel);

#ifdef __cplusplus
}
#endif
