/**
 * @file ra8_board_fpb_ra4t1.c
 * @brief Freestanding FPB-RA4T1 clock, LED1 (P207), and SCI9 VCOM driver.
 *
 * Register addresses and initialization values match the verified FPB-RA4T1
 * hardware specification (R01UH0999EJ0140 Rev.1.40 / R20UT5524EG0100 Rev.1.00).
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include "ra8_board_fpb_ra4t1.h"

#include <stddef.h>

enum : uintptr_t {
  k_scb_cpuid_addr = 0xE000ED00UL,
  k_sysc_sckdivcr  = 0x4001E020UL,
  k_sysc_sckscr    = 0x4001E026UL,
  k_sysc_hococr    = 0x4001E036UL,
  k_sysc_hococr2   = 0x4001E037UL,
  k_sysc_oscsf     = 0x4001E03CUL,
  k_sysc_prcr      = 0x4001E3FEUL,
  k_fcache_flwt    = 0x4001C11CUL,
  k_mstp_mstpcrb   = 0x40084004UL,
  k_port2_pcntr1   = 0x40080040UL,
  k_pfs_p109pfs    = 0x40080864UL,
  k_pfs_p110pfs    = 0x40080868UL,
  k_pfs_pwpr       = 0x40080D03UL,
  k_sci9_smr       = 0x40118900UL,
  k_sci9_brr       = 0x40118901UL,
  k_sci9_scr       = 0x40118902UL,
  k_sci9_tdr       = 0x40118903UL,
  k_sci9_ssr       = 0x40118904UL,
  k_sci9_scmr      = 0x40118906UL,
  k_sci9_semr      = 0x40118907UL,
  k_sci9_simr1     = 0x40118909UL,
  k_sci9_spmr      = 0x4011890DUL,
  k_sci9_mddr      = 0x40118912UL,
  k_sci9_fcr       = 0x40118914UL,
  k_sci9_sptr      = 0x40118920UL,
};

enum : uint32_t {
  k_led1_bit       = 1UL << 7U,
  k_sci9_mstp_bit  = 1UL << 22U,
  k_sci9_ssr_tdre  = 0x80U,
  k_prcr_unlock    = 0xA503U,
  k_prcr_lock      = 0xA500U,
  k_hoco_20mhz     = 0x02U,
  k_uart_idle_nops = 6000U,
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

static void init_clock_hoco_20m(void)
{
  *reg16(k_sysc_prcr)  = (uint16_t)k_prcr_unlock;
  *reg8(k_fcache_flwt) = 0x00U;
  *reg8(k_sysc_sckscr) = 0x01U;
  *reg8(k_sysc_hococr) = 0x01U;
  while ((*reg8(k_sysc_oscsf) & 0x01U) != 0U) {
  }
  *reg8(k_sysc_hococr2) = (uint8_t)k_hoco_20mhz;
  *reg8(k_sysc_hococr)  = 0x00U;
  while ((*reg8(k_sysc_oscsf) & 0x01U) == 0U) {
  }
  *reg32(k_sysc_sckdivcr) = 0x00000000UL;
  *reg8(k_sysc_sckscr)    = 0x00U;
  (void)*reg8(k_sysc_sckscr);
  *reg16(k_sysc_prcr) = (uint16_t)k_prcr_lock;
}

static void init_sci9_vcom(void)
{
  *reg32(k_mstp_mstpcrb) &= ~k_sci9_mstp_bit;
  (void)*reg32(k_mstp_mstpcrb);

  *reg8(k_sci9_scr)   = 0x00U;
  *reg16(k_sci9_fcr)  = 0xF800U;
  *reg8(k_sci9_simr1) = 0x00U;
  *reg8(k_sci9_spmr)  = 0x00U;
  *reg8(k_sci9_smr)   = 0x00U;
  *reg8(k_sci9_scmr)  = 0xF2U;
  *reg8(k_sci9_semr)  = 0x04U;
  *reg8(k_sci9_sptr)  = 0x06U;
  *reg8(k_sci9_brr)   = 4U;
  *reg8(k_sci9_mddr)  = 236U;

  *reg8(k_pfs_pwpr)     = 0x00U;
  *reg8(k_pfs_pwpr)     = 0x40U;
  *reg32(k_pfs_p109pfs) = 0x05000405UL;
  *reg32(k_pfs_p109pfs) = 0x05010405UL;
  *reg32(k_pfs_p110pfs) = 0x05000000UL;
  *reg32(k_pfs_p110pfs) = 0x05010000UL;
  *reg8(k_pfs_pwpr)     = 0x00U;
  *reg8(k_pfs_pwpr)     = 0x80U;

  *reg8(k_sci9_scr) = 0x30U;
  ra8_board_fpb_ra4t1_delay_cycles(k_uart_idle_nops);
}

void ra8_board_fpb_ra4t1_init(void)
{
  init_clock_hoco_20m();
  s_led1_on              = false;
  *reg32(k_port2_pcntr1) = k_led1_bit;
  init_sci9_vcom();
}

void ra8_board_fpb_ra4t1_led1_set(bool on)
{
  s_led1_on              = on;
  *reg32(k_port2_pcntr1) = (on ? (k_led1_bit << 16U) : 0UL) | k_led1_bit;
}

void ra8_board_fpb_ra4t1_led1_toggle(void)
{
  ra8_board_fpb_ra4t1_led1_set(!s_led1_on);
}

void ra8_board_fpb_ra4t1_uart_write_byte(uint8_t byte)
{
  while ((*reg8(k_sci9_ssr) & (uint8_t)k_sci9_ssr_tdre) == 0U) {
  }
  *reg8(k_sci9_tdr) = byte;
}

void ra8_board_fpb_ra4t1_uart_write_str(const char* str)
{
  if (str == NULL) {
    return;
  }
  while (*str != '\0') {
    ra8_board_fpb_ra4t1_uart_write_byte((uint8_t)*str++);
  }
}

void ra8_board_fpb_ra4t1_uart_write_hex32(uint32_t value)
{
  static const char k_hex[] = "0123456789abcdef";
  for (uint32_t i = 0U; i < 8U; i++) {
    uint32_t shift = (7U - i) * 4U;
    ra8_board_fpb_ra4t1_uart_write_byte((uint8_t)k_hex[(value >> shift) & 0x0FUL]);
  }
}

void ra8_board_fpb_ra4t1_uart_write_u32(uint32_t value)
{
  char     buf[10];
  uint32_t idx = 0U;
  if (value == 0U) {
    ra8_board_fpb_ra4t1_uart_write_byte((uint8_t)'0');
    return;
  }
  while (value != 0U && idx < (uint32_t)sizeof(buf)) {
    buf[idx++] = (char)('0' + (value % 10U));
    value /= 10U;
  }
  while (idx > 0U) {
    ra8_board_fpb_ra4t1_uart_write_byte((uint8_t)buf[--idx]);
  }
}

uint32_t ra8_board_fpb_ra4t1_cpuid(void)
{
  return *reg32(k_scb_cpuid_addr);
}

void ra8_board_fpb_ra4t1_delay_cycles(uint32_t cycles)
{
  for (uint32_t i = 0U; i < cycles; i++) {
    __asm__ volatile("nop");
  }
}
