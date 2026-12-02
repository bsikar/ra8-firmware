/**
 * @file ra8_board_fpb_ra8e1.c
 * @brief Freestanding FPB-RA8E1 clock, LED1 (P404), and SCI9_B VCOM driver.
 *
 * Register addresses and initialization values match the verified FPB-RA8E1
 * hardware specification (R01UH1129EJ0110 Rev.1.10 / R20UT5474EG0100 Rev.1.00).
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include "ra8_board_fpb_ra8e1.h"

#include <stddef.h>

enum : uintptr_t {
  k_scb_cpuid_addr = 0xE000ED00UL,
  k_sysc_sckdivcr  = 0x4001E020UL,
  k_sysc_sckdivcr2 = 0x4001E024UL,
  k_sysc_sckscr    = 0x4001E026UL,
  k_sysc_hococr    = 0x4001E036UL,
  k_sysc_hococr2   = 0x4001E037UL,
  k_sysc_oscsf     = 0x4001E03CUL,
  k_sysc_prcr_s    = 0x4001E3FAUL,
  k_sysc_vbtictlr  = 0x4001EC4CUL,
  k_fcache_flwt    = 0x4001C11CUL,
  k_mstp_mstpcrb   = 0x40203004UL,
  k_port4_pcntr1   = 0x40400080UL,
  k_pfs_p101pfs    = 0x40400844UL,
  k_pfs_p102pfs    = 0x40400848UL,
  k_pfs_pwprs      = 0x40400D14UL,
  k_sci9_tdr       = 0x40358904UL,
  k_sci9_ccr0      = 0x40358908UL,
  k_sci9_ccr1      = 0x4035890CUL,
  k_sci9_ccr2      = 0x40358910UL,
  k_sci9_ccr3      = 0x40358914UL,
  k_sci9_csr       = 0x40358948UL,
};

enum : uint32_t {
  k_led1_bit       = 1UL << 4U,
  k_sci9_mstp_bit  = 1UL << 22U,
  k_sci9_csr_tdre  = 1UL << 29U,
  k_prcr_unlock    = 0xA503U,
  k_prcr_lock      = 0xA500U,
  k_hoco_48mhz     = 0x07U,
  k_uart_idle_nops = 12000U,
};

static bool s_led1_on = false;

static inline volatile uint32_t* reg32(uintptr_t addr)
{
  return (volatile uint32_t*)addr;
}

static inline volatile uint16_t* reg16(uintptr_t addr)
{
  return (volatile uint16_t*)addr;
}

static inline volatile uint8_t* reg8(uintptr_t addr)
{
  return (volatile uint8_t*)addr;
}

static void init_clock_hoco_48m(void)
{
  *reg16(k_sysc_prcr_s)  = (uint16_t)k_prcr_unlock;
  *reg8(k_sysc_vbtictlr) = 0x00U;
  *reg8(k_fcache_flwt)   = 0x00U;
  *reg8(k_sysc_sckscr)   = 0x01U;
  *reg8(k_sysc_hococr)   = 0x01U;
  while ((*reg8(k_sysc_oscsf) & 0x01U) != 0U) {
  }
  *reg8(k_sysc_hococr2) = (uint8_t)k_hoco_48mhz;
  *reg8(k_sysc_hococr)  = 0x00U;
  while ((*reg8(k_sysc_oscsf) & 0x01U) == 0U) {
  }
  *reg32(k_sysc_sckdivcr) = 0x00000000UL;
  *reg8(k_sysc_sckdivcr2) = 0x00U;
  *reg8(k_sysc_sckscr)    = 0x00U;
  (void)*reg8(k_sysc_sckscr);
  *reg16(k_sysc_prcr_s) = (uint16_t)k_prcr_lock;
}

static void init_sci9_vcom(void)
{
  *reg32(k_mstp_mstpcrb) &= ~k_sci9_mstp_bit;
  (void)*reg32(k_mstp_mstpcrb);

  *reg32(k_sci9_ccr0) = 0x00000000UL;
  *reg32(k_sci9_ccr1) = 0x00000030UL;
  *reg32(k_sci9_ccr3) = 0x00001283UL;
  *reg32(k_sci9_ccr2) = 0xFF000C04UL;

  *reg8(k_pfs_pwprs)    = 0x00U;
  *reg8(k_pfs_pwprs)    = 0x40U;
  *reg32(k_pfs_p101pfs) = 0x05000000UL;
  *reg32(k_pfs_p101pfs) = 0x05010000UL;
  *reg32(k_pfs_p102pfs) = 0x05000405UL;
  *reg32(k_pfs_p102pfs) = 0x05010405UL;
  *reg8(k_pfs_pwprs)    = 0x00U;
  *reg8(k_pfs_pwprs)    = 0x80U;

  *reg32(k_sci9_ccr0) = 0x00000011UL;
  ra8_board_fpb_ra8e1_delay_cycles(k_uart_idle_nops);
}

void ra8_board_fpb_ra8e1_init(void)
{
  init_clock_hoco_48m();
  s_led1_on              = false;
  *reg32(k_port4_pcntr1) = k_led1_bit;
  init_sci9_vcom();
}

void ra8_board_fpb_ra8e1_led1_set(bool on)
{
  s_led1_on              = on;
  *reg32(k_port4_pcntr1) = (on ? (k_led1_bit << 16U) : 0UL) | k_led1_bit;
}

void ra8_board_fpb_ra8e1_led1_toggle(void)
{
  ra8_board_fpb_ra8e1_led1_set(!s_led1_on);
}

void ra8_board_fpb_ra8e1_uart_write_byte(uint8_t byte)
{
  while ((*reg32(k_sci9_csr) & k_sci9_csr_tdre) == 0UL) {
  }
  *reg32(k_sci9_tdr) = (uint32_t)byte;
}

void ra8_board_fpb_ra8e1_uart_write_str(const char* str)
{
  if (str == NULL) {
    return;
  }
  while (*str != '\0') {
    ra8_board_fpb_ra8e1_uart_write_byte((uint8_t)*str++);
  }
}

void ra8_board_fpb_ra8e1_uart_write_hex32(uint32_t value)
{
  static const char k_hex[] = "0123456789abcdef";
  for (uint32_t i = 0U; i < 8U; i++) {
    uint32_t shift = (7U - i) * 4U;
    ra8_board_fpb_ra8e1_uart_write_byte((uint8_t)k_hex[(value >> shift) & 0x0FUL]);
  }
}

void ra8_board_fpb_ra8e1_uart_write_u32(uint32_t value)
{
  char     buf[10];
  uint32_t idx = 0U;
  if (value == 0U) {
    ra8_board_fpb_ra8e1_uart_write_byte((uint8_t)'0');
    return;
  }
  while (value != 0U && idx < (uint32_t)sizeof(buf)) {
    buf[idx++] = (char)('0' + (value % 10U));
    value /= 10U;
  }
  while (idx > 0U) {
    ra8_board_fpb_ra8e1_uart_write_byte((uint8_t)buf[--idx]);
  }
}

uint32_t ra8_board_fpb_ra8e1_cpuid(void)
{
  return *reg32(k_scb_cpuid_addr);
}

void ra8_board_fpb_ra8e1_delay_cycles(uint32_t cycles)
{
  for (uint32_t i = 0U; i < cycles; i++) {
    __asm__ volatile("nop");
  }
}
