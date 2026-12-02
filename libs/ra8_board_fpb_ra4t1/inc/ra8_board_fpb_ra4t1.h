/**
 * @file ra8_board_fpb_ra4t1.h
 * @brief Minimal freestanding board support for Renesas FPB-RA4T1 (R7FA4T1BB3CFM).
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stdbool.h>
#include <stdint.h>

/** @brief Initialize HOCO 20 MHz clocks, LED1 (P207), and SCI9 VCOM (115200 8N1). */
void ra8_board_fpb_ra4t1_init(void);

/** @brief Drive LED1 (P207, active high). */
void ra8_board_fpb_ra4t1_led1_set(bool on);

/** @brief Toggle LED1 (P207). */
void ra8_board_fpb_ra4t1_led1_toggle(void);

/** @brief Write one byte synchronously to classic SCI9 VCOM. */
void ra8_board_fpb_ra4t1_uart_write_byte(uint8_t byte);

/** @brief Write a NUL-terminated string to SCI9 VCOM. */
void ra8_board_fpb_ra4t1_uart_write_str(const char* str);

/** @brief Write an unsigned 32-bit value as 8 lowercase hex digits to SCI9 VCOM. */
void ra8_board_fpb_ra4t1_uart_write_hex32(uint32_t value);

/** @brief Write an unsigned 32-bit value in decimal to SCI9 VCOM. */
void ra8_board_fpb_ra4t1_uart_write_u32(uint32_t value);

/** @brief Read SCB->CPUID (expected 0x410FD214 on R7FA4T1BB3CFM). */
uint32_t ra8_board_fpb_ra4t1_cpuid(void);

/** @brief Busy-wait for at least @p cycles loop iterations. */
void ra8_board_fpb_ra4t1_delay_cycles(uint32_t cycles);

#ifdef __cplusplus
}
#endif
