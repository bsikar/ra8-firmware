/**
 * @file startup.c
 * @brief Minimal Cortex-M85 vector table and C23 Reset_Handler for FPB-RA8E1.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <stdint.h>

extern uint32_t _estack;
extern uint32_t _sidata;
extern uint32_t _sdata;
extern uint32_t _edata;
extern uint32_t _sbss;
extern uint32_t _ebss;

extern void main(void);

__attribute__((noreturn)) void Reset_Handler(void);
void                           Default_Handler(void);
void SysTick_Handler(void) __attribute__((weak, alias("Default_Handler")));

enum {
  k_scb_vtor_addr   = 0xE000ED08UL,
  k_scb_cpacr_addr  = 0xE000ED88UL,
  k_cpacr_fpu_full  = 0x00F00000UL,
  k_vector_tbl_size = 16U,
};

__attribute__((section(".isr_vector"), used)) const uintptr_t g_pfnVectors[k_vector_tbl_size] = {
  (uintptr_t)&_estack,
  (uintptr_t)&Reset_Handler,
  (uintptr_t)&Default_Handler, /* NMI */
  (uintptr_t)&Default_Handler, /* HardFault */
  (uintptr_t)&Default_Handler, /* MemManage */
  (uintptr_t)&Default_Handler, /* BusFault */
  (uintptr_t)&Default_Handler, /* UsageFault */
  (uintptr_t)&Default_Handler, /* SecureFault */
  0U,
  0U,
  0U,
  (uintptr_t)&Default_Handler, /* SVCall */
  (uintptr_t)&Default_Handler, /* DebugMon */
  0U,
  (uintptr_t)&Default_Handler, /* PendSV */
  (uintptr_t)&SysTick_Handler, /* SysTick */
};

__attribute__((noreturn)) void Reset_Handler(void)
{
  volatile uint32_t* vtor  = (volatile uint32_t*)(uintptr_t)k_scb_vtor_addr;
  volatile uint32_t* cpacr = (volatile uint32_t*)(uintptr_t)k_scb_cpacr_addr;
  *vtor                    = (uint32_t)(uintptr_t)&g_pfnVectors[0];
  *cpacr |= (uint32_t)k_cpacr_fpu_full;
  __asm__ volatile("dsb\nisb" ::: "memory");

  const uint32_t* src = &_sidata;
  uint32_t*       dst = &_sdata;
  while (dst < &_edata) {
    *dst++ = *src++;
  }

  for (uint32_t* bss = &_sbss; bss < &_ebss; bss++) {
    *bss = 0U;
  }

  main();

  while (1) {
    __asm__ volatile("wfi");
  }
}

void Default_Handler(void)
{
  while (1) {
    __asm__ volatile("nop");
  }
}
