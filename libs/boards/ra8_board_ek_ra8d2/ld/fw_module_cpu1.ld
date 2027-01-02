/*
 * Shared `.fw_module` section fragment for EK-RA8D2 CPU1 (Cortex-M33)
 * `fw_rtos` Module Manager apps (RA8FW-1273 / RA8FW-2714).
 *
 * Composed after `libs/boards/ra8_board_ek_ra8d2/ld/linker_script_cpu1.ld`:
 * places `.fw_module` 1 KiB aligned in MRAM_CPU1 so the module's code
 * region satisfies MPU alignment, and defines
 * `g_ra8_ls_cpu1_mod_start` at its preamble byte.
 *
 * Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

SECTIONS
{
    .fw_module : ALIGN(1024)
    {
        g_ra8_ls_cpu1_mod_start = .;
        KEEP(*(.fw_module))
    } > MRAM_CPU1
}
