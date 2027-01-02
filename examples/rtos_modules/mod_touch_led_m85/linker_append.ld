/*
 * mod_touch_led_m85: where the packed `.fwapp` sits (RA8FW-1262).
 *
 * The image carries the touch-to-LED module's signed `.fwapp` in MRAM: a
 * fixed, 1 KiB-aligned home and symbols naming its first and one-past-last
 * bytes, so the manager copies the whole blob out to SRAM before admitting
 * it. Same shape as mod_manager_ra8p1's `.fw_module` home.
 *
 * Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

SECTIONS
{
    .fw_module : ALIGN(1024)
    {
        g_ra8_ls_fw_module_start = .;
        KEEP(*(.fw_module))
        g_ra8_ls_fw_module_end = .;
    } > MRAM
}
