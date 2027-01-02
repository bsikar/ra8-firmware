/*
 * GNU ld linker script for FPB-RA8E1 (R7FA8E1AFDCFB, Cortex-M85).
 *
 * Memory map (RA8E1 HUM R01UH1129EJ0110 Rev.1.10 / FPB-RA8E1 UM R20UT5474EG0100):
 *   ITCM       (rwx) : 0x00000000, LENGTH = 16K
 *   FLASH      (rx)  : 0x02000000, LENGTH = 1024K (code flash)
 *   OFS_CFG    (r)   : 0x0300A100, LENGTH = 512   (code flash option-setting memory)
 *   DTCM       (rwx) : 0x20000000, LENGTH = 16K
 *   SRAM       (rwx) : 0x22060000, LENGTH = 512K - 256 (no SRAM0 at 0x22000000)
 *   NOINIT     (rw)  : 0x220DFF00, LENGTH = 256   (warm-reset crash-log record)
 *   DATA_FLASH (r)   : 0x27000000, LENGTH = 12K
 *   OFS_DATA   (r)   : 0x27030050, LENGTH = 0x828 (data flash option-setting / OSIS)
 *
 * Option-setting sections carry no values in this script and are stripped by
 * elf_tool (when empty) and by scripts/hil/lib/jlink_common.sh before flashing.
 *
 * Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

ENTRY(Reset_Handler)

INCLUDE fw_app_pre_memory.ld

__ra8_flash_length = DEFINED(__ra8_app_mram_length) ? __ra8_app_mram_length : 1024K;

MEMORY
{
    ITCM       (rwx) : ORIGIN = 0x00000000, LENGTH = 16K
    FLASH      (rx)  : ORIGIN = 0x02000000, LENGTH = __ra8_flash_length
    OFS_CFG    (r)   : ORIGIN = 0x0300A100, LENGTH = 512
    DTCM       (rwx) : ORIGIN = 0x20000000, LENGTH = 16K
    SRAM       (rwx) : ORIGIN = 0x22060000, LENGTH = 512K - 256
    NOINIT     (rw)  : ORIGIN = 0x220DFF00, LENGTH = 256
    DATA_FLASH (r)   : ORIGIN = 0x27000000, LENGTH = 12K
    OFS_DATA   (r)   : ORIGIN = 0x27030050, LENGTH = 0x828
}

g_ra8_ls_stack_size = DEFINED(g_ra8_ls_stack_size) ? g_ra8_ls_stack_size : 8K;
g_ra8_ls_stack_top = ORIGIN(SRAM) + LENGTH(SRAM);
PROVIDE(_estack = g_ra8_ls_stack_top);

/*
 * Option-Setting Memory fixed addresses (R01UH1129EJ0110 Ch. 6).
 * Overridable via --defsym=<NAME>=0x... if required.
 */
PROVIDE(OFS0_ADDR        = 0x0300A100);
PROVIDE(OFS2_ADDR        = 0x0300A104);
PROVIDE(DUALSEL_ADDR     = 0x0300A110);
PROVIDE(SAS_ADDR         = 0x0300A134);
PROVIDE(OFS1_ADDR        = 0x0300A180);
PROVIDE(BANKSEL_ADDR     = 0x0300A190);
PROVIDE(BPS_ADDR         = 0x0300A1C0);
PROVIDE(PBPS_ADDR        = 0x0300A1E0);
PROVIDE(OFS1_SEC_ADDR    = 0x0300A200);
PROVIDE(BANKSEL_SEC_ADDR = 0x0300A210);
PROVIDE(BPS_SEC_ADDR     = 0x0300A240);
PROVIDE(PBPS_SEC_ADDR    = 0x0300A260);
PROVIDE(OFS1_SEL_ADDR    = 0x0300A280);
PROVIDE(BANKSEL_SEL_ADDR = 0x0300A290);
PROVIDE(BPS_SEL_ADDR     = 0x0300A2C0);
PROVIDE(OSIS_ADDR        = 0x27030080);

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

    /* ---- Option-Setting Memory (R01UH1129EJ0110 Ch. 6) ---- */
    .option_setting_ofs0        OFS0_ADDR        : { KEEP(*(.option_setting_ofs0)) }        > OFS_CFG
    .option_setting_ofs2        OFS2_ADDR        : { KEEP(*(.option_setting_ofs2)) }        > OFS_CFG
    .option_setting_dualsel     DUALSEL_ADDR     : { KEEP(*(.option_setting_dualsel)) }     > OFS_CFG
    .option_setting_sas         SAS_ADDR         : { KEEP(*(.option_setting_sas)) }         > OFS_CFG
    .option_setting_ofs1        OFS1_ADDR        : { KEEP(*(.option_setting_ofs1)) }        > OFS_CFG
    .option_setting_banksel     BANKSEL_ADDR     : { KEEP(*(.option_setting_banksel)) }     > OFS_CFG
    .option_setting_bps         BPS_ADDR         : { KEEP(*(.option_setting_bps)) }         > OFS_CFG
    .option_setting_pbps        PBPS_ADDR        : { KEEP(*(.option_setting_pbps)) }        > OFS_CFG
    .option_setting_ofs1_sec    OFS1_SEC_ADDR    : { KEEP(*(.option_setting_ofs1_sec)) }    > OFS_CFG
    .option_setting_banksel_sec BANKSEL_SEC_ADDR : { KEEP(*(.option_setting_banksel_sec)) } > OFS_CFG
    .option_setting_bps_sec     BPS_SEC_ADDR     : { KEEP(*(.option_setting_bps_sec)) }     > OFS_CFG
    .option_setting_pbps_sec    PBPS_SEC_ADDR    : { KEEP(*(.option_setting_pbps_sec)) }    > OFS_CFG
    .option_setting_ofs1_sel    OFS1_SEL_ADDR    : { KEEP(*(.option_setting_ofs1_sel)) }    > OFS_CFG
    .option_setting_banksel_sel BANKSEL_SEL_ADDR : { KEEP(*(.option_setting_banksel_sel)) } > OFS_CFG
    .option_setting_bps_sel     BPS_SEL_ADDR     : { KEEP(*(.option_setting_bps_sel)) }     > OFS_CFG
    .option_setting_osis        OSIS_ADDR        : { KEEP(*(.option_setting_osis)) }        > OFS_DATA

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

    /* ---- ITCM / DTCM (16 KiB each on RA8E1) ---- */
    .itcm_text : ALIGN(4)
    {
        g_ra8_ls_sitcm = .;
        *(.itcm_text)
        *(.itcm_text.*)
        g_ra8_ls_eitcm = .;
    } > ITCM AT > FLASH
    g_ra8_ls_sitcm_load = LOADADDR(.itcm_text);

    .dtcm_data : ALIGN(8)
    {
        g_ra8_ls_sdtcm = .;
        *(.dtcm_data)
        *(.dtcm_data.*)
        . = ALIGN(8);
        g_ra8_ls_edtcm = .;
    } > DTCM AT > FLASH
    g_ra8_ls_sdtcm_load = LOADADDR(.dtcm_data);

    .dtcm_bss (NOLOAD) : ALIGN(8)
    {
        g_ra8_ls_sdtcm_bss = .;
        *(.dtcm_bss)
        *(.dtcm_bss.*)
        . = ALIGN(8);
        g_ra8_ls_edtcm_bss = .;
    } > DTCM

    /DISCARD/ :
    {
        *(.comment)
        *(.note.*)
    }
}

ASSERT(g_ra8_ls_stack_canary_end + g_ra8_ls_stack_size <= g_ra8_ls_stack_top,
       "FATAL: SRAM .data/.bss + stack canary + main stack exceed FPB-RA8E1 SRAM")
ASSERT(g_ra8_ls_noinit_end - g_ra8_ls_noinit_start <= LENGTH(NOINIT),
       "FATAL: .noinit crash-log record overran its 256-byte NOINIT region")
ASSERT(g_ra8_ls_edata == g_ra8_ls_sdata || g_ra8_ls_sidata != 0,
       "FATAL: .data is not empty but its load address is 0")
ASSERT(g_ra8_ls_esram_text == g_ra8_ls_ssram_text || g_ra8_ls_sram_text_load != 0,
       "FATAL: .sram_text is not empty but its load address is 0")
