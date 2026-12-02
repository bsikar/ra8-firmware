/**
 * @file examples/fpb_ra8e1/blink_fpb_ra8e1/src/main.c
 * @brief FPB-RA8E1 freestanding blink and UART VCOM smoke firmware.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <stdint.h>

#include "ra8_board_fpb_ra8e1.h"

#ifndef RA8_DEVICE_RA8E1
#error "blink_fpb_ra8e1 must be built with cmake/toolchain-ra8e1.cmake (RA8_DEVICE_RA8E1)."
#endif

extern void main(void);

enum : uint32_t {
  k_blink_delay_cycles = 50000U,
  k_uart_report_limit  = 5U,
};

/** @brief External liveness counter incremented on each LED1 toggle. */
volatile uint32_t g_blink_fpb_ra8e1_tick = 0U;

void main(void)
{
  ra8_board_fpb_ra8e1_init();

  ra8_board_fpb_ra8e1_uart_write_str("blink_fpb_ra8e1: boot cpuid=0x");
  ra8_board_fpb_ra8e1_uart_write_hex32(ra8_board_fpb_ra8e1_cpuid());
  ra8_board_fpb_ra8e1_uart_write_str("\r\n");

  while (1) {
    ra8_board_fpb_ra8e1_led1_toggle();
    g_blink_fpb_ra8e1_tick += 1U;
    uint32_t tick = g_blink_fpb_ra8e1_tick;
    if (tick <= k_uart_report_limit) {
      ra8_board_fpb_ra8e1_uart_write_str("blink_fpb_ra8e1: tick=");
      ra8_board_fpb_ra8e1_uart_write_u32(tick);
      ra8_board_fpb_ra8e1_uart_write_str("\r\n");
    }
    ra8_board_fpb_ra8e1_delay_cycles(k_blink_delay_cycles);
  }
}
