//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `wdt` peripheral register definitions and MMIO accessors.

pub const ra8_wdt_addr_t = usize;
pub const k_ra8_wdt_base_addr: ra8_wdt_addr_t = 0x40202600;
pub const k_ra8_wdt0_base_addr: ra8_wdt_addr_t = 0x40202600;
pub const k_ra8_wdt1_base_addr: ra8_wdt_addr_t = 0x40202700;

pub const ra8_wdt_refresh_t = u8;
pub const k_ra8_wdt_refresh_a: ra8_wdt_refresh_t = 0x00;
pub const k_ra8_wdt_refresh_b: ra8_wdt_refresh_t = 0xFF;

pub const ra8_wdt_instance_t = u8;
pub const k_ra8_wdt0: ra8_wdt_instance_t = 0;
pub const k_ra8_wdt1: ra8_wdt_instance_t = 1;
pub const k_ra8_wdt_instance_count: ra8_wdt_instance_t = 2;

pub const ra8_wdt_wdtcr_layout_t = u16;
pub const k_ra8_wdt_mask_tops: ra8_wdt_wdtcr_layout_t = 0x0003;
pub const k_ra8_wdt_mask_cks: ra8_wdt_wdtcr_layout_t = 0x000F;
pub const k_ra8_wdt_mask_rpes: ra8_wdt_wdtcr_layout_t = 0x0003;
pub const k_ra8_wdt_mask_rpss: ra8_wdt_wdtcr_layout_t = 0x0003;
pub const k_ra8_wdt_shift_tops: ra8_wdt_wdtcr_layout_t = 0;
pub const k_ra8_wdt_shift_cks: ra8_wdt_wdtcr_layout_t = 4;
pub const k_ra8_wdt_shift_rpes: ra8_wdt_wdtcr_layout_t = 8;
pub const k_ra8_wdt_shift_rpss: ra8_wdt_wdtcr_layout_t = 12;

pub const ra8_wdt_wdtsr_layout_t = u16;
pub const k_ra8_wdt_sr_cnt_mask: ra8_wdt_wdtsr_layout_t = 0x3FFF;
pub const k_ra8_wdt_sr_undff: ra8_wdt_wdtsr_layout_t = 0x4000;
pub const k_ra8_wdt_sr_refef: ra8_wdt_wdtsr_layout_t = 0x8000;

pub const ra8_wdt_wdtrcr_layout_t = u8;
pub const k_ra8_wdt_rcr_rstirqs: ra8_wdt_wdtrcr_layout_t = 0x80;

pub const ra8_wdt_wdtcstpr_layout_t = u8;
pub const k_ra8_wdt_cstpr_slcstp: ra8_wdt_wdtcstpr_layout_t = 0x80;

pub const ra8_wdt_cycles_t = u16;
pub const k_ra8_wdt_cycles_1024: ra8_wdt_cycles_t = 1024;
pub const k_ra8_wdt_cycles_4096: ra8_wdt_cycles_t = 4096;
pub const k_ra8_wdt_cycles_8192: ra8_wdt_cycles_t = 8192;
pub const k_ra8_wdt_cycles_16384: ra8_wdt_cycles_t = 16384;

pub const ra8_wdt_div_value_t = u16;
pub const k_ra8_wdt_div_value_4: ra8_wdt_div_value_t = 4;
pub const k_ra8_wdt_div_value_64: ra8_wdt_div_value_t = 64;
pub const k_ra8_wdt_div_value_128: ra8_wdt_div_value_t = 128;
pub const k_ra8_wdt_div_value_512: ra8_wdt_div_value_t = 512;
pub const k_ra8_wdt_div_value_2048: ra8_wdt_div_value_t = 2048;
pub const k_ra8_wdt_div_value_8192: ra8_wdt_div_value_t = 8192;

pub const ra8_wdt_nmier_layout_t = u32;
pub const k_ra8_wdt_nmier_wdten_mask: ra8_wdt_nmier_layout_t = 0x00000002;

pub const ra8_wdt_ofs_layout_t = u32;
pub const k_ra8_wdt_ofs_shift_strt: ra8_wdt_ofs_layout_t = 17;
pub const k_ra8_wdt_ofs_shift_tops: ra8_wdt_ofs_layout_t = 18;
pub const k_ra8_wdt_ofs_shift_cks: ra8_wdt_ofs_layout_t = 20;
pub const k_ra8_wdt_ofs_shift_rpes: ra8_wdt_ofs_layout_t = 24;
pub const k_ra8_wdt_ofs_shift_rpss: ra8_wdt_ofs_layout_t = 26;
pub const k_ra8_wdt_ofs_shift_rstirqs: ra8_wdt_ofs_layout_t = 28;
pub const k_ra8_wdt_ofs_shift_stpctl: ra8_wdt_ofs_layout_t = 30;
pub const k_ra8_wdt_ofs_mask_strt: ra8_wdt_ofs_layout_t = 0x1;
pub const k_ra8_wdt_ofs_mask_tops: ra8_wdt_ofs_layout_t = 0x3;
pub const k_ra8_wdt_ofs_mask_cks: ra8_wdt_ofs_layout_t = 0xF;
pub const k_ra8_wdt_ofs_mask_rpes: ra8_wdt_ofs_layout_t = 0x3;
pub const k_ra8_wdt_ofs_mask_rpss: ra8_wdt_ofs_layout_t = 0x3;
pub const k_ra8_wdt_ofs_mask_rstirqs: ra8_wdt_ofs_layout_t = 0x1;
pub const k_ra8_wdt_ofs_mask_stpctl: ra8_wdt_ofs_layout_t = 0x1;
pub const k_ra8_wdt_ofs_field_mask: ra8_wdt_ofs_layout_t = 0x5FFE0000;

pub const r_wdt_regs_t = extern struct {
    WDTRR: u8,
    _r0: u8,
    WDTCR: u16,
    WDTSR: u16,
    WDTRCR: u8,
    _r1: u8,
    WDTCSTPR: u8,
    _r2: u8,
    _r3: u16,
};

pub inline fn ra8_wdt() *volatile r_wdt_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_wdt_base_addr)));
}

pub inline fn ra8_wdt_for(which: ra8_wdt_instance_t) *volatile r_wdt_regs_t {
    return switch (which) {
        k_ra8_wdt0 => @ptrFromInt(k_ra8_wdt0_base_addr),
        k_ra8_wdt1 => @ptrFromInt(k_ra8_wdt1_base_addr),
        else => @ptrFromInt(k_ra8_wdt0_base_addr),
    };
}

pub inline fn ra8_wdt_refresh() void {
    const w = ra8_wdt();
    w.WDTRR = k_ra8_wdt_refresh_a;
    w.WDTRR = k_ra8_wdt_refresh_b;
}

pub inline fn ra8_wdt_refresh_instance(which: ra8_wdt_instance_t) void {
    const w = ra8_wdt_for(which);
    w.WDTRR = k_ra8_wdt_refresh_a;
    w.WDTRR = k_ra8_wdt_refresh_b;
}
