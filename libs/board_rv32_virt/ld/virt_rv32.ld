/* SPDX-License-Identifier: MIT */
/* Copyright (c) 2026 Brighton Sikarskie */
/*
 * QEMU `virt` RISC-V 32-bit (RV32IMC) linker script (RA8FW-1830).
 *
 * Memory map (QEMU hw/riscv/virt.c):
 *   RAM    : 0x80000000 (16 MiB window; QEMU virt defaults to 128 MiB)
 *   CLINT  : 0x02000000
 *   UART0  : 0x10000000 (NS16550A)
 *   TEST   : 0x00100000 (SiFive test finisher)
 */

ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 16M
}

__stack_size = 16K;

SECTIONS
{
    .text : ALIGN(4)
    {
        KEEP(*(.text.init))
        *(.text .text.*)
        . = ALIGN(4);
    } > RAM

    .rodata : ALIGN(4)
    {
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
        . = ALIGN(4);
    } > RAM

    .data : ALIGN(4)
    {
        __data_start = .;
        *(.data .data.*)
        . = ALIGN(4);
        PROVIDE(__global_pointer$ = . + 0x800);
        *(.sdata .sdata.*)
        . = ALIGN(4);
        __data_end = .;
    } > RAM

    .bss (NOLOAD) : ALIGN(4)
    {
        __bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(16);
        __bss_end = .;
    } > RAM

    .stack (NOLOAD) : ALIGN(16)
    {
        __stack_bottom = .;
        . = . + __stack_size;
        . = ALIGN(16);
        __stack_top = .;
    } > RAM
}
