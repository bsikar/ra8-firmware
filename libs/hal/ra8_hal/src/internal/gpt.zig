//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! General PWM Timer (GPT) logic (RA8FW-801).
//! HUM Ch 22 (GTINTAD p 923-926, GTST p 926-932, GTCR/GTPR/GTCNT).
//! Every write sequence is bracketed by GTWP unlock and lock.

pub const codes = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const null_ptr: u16 = 0x504;
};

pub const base: usize = 0x40322000;
pub const stride: usize = 0x100;
pub const channel_count: u8 = 14;
pub const poeg_group_count: u8 = 4;
pub const gtclkcr: usize = 0x40323F10;
pub const gtclkcr_bpen: u32 = 0x1;

pub const off = struct {
    pub const gtwp: usize = 0x00;
    pub const gtstr: usize = 0x04;
    pub const gtstp: usize = 0x08;
    pub const gtupsr: usize = 0x1C;
    pub const gtdnsr: usize = 0x20;
    pub const gticasr: usize = 0x24;
    pub const gticbsr: usize = 0x28;
    pub const gtcr: usize = 0x2C;
    pub const gtior: usize = 0x34;
    pub const gtintad: usize = 0x38;
    pub const gtst: usize = 0x3C;
    pub const gtber: usize = 0x40;
    pub const gtcnt: usize = 0x48;
    pub const gtccr: usize = 0x4C;
    pub const gtpr: usize = 0x64;
    pub const gtpbr: usize = 0x68;
    pub const gtdtcr: usize = 0x88;
    pub const gtdvu: usize = 0x8C;
    pub const gtdvd: usize = 0x90;
};

/// GTCCR array index. Renesas orders the array A, B, C, E, D, F, so
/// index 3 is GTCCRE, the buffer for GTCCRB.
pub const ccr_a: u8 = 0;
pub const ccr_b: u8 = 1;
pub const ccr_c: u8 = 2;
const ccr_e: u8 = 3;

pub const gtwp_unlock: u32 = 0xA500;
pub const gtwp_lock: u32 = 0xA501;
pub const gtcr_cst: u32 = 0x1;
pub const gtst_mask: u32 = 0xC3;
/// Universal W0C flag bits in GTST (TCFA..TCFPU bits 7:0, ADTRAUF..ADTRBDF bits 19:16).
/// HUM Ch 22.2.16 pp 926-927.
pub const gtst_w0c_mask: u32 = 0x000F_00FF;
pub const gtber_ccra_single: u32 = 0x00010000;
pub const gtber_ccrb_single: u32 = 0x00040000;
pub const gtdtcr_tde: u32 = 0x1;
pub const cap_src_valid: u32 = 0x01FFFFFF;
pub const cnt_src_valid: u32 = 0x00FFFFFF;

/// GTINTAD POEG binding and output-disable request bits (HUM Ch 22.2.15 pp 923-926).
pub const gtintad_grp_shift: u5 = 24;
pub const gtintad_grp_mask: u32 = 0x0300_0000;
pub const gtintad_grpdte: u32 = 0x1000_0000;
pub const gtintad_grpabh: u32 = 0x2000_0000;
pub const gtintad_grpabl: u32 = 0x4000_0000;
pub const gtintad_req_mask: u32 = gtintad_grpdte | gtintad_grpabh | gtintad_grpabl;
/// GTIOR.OAE (bit 8) | GTIOR.OBE (bit 24): must both be 0 when changing GTINTAD.GRP.
pub const gtior_oe_mask: u32 = 0x0100_0100;

pub const status_ccra: u32 = 0x01;
pub const status_ccrb: u32 = 0x02;
pub const status_overflow: u32 = 0x40;
pub const status_underflow: u32 = 0x80;

pub const three_phase_count = 3;

/// MSTPCRE bits: GPT0..3 = 31..28, GPT4..9 share 27, GPT10..13 = 21..18.
pub const mstp_ids = [channel_count]u16{
    0x41F, 0x41E, 0x41D, 0x41C, 0x41B, 0x41B, 0x41B,
    0x41B, 0x41B, 0x41B, 0x415, 0x414, 0x413, 0x412,
};

pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) void;

/// Mirror of ra8_gpt_cfg_t.
pub const Cfg = extern struct {
    mode: u8 = 0,
    prescaler: u8 = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

/// Mirror of ra8_gpt_pwm_pin_cfg_t.
pub const PinCfg = extern struct {
    output_enable: bool = false,
    polarity: u8 = 0,
    stop_level: u8 = 0,
    disable_on_fault: u8 = 0,
};

/// Mirror of ra8_gpt_three_phase_cfg_t.
pub const ThreePhaseCfg = extern struct {
    channels: [three_phase_count]u8 = @splat(0),
    mode: u8 = 0,
    prescaler: u8 = 0,
    period_counts: u32 = 0,
    initial_duty_u: u32 = 0,
    initial_duty_v: u32 = 0,
    initial_duty_w: u32 = 0,
};

comptime {
    if (@sizeOf(Cfg) != 20 or @offsetOf(Cfg, "auto_start") != 16) @compileError("ra8_gpt_cfg_t layout");
    if (@sizeOf(PinCfg) != 4) @compileError("ra8_gpt_pwm_pin_cfg_t layout");
    if (@sizeOf(ThreePhaseCfg) != 24 or @offsetOf(ThreePhaseCfg, "period_counts") != 8) @compileError("ra8_gpt_three_phase_cfg_t layout");
}

pub fn regs(channel: u8) ?usize {
    if (channel >= channel_count) return null;
    return base + @as(usize, channel) * stride;
}

pub fn bit(channel: u8) u32 {
    return @as(u32, 1) << @intCast(channel);
}

pub fn gtcr(mode: u8, prescaler: u8) u32 {
    return (@as(u32, mode) << 16) | (@as(u32, prescaler) << 23);
}

pub fn ccr(index: u8) usize {
    return off.gtccr + @as(usize, index) * 4;
}

/// GTIOR pattern: 0x6 for active low (polarity 1), else 0x9.
pub fn pattern(polarity: u8) u32 {
    return if (polarity == 1) 0x6 else 0x9;
}

/// Re-pack one pin's GTIOR fields, leaving the other pin's untouched.
pub fn packGtior(current: u32, pin_b: bool, cfg: PinCfg) u32 {
    const p = pattern(cfg.polarity);
    const shift: u5 = if (pin_b) 16 else 0;
    const dflt: u5 = if (pin_b) 22 else 6;
    const oe: u32 = if (pin_b) 0x01000000 else 0x100;
    const df: u5 = if (pin_b) 25 else 9;
    const clear = (@as(u32, 0x1F) << shift) | (@as(u32, 1) << dflt) | oe | (@as(u32, 3) << df);
    var v = current & ~clear;
    v |= (p & 0x1F) << shift;
    v |= (@as(u32, cfg.stop_level) << dflt) & (@as(u32, 1) << dflt);
    if (cfg.output_enable) v |= oe;
    v |= (@as(u32, cfg.disable_on_fault) << df) & (@as(u32, 3) << df);
    return v;
}

/// Pack GTINTAD.GRP[1:0] and GRPDTE/GRPABH/GRPABL, preserving other bits.
pub fn packGtintadPoeg(current: u32, poeg_group: u8, req_flags: u32) u32 {
    const clear = gtintad_grp_mask | gtintad_req_mask;
    const grp = (@as(u32, poeg_group & 0x3) << gtintad_grp_shift);
    return (current & ~clear) | grp | (req_flags & gtintad_req_mask);
}

/// Bind a GPT channel to a POEG group (0..3) and output-disable request bits.
/// HUM Ch 22.2.15 p 926: GTIOR.OAE and GTIOR.OBE must both be 0.
pub fn bindPoegGroup(hw: anytype, r: usize, poeg_group: u8, req_flags: u32) u16 {
    if (poeg_group >= poeg_group_count) return codes.invalid_arg;
    if ((req_flags & ~gtintad_req_mask) != 0) return codes.invalid_arg;
    if ((hw.read32(r + off.gtior) & gtior_oe_mask) != 0) return codes.invalid_state;
    unlock(hw, r);
    const v = packGtintadPoeg(hw.read32(r + off.gtintad), poeg_group, req_flags);
    hw.write32(r + off.gtintad, v);
    lock(hw, r);
    return codes.ok;
}

pub fn unlock(hw: anytype, r: usize) void {
    hw.write32(r + off.gtwp, gtwp_unlock);
}

pub fn lock(hw: anytype, r: usize) void {
    hw.write32(r + off.gtwp, gtwp_lock);
}

pub fn orIn(hw: anytype, a: usize, v: u32) void {
    hw.write32(a, hw.read32(a) | v);
}

/// Stop counter, program GTPR and GTCNT while CST=0, then set CST=1 and GTSTR.
pub fn startFreeRun(hw: anytype, r: usize, channel: u8, period: u32) void {
    unlock(hw, r);
    hw.write32(r + off.gtstp, bit(channel));
    hw.write32(r + off.gtcr, 0);
    hw.write32(r + off.gtpr, period);
    hw.write32(r + off.gtcnt, 0);
    hw.write32(r + off.gtcr, gtcr_cst);
    hw.write32(r + off.gtstr, bit(channel));
    lock(hw, r);
}

pub fn initRegs(hw: anytype, r: usize, channel: u8, cfg: *const Cfg) void {
    unlock(hw, r);
    hw.write32(r + off.gtstp, bit(channel));
    hw.write32(r + off.gtcr, gtcr(cfg.mode, cfg.prescaler));
    hw.write32(r + off.gtpr, cfg.period);
    hw.write32(r + off.gtpbr, cfg.period);
    hw.write32(r + ccr(ccr_a), cfg.duty_a);
    hw.write32(r + ccr(ccr_b), cfg.duty_b);
    hw.write32(r + off.gtcnt, 0);
    if (cfg.auto_start) {
        orIn(hw, r + off.gtcr, gtcr_cst);
        hw.write32(r + off.gtstr, bit(channel));
    }
    lock(hw, r);
}

/// Unlock, write one register by offset, lock.
pub fn guarded(hw: anytype, r: usize, o: usize, v: u32) void {
    unlock(hw, r);
    hw.write32(r + o, v);
    lock(hw, r);
}

pub fn periodSet(hw: anytype, r: usize, period: u32) void {
    unlock(hw, r);
    hw.write32(r + off.gtpbr, period);
    if (hw.read32(r + off.gtcr) & gtcr_cst == 0) {
        hw.write32(r + off.gtpr, period);
        hw.write32(r + off.gtcnt, 0);
    }
    lock(hw, r);
}

/// Buffered duty: shadow register plus its GTBER single-buffer bit.
pub fn bufferedDuty(hw: anytype, r: usize, pin_b: bool, value: u32) void {
    unlock(hw, r);
    if (pin_b) {
        hw.write32(r + ccr(ccr_e), value);
        orIn(hw, r + off.gtber, gtber_ccrb_single);
    } else {
        hw.write32(r + ccr(ccr_c), value);
        orIn(hw, r + off.gtber, gtber_ccra_single);
    }
    lock(hw, r);
}

pub fn phaseDuty(hw: anytype, r: usize, duty: u32) void {
    unlock(hw, r);
    hw.write32(r + ccr(ccr_c), duty);
    hw.write32(r + ccr(ccr_e), duty);
    orIn(hw, r + off.gtber, gtber_ccra_single | gtber_ccrb_single);
    lock(hw, r);
}

pub fn deadTime(hw: anytype, r: usize, rising: u32, falling: u32) void {
    unlock(hw, r);
    hw.write32(r + off.gtdvu, rising);
    hw.write32(r + off.gtdvd, falling);
    hw.write32(r + off.gtdtcr, if (rising != 0 or falling != 0) gtdtcr_tde else 0);
    lock(hw, r);
}

/// GTST flags are W0C (HUM Ch 22.2.16 pp 926-927): write 0 only to the
/// targeted flag(s) and 1 to un-cleared W0C flags without an RMW race.
pub fn clearFlags(hw: anytype, r: usize, mask: u32) void {
    hw.write32(r + off.gtst, gtst_w0c_mask & ~mask);
}

const std = @import("std");
const gpt = @This();

const expectEqual = std.testing.expectEqual;

const Op = struct { addr: usize, val: u32 };

/// Register file for one channel window plus a write log.
const Fake = struct {
    mem: [64]u32 = @splat(0),
    ops: [32]Op = undefined,
    n: usize = 0,

    pub fn read32(self: *Fake, a: usize) u32 {
        return self.mem[a / 4];
    }
    pub fn write32(self: *Fake, a: usize, v: u32) void {
        self.mem[a / 4] = v;
        self.ops[self.n] = .{ .addr = a, .val = v };
        self.n += 1;
    }
};

fn expectOps(f: *const Fake, want: []const Op) !void {
    try expectEqual(want.len, f.n);
    for (want, f.ops[0..f.n]) |x, y| {
        try expectEqual(x.addr, y.addr);
        try expectEqual(x.val, y.val);
    }
}

const reg_off = gpt.off;
const op_unlock = Op{ .addr = reg_off.gtwp, .val = 0xA500 };
const op_lock = Op{ .addr = reg_off.gtwp, .val = 0xA501 };

test "error codes match hal_common status codes" {
    try expectEqual(@as(u16, 0), gpt.codes.ok);
    try expectEqual(@as(u16, 0x103), gpt.codes.invalid_arg);
    try expectEqual(@as(u16, 0x104), gpt.codes.invalid_state);
    try expectEqual(@as(u16, 0x504), gpt.codes.null_ptr);
}

test "channel map, bits and MSTP ids" {
    try expectEqual(@as(?usize, 0x40322000), gpt.regs(0));
    try expectEqual(@as(?usize, 0x40322D00), gpt.regs(13));
    try expectEqual(@as(?usize, null), gpt.regs(14));
    try expectEqual(@as(u32, 0x2000), gpt.bit(13));
    try expectEqual(@as(u16, 0x41F), gpt.mstp_ids[0]);
    try expectEqual(@as(u16, 0x41B), gpt.mstp_ids[9]);
    try expectEqual(@as(u16, 0x412), gpt.mstp_ids[13]);
    try expectEqual(@as(usize, 0x58), gpt.ccr(gpt.ccr_e));
}

test "GTCR compose" {
    try expectEqual(@as(u32, (4 << 16) | (5 << 23)), gpt.gtcr(4, 5));
    try expectEqual(@as(u32, 0), gpt.gtcr(0, 0));
}

test "GTIOR packing keeps the other pin" {
    const a = gpt.PinCfg{ .output_enable = true, .polarity = 0, .stop_level = 1, .disable_on_fault = 2 };
    try expectEqual(@as(u32, 0xFFFF0000 & ~@as(u32, 0) | 0x9 | 0x40 | 0x100 | 0x400), gpt.packGtior(0xFFFF0000, false, a));
    const b = gpt.PinCfg{ .output_enable = false, .polarity = 1, .stop_level = 0, .disable_on_fault = 3 };
    try expectEqual(@as(u32, 0x0000FFFF | (0x6 << 16) | 0x06000000), gpt.packGtior(0x0000FFFF | 0x015F0000, true, b));
    try expectEqual(@as(u32, 0x9), gpt.pattern(0));
    try expectEqual(@as(u32, 0x6), gpt.pattern(1));
}

test "GTINTAD POEG group binding programs GRP and enforces OAE/OBE==0" {
    var f = Fake{};
    f.mem[reg_off.gtintad / 4] = 0x0003_0100;
    try expectEqual(gpt.codes.ok, gpt.bindPoegGroup(&f, 0, 2, gpt.gtintad_grpdte | gpt.gtintad_grpabh));
    try expectOps(&f, &.{
        op_unlock,
        .{ .addr = reg_off.gtintad, .val = 0x3203_0100 },
        op_lock,
    });
    try expectEqual(gpt.codes.invalid_arg, gpt.bindPoegGroup(&f, 0, 4, 0));
    try expectEqual(gpt.codes.invalid_arg, gpt.bindPoegGroup(&f, 0, 0, 0x0000_0001));
    f.mem[reg_off.gtior / 4] = 0x0000_0100;
    try expectEqual(gpt.codes.invalid_state, gpt.bindPoegGroup(&f, 0, 1, 0));
    f.mem[reg_off.gtior / 4] = 0x0100_0000;
    try expectEqual(gpt.codes.invalid_state, gpt.bindPoegGroup(&f, 0, 1, 0));
}

test "free-run start writes GTPR and GTCNT before setting CST=1" {
    var f = Fake{};
    gpt.startFreeRun(&f, 0, 3, 1000);
    try expectOps(&f, &.{
        op_unlock,
        .{ .addr = reg_off.gtstp, .val = 8 },
        .{ .addr = reg_off.gtcr, .val = 0 },
        .{ .addr = reg_off.gtpr, .val = 1000 },
        .{ .addr = reg_off.gtcnt, .val = 0 },
        .{ .addr = reg_off.gtcr, .val = 1 },
        .{ .addr = reg_off.gtstr, .val = 8 },
        op_lock,
    });
}

test "init with and without auto start" {
    var f = Fake{};
    const cfg = gpt.Cfg{ .mode = 4, .prescaler = 2, .period = 500, .duty_a = 100, .duty_b = 200, .auto_start = false };
    gpt.initRegs(&f, 0, 1, &cfg);
    try expectOps(&f, &.{ op_unlock, .{ .addr = reg_off.gtstp, .val = 2 }, .{ .addr = reg_off.gtcr, .val = gpt.gtcr(4, 2) }, .{ .addr = reg_off.gtpr, .val = 500 }, .{ .addr = reg_off.gtpbr, .val = 500 }, .{ .addr = 0x4C, .val = 100 }, .{ .addr = 0x50, .val = 200 }, .{ .addr = reg_off.gtcnt, .val = 0 }, op_lock });
    var g = Fake{};
    var auto = cfg;
    auto.auto_start = true;
    gpt.initRegs(&g, 0, 1, &auto);
    try expectEqual(@as(usize, 11), g.n);
    try expectEqual(gpt.gtcr(4, 2) | 1, g.mem[reg_off.gtcr / 4]);
    try expectEqual(Op{ .addr = reg_off.gtstr, .val = 2 }, g.ops[9]);
}

test "period set writes GTPR only while stopped" {
    var f = Fake{};
    gpt.periodSet(&f, 0, 77);
    try expectOps(&f, &.{ op_unlock, .{ .addr = reg_off.gtpbr, .val = 77 }, .{ .addr = reg_off.gtpr, .val = 77 }, .{ .addr = reg_off.gtcnt, .val = 0 }, op_lock });
    var g = Fake{};
    g.mem[reg_off.gtcr / 4] = 1;
    gpt.periodSet(&g, 0, 77);
    try expectOps(&g, &.{ op_unlock, .{ .addr = reg_off.gtpbr, .val = 77 }, op_lock });
}

test "buffered duty and three-phase duty" {
    var f = Fake{};
    f.mem[reg_off.gtber / 4] = 0x1;
    gpt.bufferedDuty(&f, 0, false, 10);
    try expectOps(&f, &.{ op_unlock, .{ .addr = 0x54, .val = 10 }, .{ .addr = reg_off.gtber, .val = 0x10001 }, op_lock });
    var g = Fake{};
    gpt.bufferedDuty(&g, 0, true, 20);
    try expectOps(&g, &.{ op_unlock, .{ .addr = 0x58, .val = 20 }, .{ .addr = reg_off.gtber, .val = 0x40000 }, op_lock });
    var h = Fake{};
    gpt.phaseDuty(&h, 0, 30);
    try expectOps(&h, &.{ op_unlock, .{ .addr = 0x54, .val = 30 }, .{ .addr = 0x58, .val = 30 }, .{ .addr = reg_off.gtber, .val = 0x50000 }, op_lock });
}

test "dead time and race-free W0C status clear" {
    var f = Fake{};
    gpt.deadTime(&f, 0, 0, 0);
    try expectOps(&f, &.{ op_unlock, .{ .addr = reg_off.gtdvu, .val = 0 }, .{ .addr = reg_off.gtdvd, .val = 0 }, .{ .addr = reg_off.gtdtcr, .val = 0 }, op_lock });
    var g = Fake{};
    gpt.deadTime(&g, 0, 0, 5);
    try expectEqual(@as(u32, 1), g.mem[reg_off.gtdtcr / 4]);
    var h = Fake{};
    h.mem[reg_off.gtst / 4] = 0x0000_0041;
    gpt.clearFlags(&h, 0, 0x41);
    try expectOps(&h, &.{.{ .addr = reg_off.gtst, .val = gpt.gtst_w0c_mask & ~@as(u32, 0x41) }});
}

/// GPT_OPS (BLDC 3-phase output phase switching @ `0x4032_3F00`, `RA8FW-2474`).
pub const ops_base: usize = 0x4032_3F00;
pub const odc_base: usize = 0x4032_4000;
pub const odc_off_gtdlycr: usize = 0x00;
pub const odc_off_gtdlycr2: usize = 0x02;
pub const odc_off_gtdlyr0a: usize = 0x10;
pub const odc_off_gtdlyf0a: usize = 0x30;

pub const OpsCfg = struct {
    enable: bool = true,
    soft_phase_uvw: u3 = 0,
    use_hall_feedback: bool = false,
    positive_out: bool = true,
    negative_out: bool = true,
    invert: bool = false,
    reverse: bool = false,
    poeg_group: u2 = 0,
};

pub fn encodeOpscr(cfg: OpsCfg) u32 {
    var v: u32 = cfg.soft_phase_uvw;
    if (cfg.enable) v |= (1 << 8);
    if (!cfg.use_hall_feedback) v |= (1 << 16); // FB=1 selects software UVW
    if (cfg.positive_out) v |= (1 << 17);
    if (cfg.negative_out) v |= (1 << 18);
    if (cfg.invert) v |= (1 << 19);
    if (cfg.reverse) v |= (1 << 20);
    v |= (@as(u32, cfg.poeg_group) << 24);
    return v;
}

pub fn configureOps(hw: anytype, cfg: OpsCfg) void {
    hw.write32(ops_base, encodeOpscr(cfg));
}

pub fn readOpscr(hw: anytype) u32 {
    return hw.read32(ops_base);
}

/// Enable the 52 ps High-Resolution PWM DLL on GPT320..3 (`GPT_ODC`, `RA8FW-2474`).
pub fn hrPwmEnableDll(hw: anytype) void {
    hw.write16(odc_base + odc_off_gtdlycr, 0x0003); // DLLEN | DLYRST
    hw.write16(odc_base + odc_off_gtdlycr, 0x0001); // release DLYRST, keep DLLEN
}

/// Disable the High-Resolution PWM DLL on `GPT_ODC`.
pub fn hrPwmDisableDll(hw: anytype) void {
    hw.write16(odc_base + odc_off_gtdlycr, 0x0000);
}

/// Set rising/falling high-res PWM delay steps (0..31, ~52 ps/step) for channel 0..3 pin A(0)/B(1).
pub fn hrPwmSetDelay(hw: anytype, channel: u8, pin_b: bool, rise_steps: u8, fall_steps: u8) u16 {
    if (channel > 3 or rise_steps > 31 or fall_steps > 31) return codes.invalid_arg;
    const idx: usize = @as(usize, channel) * 2 + (if (pin_b) @as(usize, 1) else 0);
    hw.write16(odc_base + odc_off_gtdlyr0a + idx * 2, rise_steps);
    hw.write16(odc_base + odc_off_gtdlyf0a + idx * 2, fall_steps);
    return codes.ok;
}

test "RA8FW-2474: GPT_OPS 3-phase BLDC and 52 ps HR-PWM DLL wiring" {
    const std_t = @import("std");
    const Mock = struct {
        last32_addr: usize = 0,
        last32_val: u32 = 0,
        writes16: [8]struct { addr: usize, val: u16 } = undefined,
        n16: usize = 0,
        pub fn read32(self: *const @This(), a: usize) u32 {
            std_t.debug.assert(a == ops_base);
            return self.last32_val;
        }
        pub fn write32(self: *@This(), a: usize, v: u32) void {
            self.last32_addr = a;
            self.last32_val = v;
        }
        pub fn write16(self: *@This(), a: usize, v: u16) void {
            self.writes16[self.n16] = .{ .addr = a, .val = v };
            self.n16 += 1;
        }
    };
    var m = Mock{};
    configureOps(&m, .{ .soft_phase_uvw = 0b101, .poeg_group = 2 });
    try std_t.testing.expectEqual(ops_base, m.last32_addr);
    try std_t.testing.expectEqual(@as(u32, 0b101 | (1 << 8) | (1 << 16) | (1 << 17) | (1 << 18) | (2 << 24)), m.last32_val);

    hrPwmEnableDll(&m);
    try std_t.testing.expectEqual(codes.invalid_arg, hrPwmSetDelay(&m, 4, false, 10, 10));
    try std_t.testing.expectEqual(codes.invalid_arg, hrPwmSetDelay(&m, 0, false, 32, 10));
    try std_t.testing.expectEqual(codes.ok, hrPwmSetDelay(&m, 2, true, 12, 24));
    try std_t.testing.expectEqual(@as(usize, 4), m.n16);
    try std_t.testing.expectEqual(odc_base + odc_off_gtdlyr0a + 5 * 2, m.writes16[2].addr);
    try std_t.testing.expectEqual(@as(u16, 12), m.writes16[2].val);
    try std_t.testing.expectEqual(@as(u16, 24), m.writes16[3].val);
    try std_t.testing.expectEqual(m.last32_val, readOpscr(&m));
    hrPwmDisableDll(&m);
    try std_t.testing.expectEqual(@as(usize, 5), m.n16);
    try std_t.testing.expectEqual(odc_base + odc_off_gtdlycr, m.writes16[4].addr);
    try std_t.testing.expectEqual(@as(u16, 0), m.writes16[4].val);
}
