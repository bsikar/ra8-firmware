/*
 * GNU ld linker script for FPB-RA8E1 (R7FA8E1AFDCFB, Cortex-M85).
 *
 * Memory map (R01UH1129EJ0110 / R20UT5474EG0100):
 *   FLASH (rx)  : 0x02000000, LENGTH = 1024K
 *   SRAM  (rwx) : 0x22060000, LENGTH = 512K (no SRAM0 at 0x22000000)
 *
 * Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

ENTRY(Reset_Handler)

MEMORY
{
    FLASH (rx) : ORIGIN = 0x02000000, LENGTH = 1024K
    SRAM (rwx) : ORIGIN = 0x22060000, LENGTH = 512K
}

_estack = ORIGIN(SRAM) + LENGTH(SRAM);

SECTIONS
{
    .text ORIGIN(FLASH) :
    {
        . = ALIGN(128);
        KEEP(*(.isr_vector))
        *(.text*)
        *(.rodata*)
        . = ALIGN(4);
    } > FLASH

    .data :
    {
        . = ALIGN(4);
        _sdata = .;
        *(.data*)
        . = ALIGN(4);
        _edata = .;
    } > SRAM AT > FLASH
    _sidata = LOADADDR(.data);

    .bss (NOLOAD) :
    {
        . = ALIGN(4);
        _sbss = .;
        *(.bss*)
        *(COMMON)
        . = ALIGN(4);
        _ebss = .;
    } > SRAM

    /DISCARD/ :
    {
        *(.ARM.exidx*)
        *(.ARM.extab*)
    }
}
