/* SPDX-License-Identifier: MIT */
/* Copyright (c) 2026 Brighton Sikarskie */
/*
 * Generic Raspberry Pi RP2350 (Armv8-M Cortex-M33) linker script (RA8FW-1828).
 *
 * Memory map (RP2350 Datasheet Ch. 2.2):
 *   FLASH (XIP QSPI) : 0x10000000 .. 0x10400000 (4 MiB on Pico 2)
 *   SRAM (Banks 0-7) : 0x20000000 .. 0x20080000 (512 KiB striped main SRAM)
 */

ENTRY(Reset_Handler)

MEMORY
{
    FLASH (rx)  : ORIGIN = 0x10000000, LENGTH = 4096K
    RAM   (rwx) : ORIGIN = 0x20000000, LENGTH = 512K
}

__stack_size = 16K;
__stack_top = ORIGIN(RAM) + LENGTH(RAM);
__stack_limit = __stack_top - __stack_size;

SECTIONS
{
    .vector_table : ALIGN(256)
    {
        __vector_table_start = .;
        KEEP(*(.vector_table))
        __vector_table_end = .;
    } > FLASH

    /* RP2350 bootrom scans the first 4 KiB of flash for a Picobin IMAGE_DEF block. */
    .picobin_block : ALIGN(4)
    {
        KEEP(*(.picobin_block))
    } > FLASH

    .text : ALIGN(4)
    {
        *(.text .text.*)
        *(.rodata .rodata.*)
        . = ALIGN(4);
        __text_end = .;
    } > FLASH

    .ARM.exidx : ALIGN(4)
    {
        __exidx_start = .;
        *(.ARM.exidx* .gnu.linkonce.armexidx.*)
        __exidx_end = .;
    } > FLASH

    __data_load = LOADADDR(.data);

    .data : ALIGN(4)
    {
        __data_start = .;
        *(.data .data.*)
        . = ALIGN(4);
        __data_end = .;
    } > RAM AT > FLASH

    .bss (NOLOAD) : ALIGN(4)
    {
        __bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > RAM

    .stack (NOLOAD) : ALIGN(8)
    {
        . = . + __stack_size;
    } > RAM

    ASSERT(__bss_end <= __stack_limit, "RP2350 RAM overflow: .bss collides with main stack")
}
