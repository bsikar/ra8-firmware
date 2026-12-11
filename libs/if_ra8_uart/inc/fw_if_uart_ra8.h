/**
 * @file fw_if_uart_ra8.h
 * @brief RA8 SCI_B chip adapter for the neutral `fw_if_uart` port.
 * @ingroup grp_fw_uart
 *
 * @par Tag
 * [Ring 3 / HAL] {World: NS}
 *
 * @details
 * Fills the three `fw_uart_iface_t` ops over `ra8_hal`'s SCI_B UART driver
 * (`ra8_sci_init`, `ra8_sci_deinit`, `ra8_sci_write_polling`,
 * `ra8_sci_getc_polling`) and reads the peripheral clock rate from
 * `ra8_cgc_get_clock_hz(k_ra8_clock_id_pclka, ...)`.
 *
 * @par What "uart" means here
 * In this chip adapter, the `uint8_t uart` parameter is the chip SCI_B
 * channel number `0..9` (`SCI0..SCI9`). Dense zero-based board numbering and
 * PFS pin routing are the board layer's responsibility; a board binding wraps
 * this chip adapter and maps board indices onto chip channels.
 *
 * @par Polling read semantics
 * `fw_uart_read` drains up to `len` bytes using `ra8_sci_getc_polling`. A
 * quiet line (`k_ra8_err_hw_timeout`) terminates the drain cleanly with
 * ::k_ra8_ok and the count of bytes received so far (zero on a quiet line),
 * honouring the port contract. Any other HAL error is propagated unchanged.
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

#include "fw_if_uart.h"
#include "ra8_err.h"

/**
 * @enum fw_uart_ra8_limits_t
 * @brief SCI_B channel geometry supported by this chip adapter.
 */
typedef enum : uint8_t {
  k_fw_uart_ra8_channel_count = 10U, /**< SCI0..SCI9 on RA8D2. */
} fw_uart_ra8_limits_t;

/**
 * @brief The ops struct this adapter fills.
 *
 * @details
 * Static storage with no context: the RA8 SCI_B channels are chip singletons,
 * so ::fw_uart_bind is called with a NULL `ctx` and the ops ignore it.
 *
 * @return Borrowed ops struct, never NULL.
 * @since 0.1.0
 */
const fw_uart_iface_t* fw_uart_ra8_iface(void);

/**
 * @brief Bind a handle to this chip adapter.
 *
 * @details
 * Convenience over `fw_uart_bind(uart, fw_uart_ra8_iface(), nullptr)`.
 *
 * @param[out] uart Caller-owned handle, contents ignored on entry.
 * @return As ::fw_uart_bind.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_uart_ra8_bind(fw_uart_t* uart);

/**
 * @brief Tear down a previously configured SCI_B channel.
 *
 * @details
 * Calls `ra8_sci_deinit` and marks the channel closed in this adapter's
 * tracking table so subsequent `write` / `read` calls fail with
 * ::k_ra8_err_invalid_state until reconfigured.
 *
 * @param[in] channel SCI_B channel index `0..9`.
 * @return ::k_ra8_ok, ::k_ra8_err_not_found when @p channel >= 10,
 *         ::k_ra8_err_invalid_state when not open, or whatever
 *         `ra8_sci_deinit` reported.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_uart_ra8_close(uint8_t channel);

#ifdef __cplusplus
}
#endif
