//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `wdt` peripheral register definitions and MMIO accessors.

pub const Ra8WdtAddr = usize;
pub const k_ra8_wdt_base_addr: Ra8WdtAddr = 0x40202600;
pub const k_ra8_wdt0_base_addr: Ra8WdtAddr = 0x40202600;
pub const k_ra8_wdt1_base_addr: Ra8WdtAddr = 0x40202700;

pub const Ra8WdtRefresh = u8;
pub const k_ra8_wdt_refresh_a: Ra8WdtRefresh = 0x00;
pub const k_ra8_wdt_refresh_b: Ra8WdtRefresh = 0xFF;

pub const Ra8WdtInstance = u8;
pub const k_ra8_wdt0: Ra8WdtInstance = 0;
pub const k_ra8_wdt1: Ra8WdtInstance = 1;
pub const k_ra8_wdt_instance_count: Ra8WdtInstance = 2;

pub const Ra8WdtWdtcrLayout = u16;
pub const k_ra8_wdt_mask_tops: Ra8WdtWdtcrLayout = 0x0003;
pub const k_ra8_wdt_mask_cks: Ra8WdtWdtcrLayout = 0x000F;
pub const k_ra8_wdt_mask_rpes: Ra8WdtWdtcrLayout = 0x0003;
pub const k_ra8_wdt_mask_rpss: Ra8WdtWdtcrLayout = 0x0003;
pub const k_ra8_wdt_shift_tops: Ra8WdtWdtcrLayout = 0;
pub const k_ra8_wdt_shift_cks: Ra8WdtWdtcrLayout = 4;
pub const k_ra8_wdt_shift_rpes: Ra8WdtWdtcrLayout = 8;
pub const k_ra8_wdt_shift_rpss: Ra8WdtWdtcrLayout = 12;

pub const Ra8WdtWdtsrLayout = u16;
pub const k_ra8_wdt_sr_cnt_mask: Ra8WdtWdtsrLayout = 0x3FFF;
pub const k_ra8_wdt_sr_undff: Ra8WdtWdtsrLayout = 0x4000;
pub const k_ra8_wdt_sr_refef: Ra8WdtWdtsrLayout = 0x8000;

pub const Ra8WdtWdtrcrLayout = u8;
pub const k_ra8_wdt_rcr_rstirqs: Ra8WdtWdtrcrLayout = 0x80;

pub const Ra8WdtWdtcstprLayout = u8;
pub const k_ra8_wdt_cstpr_slcstp: Ra8WdtWdtcstprLayout = 0x80;

pub const Ra8WdtCycles = u16;
pub const k_ra8_wdt_cycles_1024: Ra8WdtCycles = 1024;
pub const k_ra8_wdt_cycles_4096: Ra8WdtCycles = 4096;
pub const k_ra8_wdt_cycles_8192: Ra8WdtCycles = 8192;
pub const k_ra8_wdt_cycles_16384: Ra8WdtCycles = 16384;

pub const Ra8WdtDivValue = u16;
pub const k_ra8_wdt_div_value_4: Ra8WdtDivValue = 4;
pub const k_ra8_wdt_div_value_64: Ra8WdtDivValue = 64;
pub const k_ra8_wdt_div_value_128: Ra8WdtDivValue = 128;
pub const k_ra8_wdt_div_value_512: Ra8WdtDivValue = 512;
pub const k_ra8_wdt_div_value_2048: Ra8WdtDivValue = 2048;
pub const k_ra8_wdt_div_value_8192: Ra8WdtDivValue = 8192;

pub const Ra8WdtNmierLayout = u32;
pub const k_ra8_wdt_nmier_wdten_mask: Ra8WdtNmierLayout = 0x00000002;

pub const Ra8WdtOfsLayout = u32;
pub const k_ra8_wdt_ofs_shift_strt: Ra8WdtOfsLayout = 17;
pub const k_ra8_wdt_ofs_shift_tops: Ra8WdtOfsLayout = 18;
pub const k_ra8_wdt_ofs_shift_cks: Ra8WdtOfsLayout = 20;
pub const k_ra8_wdt_ofs_shift_rpes: Ra8WdtOfsLayout = 24;
pub const k_ra8_wdt_ofs_shift_rpss: Ra8WdtOfsLayout = 26;
pub const k_ra8_wdt_ofs_shift_rstirqs: Ra8WdtOfsLayout = 28;
pub const k_ra8_wdt_ofs_shift_stpctl: Ra8WdtOfsLayout = 30;
pub const k_ra8_wdt_ofs_mask_strt: Ra8WdtOfsLayout = 0x1;
pub const k_ra8_wdt_ofs_mask_tops: Ra8WdtOfsLayout = 0x3;
pub const k_ra8_wdt_ofs_mask_cks: Ra8WdtOfsLayout = 0xF;
pub const k_ra8_wdt_ofs_mask_rpes: Ra8WdtOfsLayout = 0x3;
pub const k_ra8_wdt_ofs_mask_rpss: Ra8WdtOfsLayout = 0x3;
pub const k_ra8_wdt_ofs_mask_rstirqs: Ra8WdtOfsLayout = 0x1;
pub const k_ra8_wdt_ofs_mask_stpctl: Ra8WdtOfsLayout = 0x1;
pub const k_ra8_wdt_ofs_field_mask: Ra8WdtOfsLayout = 0x5FFE0000;

pub const RWdtRegs = extern struct {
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

pub inline fn ra8_wdt() *volatile RWdtRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_wdt_base_addr)));
}

pub inline fn ra8_wdt_for(which: Ra8WdtInstance) *volatile RWdtRegs {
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

pub inline fn ra8_wdt_refresh_instance(which: Ra8WdtInstance) void {
    const w = ra8_wdt_for(which);
    w.WDTRR = k_ra8_wdt_refresh_a;
    w.WDTRR = k_ra8_wdt_refresh_b;
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_wdt_regs_t = RWdtRegs;
pub const ra8_wdt_instance_t = Ra8WdtInstance;
