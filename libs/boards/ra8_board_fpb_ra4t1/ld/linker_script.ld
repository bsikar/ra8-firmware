/*
 * GNU ld linker script for FPB-RA4T1 (R7FA4T1BB3CFM, Cortex-M33).
 *
 * Memory map (RA4T1 HUM R01UH0999EJ0140 Rev.1.40 / FPB-RA4T1 UM R20UT5524EG0100):
 *   FLASH      (rx)  : 0x00000000, LENGTH = 256K (code flash)
 *   OFS_CFG    (r)   : 0x0100A100, LENGTH = 512  (option-setting memory: OFS0/1, OSIS, SAS, BPS, PBPS)
 *   DATA_FLASH (r)   : 0x08000000, LENGTH = 4K   (data flash)
 *   SRAM       (rwx) : 0x20000000, LENGTH = 40K - 256 (SRAM0)
 *   NOINIT     (rw)  : 0x20009F00, LENGTH = 256  (warm-reset crash-log record)
 *
 * Option-setting sections carry no values in this script and are stripped by
 * elf_tool (when empty) and by scripts/hil/lib/jlink_common.sh before flashing.
 *
 * Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

ENTRY(Reset_Handler)

INCLUDE fw_app_pre_memory.ld

__ra8_flash_length = DEFINED(__ra8_app_mram_length) ? __ra8_app_mram_length : 256K;

MEMORY
{
    FLASH      (rx)  : ORIGIN = 0x00000000, LENGTH = __ra8_flash_length
    OFS_CFG    (r)   : ORIGIN = 0x0100A100, LENGTH = 512
    DATA_FLASH (r)   : ORIGIN = 0x08000000, LENGTH = 4K
    SRAM       (rwx) : ORIGIN = 0x20000000, LENGTH = 40K - 256
    NOINIT     (rw)  : ORIGIN = 0x20009F00, LENGTH = 256
}

g_ra8_ls_stack_size = DEFINED(g_ra8_ls_stack_size) ? g_ra8_ls_stack_size : 4K;
g_ra8_ls_stack_top = ORIGIN(SRAM) + LENGTH(SRAM);
PROVIDE(_estack = g_ra8_ls_stack_top);

/*
 * Option-Setting Memory fixed addresses (R01UH0999EJ0140 Ch. 6).
 * Overridable via --defsym=<NAME>=0x... if required.
 */
PROVIDE(OFS0_ADDR     = 0x0100A100);
PROVIDE(OSIS_ADDR     = 0x0100A120);
PROVIDE(SAS_ADDR      = 0x0100A134);
PROVIDE(OFS1_ADDR     = 0x0100A180);
PROVIDE(BPS_ADDR      = 0x0100A1C0);
PROVIDE(PBPS_ADDR     = 0x0100A1E0);
PROVIDE(OFS1_SEC_ADDR = 0x0100A200);
PROVIDE(BPS_SEC_ADDR  = 0x0100A240);
PROVIDE(PBPS_SEC_ADDR = 0x0100A260);
PROVIDE(OFS1_SEL_ADDR = 0x0100A280);
PROVIDE(BPS_SEL_ADDR  = 0x0100A2C0);

SECTIONS
{
    /* ---- Vector table (16 core + 96 ICU IELSR0..95 peripheral IRQs) ---- */
    .vectors ORIGIN(FLASH) : ALIGN(512)
    {
        KEEP(*(.vectors))
        KEEP(*(.vectors.*))
        KEEP(*(.isr_vector))
    } > FLASH

    PROVIDE(g_ra8_ls_ssram_text = 0);
    PROVIDE(g_ra8_ls_esram_text = 0);
    PROVIDE(g_ra8_ls_sram_text_load = 0);

    INCLUDE fw_app_pre_text.ld

    /* ---- Code + const data ---- */
    .text : ALIGN(4)
    {
        *(.text)
        *(.text.*)
        *(.glue_7)
        *(.glue_7t)
    } > FLASH

    .rodata : ALIGN(4)
    {
        *(.rodata)
        *(.rodata.*)
    } > FLASH

    .ARM.extab : ALIGN(4)
    {
        *(.ARM.extab* .gnu.linkonce.armextab.*)
    } > FLASH

    .ARM.exidx : ALIGN(4)
    {
        g_ra8_ls_exidx_start = .;
        *(.ARM.exidx* .gnu.linkonce.armexidx.*)
        g_ra8_ls_exidx_end = .;
    } > FLASH

    .preinit_array : ALIGN(4)
    {
        g_ra8_ls_preinit_array_start = .;
        KEEP(*(.preinit_array*))
        g_ra8_ls_preinit_array_end = .;
    } > FLASH

    .init_array : ALIGN(4)
    {
        g_ra8_ls_init_array_start = .;
        KEEP(*(SORT(.init_array.*)))
        KEEP(*(.init_array*))
        g_ra8_ls_init_array_end = .;
    } > FLASH

    .fini_array : ALIGN(4)
    {
        g_ra8_ls_fini_array_start = .;
        KEEP(*(SORT(.fini_array.*)))
        KEEP(*(.fini_array*))
        g_ra8_ls_fini_array_end = .;
    } > FLASH

    g_ra8_ls_etext = .;

    .gnu.sgstubs ALIGN(32) :
    {
        *(.gnu.sgstubs*)
    } > FLASH
    g_ra8_ls_sgstubs_start = ADDR(.gnu.sgstubs);
    g_ra8_ls_sgstubs_end = ADDR(.gnu.sgstubs) + SIZEOF(.gnu.sgstubs);

    /* ---- Option-Setting Memory (R01UH0999EJ0140 Ch. 6) ---- */
    .option_setting_ofs0     OFS0_ADDR     : { KEEP(*(.option_setting_ofs0)) }     > OFS_CFG
    .option_setting_osis     OSIS_ADDR     : { KEEP(*(.option_setting_osis)) }     > OFS_CFG
    .option_setting_sas      SAS_ADDR      : { KEEP(*(.option_setting_sas)) }      > OFS_CFG
    .option_setting_ofs1     OFS1_ADDR     : { KEEP(*(.option_setting_ofs1)) }     > OFS_CFG
    .option_setting_bps      BPS_ADDR      : { KEEP(*(.option_setting_bps)) }      > OFS_CFG
    .option_setting_pbps     PBPS_ADDR     : { KEEP(*(.option_setting_pbps)) }     > OFS_CFG
    .option_setting_ofs1_sec OFS1_SEC_ADDR : { KEEP(*(.option_setting_ofs1_sec)) } > OFS_CFG
    .option_setting_bps_sec  BPS_SEC_ADDR  : { KEEP(*(.option_setting_bps_sec)) }  > OFS_CFG
    .option_setting_pbps_sec PBPS_SEC_ADDR : { KEEP(*(.option_setting_pbps_sec)) } > OFS_CFG
    .option_setting_ofs1_sel OFS1_SEL_ADDR : { KEEP(*(.option_setting_ofs1_sel)) } > OFS_CFG
    .option_setting_bps_sel  BPS_SEL_ADDR  : { KEEP(*(.option_setting_bps_sel)) }  > OFS_CFG

    /* ---- Data Flash ---- */
    .data_flash (NOLOAD) : ALIGN(4)
    {
        g_ra8_ls_data_flash_start = .;
        *(.data_flash)
        *(.data_flash.*)
        g_ra8_ls_data_flash_end = .;
    } > DATA_FLASH

    /* ---- GOT: read-only, in FLASH ---- */
    .got : ALIGN(4)
    {
        *(.got)
        *(.got.*)
        *(.got.plt)
    } > FLASH

    /* ---- Initialised data: loaded from FLASH, lives in SRAM ---- */
    .data : ALIGN(4)
    {
        g_ra8_ls_sdata = .;
        _sdata = .;
        *(.data)
        *(.data.*)
        . = ALIGN(4);
        g_ra8_ls_edata = .;
        _edata = .;
    } > SRAM AT > FLASH
    g_ra8_ls_sidata = LOADADDR(.data);
    _sidata = LOADADDR(.data);

    /* ---- Zero-init data ---- */
    .bss (NOLOAD) : ALIGN(4)
    {
        g_ra8_ls_sbss = .;
        _sbss = .;
        *(.bss)
        *(.bss.*)
        *(COMMON)
        . = ALIGN(4);
        g_ra8_ls_ebss = .;
        _ebss = .;
    } > SRAM

    /* ---- Stack canary (32 bytes below main stack) ---- */
    .stack_canary (NOLOAD) : ALIGN(8)
    {
        g_ra8_ls_stack_canary_start = .;
        . = . + 32;
        g_ra8_ls_stack_canary_end = .;
    } > SRAM

    /* ---- Warm-reset crash-log record (survives warm / watchdog reset) ---- */
    .noinit (NOLOAD) : ALIGN(8)
    {
        g_ra8_ls_noinit_start = .;
        *(.noinit)
        *(.noinit.*)
        g_ra8_ls_noinit_end = .;
    } > NOINIT

    /DISCARD/ :
    {
        *(.comment)
        *(.note.*)
    }
}

ASSERT(g_ra8_ls_stack_canary_end + g_ra8_ls_stack_size <= g_ra8_ls_stack_top,
       "FATAL: SRAM .data/.bss + stack canary + main stack exceed FPB-RA4T1 SRAM")
ASSERT(g_ra8_ls_noinit_end - g_ra8_ls_noinit_start <= LENGTH(NOINIT),
       "FATAL: .noinit crash-log record overran its 256-byte NOINIT region")
ASSERT(g_ra8_ls_edata == g_ra8_ls_sdata || g_ra8_ls_sidata != 0,
       "FATAL: .data is not empty but its load address is 0")
ASSERT(g_ra8_ls_esram_text == g_ra8_ls_ssram_text || g_ra8_ls_sram_text_load != 0,
       "FATAL: .sram_text is not empty but its load address is 0")
