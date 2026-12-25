/* SPDX-License-Identifier: MIT
 * Copyright (c) 2026 Brighton Sikarskie
 *
 * Linker script for RMOD relocatable modules (Cortex-M33 / Cortex-M85).
 * FLASH (0x00030000) holds RX code and pure rodata; RAM (0x10000000) holds
 * GOT (starting at r9 = __RAM_segment_start__), .data/.data.rel.ro, and .bss.
 * Linked with -Wl,--emit-relocs so module_pack records every GOT/data site.
 */
MEMORY
{
  FLASH (rx) : ORIGIN = 0x00030000, LENGTH = 0x00020000
  RAM   (rw) : ORIGIN = 0x10000000, LENGTH = 0x00100000
}

SECTIONS
{
  __FLASH_segment_start__ = ORIGIN(FLASH);
  __FLASH_segment_end__   = ORIGIN(FLASH) + LENGTH(FLASH);
  __RAM_segment_start__   = ORIGIN(RAM);
  __RAM_segment_end__     = ORIGIN(RAM) + LENGTH(RAM);

  .text __FLASH_segment_start__ : AT(__FLASH_segment_start__)
  {
    __text_start__ = .;
    KEEP(*(.text.module_entry*))
    *(.text .text.* .gnu.linkonce.t.* .gcc_except_table*)
    . = ALIGN(4);
    __text_end__ = .;
  } > FLASH

  .rodata ALIGN(4) :
  {
    __rodata_start__ = .;
    *(.rodata .rodata.* .gnu.linkonce.r.*)
    . = ALIGN(4);
    __rodata_end__ = .;
  } > FLASH

  .got __RAM_segment_start__ :
  {
    _sgot = .;
    KEEP(*(.got))
    KEEP(*(.got*))
    . = ALIGN(4);
    _egot = .;
  } > RAM

  .data ALIGN(4) :
  {
    __data_start__ = .;
    *(.data.rel.ro .data.rel.ro.*)
    *(.data .data.* .gnu.linkonce.d.*)
    . = ALIGN(4);
    __data_end__ = .;
  } > RAM

  .bss ALIGN(4) (NOLOAD) :
  {
    __bss_start__ = .;
    *(.bss .bss.* .gnu.linkonce.b.*)
    *(COMMON)
    . = ALIGN(4);
    __bss_end__ = .;
  } > RAM

  /DISCARD/ :
  {
    *(.ARM.exidx*)
    *(.ARM.extab*)
    *(.comment)
    *(.note*)
  }
}
