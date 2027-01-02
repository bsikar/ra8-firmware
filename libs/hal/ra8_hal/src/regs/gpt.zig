//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `gpt` peripheral register definitions and MMIO accessors.

pub const Ra8GptAddr = usize;
pub const ra8_gpt0_base_addr: Ra8GptAddr = 0x40322000;
pub const ra8_gpt0_ns_base_addr: Ra8GptAddr = 0x50322000;
pub const ra8_gpt_gtclk_addr: Ra8GptAddr = 0x40323F10;
pub const ra8_gpt_gtclk_ns_addr: Ra8GptAddr = 0x50323F10;
pub const ra8_gpt_odc_base_addr: Ra8GptAddr = 0x40324000;
pub const ra8_gpt_odc_ns_base_addr: Ra8GptAddr = 0x50324000;
pub const ra8_gpt_ops_base_addr: Ra8GptAddr = 0x40323F00;
pub const ra8_gpt_ops_ns_base_addr: Ra8GptAddr = 0x50323F00;

pub const Ra8GptLimits = u16;
pub const ra8_gpt_channel_count: Ra8GptLimits = 14;
pub const ra8_gpt_channel_stride: Ra8GptLimits = 0x100;

pub const RGptChannelRegs = extern struct {
    GTWP: u32,
    GTSTR: u32,
    GTSTP: u32,
    GTCLR: u32,
    GTSSR: u32,
    GTPSR: u32,
    GTCSR: u32,
    GTUPSR: u32,
    GTDNSR: u32,
    GTICASR: u32,
    GTICBSR: u32,
    GTCR: u32,
    GTUDDTYC: u32,
    GTIOR: u32,
    GTINTAD: u32,
    GTST: u32,
    GTBER: u32,
    GTITC: u32,
    GTCNT: u32,
    GTCCR: [6]u32,
    GTPR: u32,
    GTPBR: u32,
    GTPDBR: u32,
    GTADTRA: u32,
    GTADTBRA: u32,
    GTADTDBRA: u32,
    GTADTRB: u32,
    GTADTBRB: u32,
    GTADTDBRB: u32,
    GTDTCR: u32,
    GTDVU: u32,
    GTDVD: u32,
    GTDBU: u32,
    GTDBD: u32,
    GTSOS: u32,
    GTSOTR: u32,
    GTADSMR: u32,
    GTEITC: u32,
    GTEITLI1: u32,
    GTEITLI2: u32,
    GTEITLB: u32,
    GTICLF: u32,
    GTPC: u32,
    GTADCMSC: u32,
    GTADCMSS: u32,
    _reserved0: [2]u32,
    GTSECSR: u32,
    GTSECR: u32,
    _reserved1: [2]u32,
    GTBER2: u32,
    GTOLBR: u32,
    _reserved2: u32,
    GTICCR: u32,
};

pub inline fn ra8_gpt(channel: u8) ?*volatile RGptChannelRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(ra8_gpt_channel_count))) return null;
    return @ptrFromInt((@as(usize, ra8_gpt0_base_addr + (channel) * @as(usize, @intCast(ra8_gpt_channel_stride)))));
}

/// GPT Output Phase Switching Control Register (`GPT_OPS` @ `0x4032_3F00`, HUM Ch 22.2.47, `RA8FW-2474`).
pub const RGptOpsRegs = extern struct {
    OPSCR: u32,
};

pub const opscr_uf: u32 = 1 << 0;
pub const opscr_vf: u32 = 1 << 1;
pub const opscr_wf: u32 = 1 << 2;
pub const opscr_en: u32 = 1 << 8;
pub const opscr_fb: u32 = 1 << 16;
pub const opscr_p: u32 = 1 << 17;
pub const opscr_n: u32 = 1 << 18;
pub const opscr_inv: u32 = 1 << 19;
pub const opscr_rv: u32 = 1 << 20;
pub const opscr_align: u32 = 1 << 21;
pub const opscr_grp_shift: u5 = 24;

/// GPT Output Delay Circuit (`GPT_ODC` @ `0x4032_4000`, 52 ps High-Res PWM DLL for GPT320..3, `RA8FW-2474`).
pub const RGptOdcRegs = extern struct {
    GTDLYCR: u16,
    GTDLYCR2: u16,
    _r0: [6]u16,
    GTDLYR: [8]u16, // Rising edge delay 0..31 steps (~52 ps/step) for GPT0..3 A/B
    _r1: [8]u16,
    GTDLYF: [8]u16, // Falling edge delay 0..31 steps (~52 ps/step) for GPT0..3 A/B
};

pub const gtdlycr_dllen: u16 = 1 << 0;
pub const gtdlycr_dlyrst: u16 = 1 << 1;
pub const gtdly_max_steps: u8 = 31;

pub inline fn ra8_gpt_ops() *volatile RGptOpsRegs {
    return @ptrFromInt(ra8_gpt_ops_base_addr);
}

pub inline fn ra8_gpt_odc() *volatile RGptOdcRegs {
    return @ptrFromInt(ra8_gpt_odc_base_addr);
}
