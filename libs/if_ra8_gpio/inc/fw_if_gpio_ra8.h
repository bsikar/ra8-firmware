/**
 * @file fw_if_gpio_ra8.h
 * @brief RA8 IOPORT chip adapter for the neutral `fw_if_gpio` port.
 * @ingroup grp_fw_gpio
 *
 * @par Tag
 * [Ring 3 / HAL] {World: MIXED}
 *
 * @details
 * Fills the three `fw_gpio_iface_t` ops over `ra8_hal`'s IOPORT GPIO driver
 * (`ra8_gpio_output_init`, `ra8_gpio_input_init`, `ra8_gpio_write`,
 * `ra8_gpio_read`, `ra8_gpio_release`).
 *
 * @par What "pin" means here
 * In this chip adapter, the `uint16_t pin` parameter is the packed RA8
 * port/pin identifier `ra8_port_pin_t` (`(port << 8) | pin`, with `port` in
 * `0..14` and `pin` in `0..15`, matching `RA8_PIN(port, pin)` in
 * `ra8_port_constants.h`). Renumbering onto dense zero-based board indices is
 * the board layer's job; a board binding wraps this chip adapter and maps on
 * the way in.
 *
 * @par Direction tracking and re-configuration
 * The port contract requires `write` on an input or unconfigured pin to fail
 * with ::k_ra8_err_invalid_state. This adapter tracks configured pin direction
 * across the 15x16 port/pin matrix. Re-configuring a pin this adapter already
 * owns releases its prior pin-validator claim before calling the HAL init
 * routine so direction changes do not self-conflict.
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

#include "fw_if_gpio.h"
#include "ra8_err.h"

/**
 * @enum fw_gpio_ra8_limits_t
 * @brief Packed port/pin geometry accepted by this chip adapter.
 */
typedef enum : uint16_t {
  k_fw_gpio_ra8_port_count = 15U,  /**< Ports 0..14 on RA8D2.    */
  k_fw_gpio_ra8_pin_count  = 16U,  /**< Pins 0..15 per port.     */
  k_fw_gpio_ra8_slot_count = 240U, /**< Total tracked pin slots. */
} fw_gpio_ra8_limits_t;

/**
 * @brief The ops struct this adapter fills.
 *
 * @details
 * Static storage with no context: the RA8 IOPORT block is a chip singleton,
 * so ::fw_gpio_bind is called with a NULL `ctx` and the ops ignore it.
 *
 * @return Borrowed ops struct, never NULL.
 * @since 0.1.0
 */
const fw_gpio_iface_t* fw_gpio_ra8_iface(void);

/**
 * @brief Bind a handle to this chip adapter.
 *
 * @details
 * Convenience over `fw_gpio_bind(gpio, fw_gpio_ra8_iface(), nullptr)`.
 *
 * @param[out] gpio Caller-owned handle, contents ignored on entry.
 * @return As ::fw_gpio_bind.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_gpio_ra8_bind(fw_gpio_t* gpio);

/**
 * @brief Release a pin previously configured through this adapter.
 *
 * @details
 * Drops the HAL pin-validator claim via `ra8_gpio_release` and clears this
 * adapter's tracked direction state for @p pin.
 *
 * @param[in] pin Packed RA8 port/pin identifier.
 * @return ::k_ra8_ok, ::k_ra8_err_not_found when @p pin is outside the RA8
 *         port/pin range, ::k_ra8_err_invalid_state when @p pin was not
 *         configured through this adapter, or whatever `ra8_gpio_release`
 *         reported.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_gpio_ra8_release(uint16_t pin);

#ifdef __cplusplus
}
#endif
