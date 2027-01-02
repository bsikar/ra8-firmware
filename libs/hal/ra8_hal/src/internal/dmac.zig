//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DMAC channel driver logic (RA8FW-746), ported from the C driver. Register
//! access, MSTP and logging go through an `ops` value so host tests can run
//! the driver against in-memory register blocks. HUM chapter 17.

const dma = @import("dma.zig");

const Config = dma.Config;
pub const CallbackFn = *const fn (ctx: ?*anyopaque) void;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const hw_timeout: u16 = 0x203;
pub const out_of_range: u16 = 0x208;
pub const null_ptr: u16 = 0x504;

pub const dmac0_channel_count: u8 = 8;
pub const dmac1_channel_count: u8 = 8;
pub const channel_count: u8 = dmac0_channel_count + dmac1_channel_count;
pub const mstp_dmac0_dtc0: u16 = dma.mstp_dmac0_dtc0;
/// DMAC1/DTC1 MSTP ID: register A (0), bit 23 (MSTPA23).
pub const mstp_dmac1_dtc1: u16 = 23;

pub const dmac0_base: usize = 0x4000_A000;
pub const dmac1_base: usize = 0x4000_A400;
pub const channel_stride: usize = 0x40;
pub const dma0_shared_base: usize = 0x4000_A800;
pub const dma1_shared_base: usize = 0x4000_A880;
/// ICU.DELSR0..7 (0x4000_C280) and DELSR8..15 (0x4000_C2A0), HUM Ch 14.2.14.
pub const delsr0_base: usize = 0x4000_C280;
pub const delsr1_base: usize = 0x4000_C2A0;

pub fn isDmac1(channel: u8) bool {
    return channel >= dmac0_channel_count and channel < channel_count;
}

pub fn mstpIdForChannel(channel: u8) ?u16 {
    if (channel < dmac0_channel_count) return mstp_dmac0_dtc0;
    if (channel < channel_count) return mstp_dmac1_dtc1;
    return null;
}

pub fn channelAddr(channel: u8) ?usize {
    if (channel < dmac0_channel_count) {
        return dmac0_base + @as(usize, channel) * channel_stride;
    }
    if (channel < channel_count) {
        return dmac1_base + @as(usize, channel - dmac0_channel_count) * channel_stride;
    }
    return null;
}

pub fn dmastAddr(channel: u8) ?usize {
    if (channel < dmac0_channel_count) return dma0_shared_base;
    if (channel < channel_count) return dma1_shared_base;
    return null;
}

pub fn delsrAddr(channel: u8) ?usize {
    if (channel < dmac0_channel_count) {
        return delsr0_base + @as(usize, channel) * @sizeOf(u32);
    }
    if (channel < channel_count) {
        return delsr1_base + @as(usize, channel - dmac0_channel_count) * @sizeOf(u32);
    }
    return null;
}

/// Public enum values from ra8_dmac.
pub const width_word: u8 = 2;
pub const mode_normal: u8 = 0;
pub const mode_repeat: u8 = 1;
pub const mode_block: u8 = 2;
pub const mode_repeat_block: u8 = 3;
const area_dest: u8 = 0;
const area_src: u8 = 1;
pub const addr_decrement: u8 = 3;

/// Mirror of `RDmacChannelRegs`, one 0x40 stride.
pub const ChannelRegs = extern struct {
    dmsar: u32 = 0,
    dmdar: u32 = 0,
    dmcra: u32 = 0,
    dmcrb: u32 = 0,
    dmtmd: u16 = 0,
    _r0: u8 = 0,
    dmint: u8 = 0,
    dmamd: u16 = 0,
    _r1: u16 = 0,
    dmofr: u32 = 0,
    dmcnt: u8 = 0,
    dmreq: u8 = 0,
    dmsts: u8 = 0,
    _r2: u8 = 0,
    dmsrr: u32 = 0,
    dmdrr: u32 = 0,
    dmsbs: u32 = 0,
    dmdbs: u32 = 0,
    dmbwr: u8 = 0,
    _r3: u8 = 0,
    _r4: u16 = 0,
    _r5: [12]u8 = @splat(0),
};

comptime {
    if (@sizeOf(ChannelRegs) != 0x40) @compileError("ChannelRegs size");
    if (@offsetOf(ChannelRegs, "dmtmd") != 0x10) @compileError("DMTMD offset");
    if (@offsetOf(ChannelRegs, "dmint") != 0x13) @compileError("DMINT offset");
    if (@offsetOf(ChannelRegs, "dmamd") != 0x14) @compileError("DMAMD offset");
    if (@offsetOf(ChannelRegs, "dmofr") != 0x18) @compileError("DMOFR offset");
    if (@offsetOf(ChannelRegs, "dmcnt") != 0x1C) @compileError("DMCNT offset");
    if (@offsetOf(ChannelRegs, "dmsts") != 0x1E) @compileError("DMSTS offset");
    if (@offsetOf(ChannelRegs, "dmbwr") != 0x30) @compileError("DMBWR offset");
}

// Register field encodings.
const dmtmd_sz_pos = 8;
const dmtmd_dts_pos = 12;
const dmtmd_md_pos = 14;
const dts_none: u16 = 2;
const dmamd_dm_pos = 6;
const dmamd_sm_pos = 14;
const dmamd_dm_mask: u16 = 0x3 << dmamd_dm_pos;
const dmamd_sm_mask: u16 = 0x3 << dmamd_sm_pos;
const dmamd_increment: u16 = 2;
const dmint_rptie: u8 = 1 << 2;
const dmint_esie: u8 = 1 << 3;
const dmint_dtie: u8 = 1 << 4;
const dmcra_high_pos = 16;
const dmcra_mask: u32 = (0x3FF << dmcra_high_pos) | 0x3FF;
const dmcnt_dte: u8 = 1;
const dmreq_swreq: u8 = 1;
const dmsts_act: u8 = 1 << 7;
const dmast_dmst: u8 = 1;
/// Bounded poll budget for DMSTS.ACT == 0 before gating MSTP in stop()
/// (HUM Ch 17.2.14 DMCNT, Ch 17.2.16 DMSTS, R01UH1065EJ).
pub const stop_poll_limit: u32 = 100_000;

/// `modeDisablesDts`.
pub fn modeDisablesDts(normal_val: u32, repeat_block_val: u32, mode: u32) bool {
    return mode == normal_val or mode == repeat_block_val;
}

/// `dmintExtraIrq`.
pub fn dmintExtraIrq(irq_each: bool, repeat_block_val: u32, mode: u32) bool {
    return irq_each and mode != repeat_block_val;
}

/// DMTMD.SZ code; out-of-range widths fall back to byte like the C.
fn szCode(width: u8) u16 {
    return if (width <= width_word) width else 0;
}

/// DMTMD.MD code; the public enum matches the field encoding.
fn mdCode(mode: u8) u16 {
    return if (mode <= mode_repeat_block) mode else 0;
}

/// DMTMD.DTS code: none for normal and repeat-block, else the area.
fn dtsCode(mode: u8, area: u8) u16 {
    if (modeDisablesDts(mode_normal, mode_repeat_block, mode)) return dts_none;
    return switch (area) {
        area_dest => 0,
        area_src => 1,
        else => dts_none,
    };
}

/// DMAMD value with SM/DM set to increment as requested (HUM 17.2.12).
fn dmamdValue(src_inc: bool, dst_inc: bool) u16 {
    var v: u16 = 0;
    if (src_inc) v |= dmamd_increment << dmamd_sm_pos;
    if (dst_inc) v |= dmamd_increment << dmamd_dm_pos;
    return v;
}

/// DMTMD value for `cfg` (HUM 17.2.10).
fn dmtmdValue(cfg: *const Config) u16 {
    return (szCode(cfg.width) << dmtmd_sz_pos) |
        (mdCode(cfg.mode) << dmtmd_md_pos) |
        (dtsCode(cfg.mode, cfg.repeat_area) << dmtmd_dts_pos);
}

/// DMINT value for `cfg` (HUM 17.2.11).
fn dmintValue(cfg: *const Config) u8 {
    var v: u8 = 0;
    if (cfg.enable_dtie) v |= dmint_dtie;
    if (dmintExtraIrq(cfg.irq_each, mode_repeat_block, cfg.mode)) v |= dmint_rptie | dmint_esie;
    return v;
}

/// DMCRA value: count in both halves for the non-normal modes (HUM 17.2.8).
fn dmcraValue(cfg: *const Config) u32 {
    var v: u32 = cfg.count;
    if (cfg.mode != mode_normal) {
        v |= @as(u32, cfg.count) << dmcra_high_pos;
        v &= dmcra_mask;
    }
    return v;
}

fn validateCfg(cfg: *const Config) u16 {
    if (cfg.width > width_word) return invalid_arg;
    if (cfg.mode > mode_repeat_block) return invalid_arg;
    return ok;
}

/// Program every channel register in the HUM order, DTE and stale DMSTS cleared first.
fn programChannel(reg: *volatile ChannelRegs, cfg: *const Config) void {
    reg.dmcnt = 0;
    reg.dmsts = 0;
    reg.dmtmd = dmtmdValue(cfg);
    reg.dmamd = dmamdValue(cfg.src_inc, cfg.dst_inc);
    reg.dmsar = cfg.src;
    reg.dmdar = cfg.dst;
    reg.dmcra = dmcraValue(cfg);
    if (cfg.mode == mode_normal) {
        reg.dmcrb = 0;
    } else {
        const bc: u32 = cfg.block_count;
        reg.dmcrb = bc | (bc << dmcra_high_pos);
    }
    reg.dmofr = 0;
    reg.dmint = dmintValue(cfg);
}

/// DMTMD.DCTG = 01b: hardware event trigger via ICU.DELSRn (HUM Ch 17.2.10).
pub const dmtmd_dctg_hw: u16 = 1 << 0;
/// ICU.DELSRn.DELS[8:0] 9-bit ELC event link mask (HUM Ch 14.2.14).
pub const delsr_event_mask: u32 = 0x1FF;

/// `ra8_dmac_start` with optional ELC hardware trigger (`trigger == 0` -> software
/// trigger; `trigger != 0` -> routes `DELSR[ch]` and sets `DMTMD.DCTG = 01b`,
/// RA8FW-2212).
pub fn startWithTrigger(ops: anytype, channel: u8, cfg_opt: ?*const Config, trigger: u16) u16 {
    const cfg = cfg_opt orelse return ops.nullPtr("cfg must not be nullptr");
    const verr = validateCfg(cfg);
    if (verr != ok) return verr;
    const mstp_id = mstpIdForChannel(channel) orelse return out_of_range;
    const reg = ops.channel(channel) orelse return out_of_range;
    const mst_err = ops.mstpEnable(mstp_id);
    if (mst_err != ok) {
        ops.fail("dmac_start: mstp enable", mst_err);
        return mst_err;
    }
    programChannel(reg, cfg);
    const OpsT = switch (@typeInfo(@TypeOf(ops))) {
        .pointer => |p| p.child,
        else => @TypeOf(ops),
    };
    if (trigger != 0) {
        reg.dmtmd |= dmtmd_dctg_hw;
        if (@hasDecl(OpsT, "delsr")) {
            ops.delsr(channel).* = @as(u32, trigger) & delsr_event_mask;
        }
    } else if (@hasDecl(OpsT, "delsr")) {
        ops.delsr(channel).* = 0;
    }
    if (@hasDecl(OpsT, "dmastFor")) {
        ops.dmastFor(channel).* = dmast_dmst;
    } else {
        ops.dmast().* = dmast_dmst;
    }
    ops.dsb();
    reg.dmcnt = dmcnt_dte;
    ops.infoVal("dmac_start ch", channel);
    return ok;
}

/// `ra8_dmac_start`.
pub fn start(ops: anytype, channel: u8, cfg_opt: ?*const Config) u16 {
    return startWithTrigger(ops, channel, cfg_opt, 0);
}

/// `ra8_dmac_stop`: barrier, clear DTE, wait for DMSTS.ACT == 0 so no
/// in-flight bus transfer is truncated, clear DELSRn, then drop the MSTP
/// reference from start (HUM Ch 17.2.14 DMCNT, Ch 17.2.16 DMSTS, R01UH1065EJ).
pub fn stop(ops: anytype, channel: u8) u16 {
    const mstp_id = mstpIdForChannel(channel) orelse return out_of_range;
    const reg = ops.channel(channel) orelse return out_of_range;
    ops.dsb();
    reg.dmcnt = 0;
    const idle_err = waitIdle(ops, channel, stop_poll_limit);
    if (idle_err != ok) {
        ops.fail("dmac_stop: DMSTS.ACT timeout", idle_err);
        return idle_err;
    }
    const OpsT = switch (@typeInfo(@TypeOf(ops))) {
        .pointer => |p| p.child,
        else => @TypeOf(ops),
    };
    if (@hasDecl(OpsT, "delsr")) {
        ops.delsr(channel).* = 0;
    }
    return ops.mstpDisable(mstp_id);
}

/// Start a copy of `cfg` with `mode` forced; the caller's cfg is untouched.
pub fn startWithMode(ops: anytype, channel: u8, cfg_opt: ?*const Config, mode: u8) u16 {
    const cfg = cfg_opt orelse return ops.nullPtr("cfg must not be nullptr");
    var local = cfg.*;
    local.mode = mode;
    return start(ops, channel, &local);
}

/// `ra8_dmac_start_block`: block_count must be non-zero.
pub fn startBlock(ops: anytype, channel: u8, cfg_opt: ?*const Config) u16 {
    const cfg = cfg_opt orelse return ops.nullPtr("cfg must not be nullptr");
    if (cfg.block_count == 0) return invalid_arg;
    return startWithMode(ops, channel, cfg, mode_block);
}

/// `ra8_dmac_set_address_mode`: rewrite SM/DM, keep the other DMAMD bits.
pub fn setAddressMode(ops: anytype, channel: u8, src_mode: u8, dest_mode: u8) u16 {
    if (src_mode > addr_decrement or dest_mode > addr_decrement) return invalid_arg;
    const reg = ops.channel(channel) orelse return out_of_range;
    var v: u16 = reg.dmamd;
    v &= ~(dmamd_sm_mask | dmamd_dm_mask);
    v |= @as(u16, src_mode) << dmamd_sm_pos;
    v |= @as(u16, dest_mode) << dmamd_dm_pos;
    reg.dmamd = v;
    return ok;
}

/// `ra8_dmac_software_trigger` (HUM Ch 17.2.15 DMREQ, R01UH1065EJ).
pub fn softwareTrigger(ops: anytype, channel: u8) u16 {
    const reg = ops.channel(channel) orelse return out_of_range;
    ops.dsb();
    reg.dmreq = dmreq_swreq;
    return ok;
}

/// `ra8_dmac_is_active` (HUM 17.2.16 DMSTS.ACT).
pub fn isActive(ops: anytype, channel: u8, out: ?*bool) u16 {
    const out_active = out orelse return ops.nullPtr("out_active must not be nullptr");
    const reg = ops.channel(channel) orelse return out_of_range;
    out_active.* = (reg.dmsts & dmsts_act) != 0;
    return ok;
}

/// `ra8_dmac_wait_idle`: poll DMSTS.ACT up to `poll_limit` times.
pub fn waitIdle(ops: anytype, channel: u8, poll_limit: u32) u16 {
    const reg = ops.channel(channel) orelse return out_of_range;
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        if ((reg.dmsts & dmsts_act) == 0) return ok;
    }
    return hw_timeout;
}

const Slot = struct {
    full_fn: ?CallbackFn = null,
    full_ctx: ?*anyopaque = null,
    half_fn: ?CallbackFn = null,
    half_ctx: ?*anyopaque = null,
};

/// Per-channel DTIE (full) and RPTIE (half) user handlers across DMAC0 (0..7) and DMAC1 (8..15).
pub const Slots = struct {
    slots: [channel_count]Slot = @splat(.{}),

    pub fn attach(self: *Slots, channel: u8, half: bool, f: ?CallbackFn, ctx: ?*anyopaque) u16 {
        if (channel >= channel_count) return out_of_range;
        const s = &self.slots[channel];
        if (half) {
            s.half_ctx = ctx;
            s.half_fn = f;
        } else {
            s.full_ctx = ctx;
            s.full_fn = f;
        }
        return ok;
    }

    pub fn attachDmac0(self: *Slots, channel: u8, half: bool, f: ?CallbackFn, ctx: ?*anyopaque) u16 {
        if (channel >= dmac0_channel_count) return out_of_range;
        return self.attach(channel, half, f, ctx);
    }

    pub fn attachDmac1(self: *Slots, channel: u8, half: bool, f: ?CallbackFn, ctx: ?*anyopaque) u16 {
        if (!isDmac1(channel)) return out_of_range;
        return self.attach(channel, half, f, ctx);
    }

    pub fn dispatch(self: *const Slots, channel: u8, half: bool) void {
        if (channel >= channel_count) return;
        const s = self.slots[channel];
        const f = if (half) s.half_fn else s.full_fn;
        const ctx = if (half) s.half_ctx else s.full_ctx;
        if (f) |cb| cb(ctx);
    }

    pub fn dispatchDmac0(self: *const Slots, channel: u8, half: bool) void {
        if (channel >= dmac0_channel_count) return;
        self.dispatch(channel, half);
    }

    pub fn dispatchDmac1(self: *const Slots, channel: u8, half: bool) void {
        if (!isDmac1(channel)) return;
        self.dispatch(channel, half);
    }
};

const std = @import("std");
const dmac = @This();

const Fake = struct {
    regs: [dmac.channel_count]dmac.ChannelRegs = @splat(.{}),
    dmast_reg: u8 = 0,
    dmast1_reg: u8 = 0,
    mstp_on: u8 = 0,
    mstp_off: u8 = 0,
    last_mstp_on: u16 = 0,
    last_mstp_off: u16 = 0,
    mstp_err: u16 = dmac.ok,
    nulls: u8 = 0,
    fails: u8 = 0,
    infos: u8 = 0,
    dsb_calls: u32 = 0,
    dmcnt_at_dsb: u8 = 0xFF,
    dmreq_at_dsb: u8 = 0xFF,
    watch_ch: u8 = 0,

    pub fn channel(f: *Fake, ch: u8) ?*volatile dmac.ChannelRegs {
        if (ch >= dmac.channel_count) return null;
        return &f.regs[ch];
    }
    pub fn dmast(f: *Fake) *volatile u8 {
        return &f.dmast_reg;
    }
    pub fn dmastFor(f: *Fake, ch: u8) *volatile u8 {
        return if (dmac.isDmac1(ch)) &f.dmast1_reg else &f.dmast_reg;
    }
    pub fn mstpEnable(f: *Fake, id: u16) u16 {
        std.debug.assert(id == dmac.mstp_dmac0_dtc0 or id == dmac.mstp_dmac1_dtc1);
        f.last_mstp_on = id;
        f.mstp_on += 1;
        return f.mstp_err;
    }
    pub fn mstpDisable(f: *Fake, id: u16) u16 {
        std.debug.assert(id == dmac.mstp_dmac0_dtc0 or id == dmac.mstp_dmac1_dtc1);
        f.last_mstp_off = id;
        f.mstp_off += 1;
        return dmac.ok;
    }
    pub fn nullPtr(f: *Fake, _: [:0]const u8) u16 {
        f.nulls += 1;
        return dmac.null_ptr;
    }
    pub fn fail(f: *Fake, _: [:0]const u8, _: u16) void {
        f.fails += 1;
    }
    pub fn infoVal(f: *Fake, _: [:0]const u8, _: u32) void {
        f.infos += 1;
    }
    pub fn dsb(f: *Fake) void {
        f.dsb_calls += 1;
        f.dmcnt_at_dsb = f.regs[f.watch_ch].dmcnt;
        f.dmreq_at_dsb = f.regs[f.watch_ch].dmreq;
    }
};

const expectEqual = std.testing.expectEqual;

test "priv helpers match the C predicates" {
    try std.testing.expect(dmac.modeDisablesDts(0, 3, 0));
    try std.testing.expect(dmac.modeDisablesDts(0, 3, 3));
    try std.testing.expect(!dmac.modeDisablesDts(0, 3, 1));
    try std.testing.expect(dmac.dmintExtraIrq(true, 3, 1));
    try std.testing.expect(!dmac.dmintExtraIrq(true, 3, 3));
    try std.testing.expect(!dmac.dmintExtraIrq(false, 3, 1));
}

test "encoders: DMTMD, DMAMD, DMINT, DMCRA" {
    const rep = dmac.Config{ .width = 2, .mode = dmac.mode_repeat, .repeat_area = dmac.area_src, .count = 0x1234, .irq_each = true, .enable_dtie = true };
    // SZ=10b<<8, MD=01b<<14, DTS=01b<<12.
    try expectEqual(@as(u16, 0x0200 | 0x4000 | 0x1000), dmac.dmtmdValue(&rep));
    try expectEqual(dmac.dmint_dtie | dmac.dmint_rptie | dmac.dmint_esie, dmac.dmintValue(&rep));
    // Count in both halves, each masked to 10 bits.
    try expectEqual(@as(u32, 0x0234_0234), dmac.dmcraValue(&rep));
    const norm = dmac.Config{ .width = 0, .mode = dmac.mode_normal, .repeat_area = dmac.area_dest, .count = 0x1234 };
    // Normal mode forces DTS=10b and leaves DMCRA unmasked.
    try expectEqual(@as(u16, 0x2000), dmac.dmtmdValue(&norm));
    try expectEqual(@as(u32, 0x1234), dmac.dmcraValue(&norm));
    try expectEqual(@as(u8, 0), dmac.dmintValue(&norm));
    try expectEqual(@as(u16, 0x8080), dmac.dmamdValue(true, true));
    try expectEqual(@as(u16, 0x8000), dmac.dmamdValue(true, false));
}

test "start programs the channel, clears stale DMSTS, sets DMST and DTE" {
    var f = Fake{};
    f.regs[3].dmofr = 0xFFFF;
    f.regs[3].dmsts = 0x11; // stale DTIF + ESIF flags
    const cfg = dmac.Config{ .src = 0x2000_0000, .dst = 0x2000_1000, .count = 16, .width = 1, .src_inc = true, .dst_inc = true, .mode = dmac.mode_block, .block_count = 4, .enable_dtie = true };
    try expectEqual(dmac.ok, dmac.start(&f, 3, &cfg));
    const r = f.regs[3];
    try expectEqual(@as(u8, 0), r.dmsts);
    try expectEqual(@as(u32, 0x2000_0000), r.dmsar);
    try expectEqual(@as(u32, 0x2000_1000), r.dmdar);
    try expectEqual(@as(u32, 0x0010_0010), r.dmcra);
    try expectEqual(@as(u32, 0x0004_0004), r.dmcrb);
    try expectEqual(@as(u32, 0), r.dmofr);
    try expectEqual(dmac.dmtmdValue(&cfg), r.dmtmd);
    try expectEqual(@as(u16, 0x8080), r.dmamd);
    // irq_each is off, so only DTIE is set.
    try expectEqual(dmac.dmint_dtie, r.dmint);
    try expectEqual(dmac.dmcnt_dte, r.dmcnt);
    try expectEqual(dmac.dmast_dmst, f.dmast_reg);
    try expectEqual(@as(u8, 1), f.mstp_on);
    try expectEqual(@as(u8, 1), f.infos);
}

test "start normal mode zeroes DMCRB" {
    var f = Fake{};
    f.regs[0].dmcrb = 0xDEAD;
    const cfg = dmac.Config{ .count = 5, .block_count = 9 };
    try expectEqual(dmac.ok, dmac.start(&f, 0, &cfg));
    try expectEqual(@as(u32, 0), f.regs[0].dmcrb);
    try expectEqual(@as(u32, 5), f.regs[0].dmcra);
}

test "start rejects null, bad cfg and bad channel before touching MSTP" {
    var f = Fake{};
    try expectEqual(dmac.null_ptr, dmac.start(&f, 0, null));
    try expectEqual(@as(u8, 1), f.nulls);
    try expectEqual(dmac.invalid_arg, dmac.start(&f, 0, &dmac.Config{ .width = 3 }));
    try expectEqual(dmac.invalid_arg, dmac.start(&f, 0, &dmac.Config{ .mode = 4 }));
    try expectEqual(dmac.out_of_range, dmac.start(&f, 16, &dmac.Config{}));
    try expectEqual(@as(u8, 0), f.mstp_on);
}

test "start returns the MSTP error and leaves the channel alone" {
    var f = Fake{ .mstp_err = 0x201 };
    try expectEqual(@as(u16, 0x201), dmac.start(&f, 1, &dmac.Config{ .count = 7 }));
    try expectEqual(@as(u8, 1), f.fails);
    try expectEqual(@as(u32, 0), f.regs[1].dmcra);
    try expectEqual(@as(u8, 0), f.dmast_reg);
}

test "stop barriers, clears DTE, polls DMSTS.ACT == 0, and drops MSTP reference" {
    var f = Fake{ .watch_ch = 2 };
    f.regs[2].dmcnt = dmac.dmcnt_dte;
    try expectEqual(dmac.ok, dmac.stop(&f, 2));
    try expectEqual(@as(u32, 1), f.dsb_calls);
    try expectEqual(dmac.dmcnt_dte, f.dmcnt_at_dsb);
    try expectEqual(@as(u8, 0), f.regs[2].dmcnt);
    try expectEqual(@as(u8, 1), f.mstp_off);
    try expectEqual(dmac.out_of_range, dmac.stop(&f, 17));
    try expectEqual(@as(u8, 1), f.mstp_off);
}

test "stop refuses to gate MSTP and returns hw_timeout when DMSTS.ACT stays set" {
    var f = Fake{ .watch_ch = 3 };
    f.regs[3].dmcnt = dmac.dmcnt_dte;
    f.regs[3].dmsts = dmac.dmsts_act;
    try expectEqual(dmac.hw_timeout, dmac.stop(&f, 3));
    try expectEqual(@as(u8, 0), f.regs[3].dmcnt);
    try expectEqual(@as(u8, 0), f.mstp_off);
    try expectEqual(@as(u8, 1), f.fails);
}

test "start and softwareTrigger issue dsb before writing DMCNT/DMREQ" {
    var f = Fake{ .watch_ch = 1 };
    const cfg = dmac.Config{ .src = 0x2000_0000, .dst = 0x2000_0100, .count = 4 };
    try expectEqual(dmac.ok, dmac.start(&f, 1, &cfg));
    try expectEqual(@as(u32, 1), f.dsb_calls);
    try expectEqual(@as(u8, 0), f.dmcnt_at_dsb);
    try expectEqual(dmac.dmcnt_dte, f.regs[1].dmcnt);

    try expectEqual(dmac.ok, dmac.softwareTrigger(&f, 1));
    try expectEqual(@as(u32, 2), f.dsb_calls);
    try expectEqual(@as(u8, 0), f.dmreq_at_dsb);
    try expectEqual(dmac.dmreq_swreq, f.regs[1].dmreq);
}

test "start_repeat and start_block force the mode on a copy" {
    var f = Fake{};
    const cfg = dmac.Config{ .count = 3, .mode = dmac.mode_normal, .block_count = 2 };
    try expectEqual(dmac.ok, dmac.startWithMode(&f, 4, &cfg, dmac.mode_repeat));
    try expectEqual(dmac.mode_normal, cfg.mode);
    try expectEqual(@as(u16, 1) << 14, f.regs[4].dmtmd & 0xC000);
    try expectEqual(dmac.ok, dmac.startBlock(&f, 5, &cfg));
    try expectEqual(@as(u16, 2) << 14, f.regs[5].dmtmd & 0xC000);
    try expectEqual(dmac.invalid_arg, dmac.startBlock(&f, 5, &dmac.Config{ .block_count = 0 }));
    try expectEqual(dmac.null_ptr, dmac.startBlock(&f, 5, null));
    try expectEqual(dmac.null_ptr, dmac.startWithMode(&f, 5, null, dmac.mode_repeat));
}

test "set_address_mode rewrites SM/DM only" {
    var f = Fake{};
    f.regs[6].dmamd = 0xFFFF;
    try expectEqual(dmac.ok, dmac.setAddressMode(&f, 6, 3, 0));
    try expectEqual(@as(u16, 0xFF3F), f.regs[6].dmamd);
    try expectEqual(dmac.invalid_arg, dmac.setAddressMode(&f, 6, 4, 0));
    try expectEqual(dmac.invalid_arg, dmac.setAddressMode(&f, 6, 0, 4));
    try expectEqual(dmac.out_of_range, dmac.setAddressMode(&f, 16, 0, 0));
}

test "software trigger, is_active and wait_idle" {
    var f = Fake{};
    try expectEqual(dmac.ok, dmac.softwareTrigger(&f, 7));
    try expectEqual(dmac.dmreq_swreq, f.regs[7].dmreq);
    try expectEqual(dmac.out_of_range, dmac.softwareTrigger(&f, 16));
    var active = true;
    try expectEqual(dmac.ok, dmac.isActive(&f, 7, &active));
    try std.testing.expect(!active);
    f.regs[7].dmsts = dmac.dmsts_act;
    try expectEqual(dmac.ok, dmac.isActive(&f, 7, &active));
    try std.testing.expect(active);
    try expectEqual(dmac.null_ptr, dmac.isActive(&f, 7, null));
    try expectEqual(dmac.out_of_range, dmac.isActive(&f, 16, &active));
    try expectEqual(dmac.hw_timeout, dmac.waitIdle(&f, 7, 10));
    try expectEqual(dmac.hw_timeout, dmac.waitIdle(&f, 7, 0));
    f.regs[7].dmsts = 0x7F;
    try expectEqual(dmac.ok, dmac.waitIdle(&f, 7, 1));
    try expectEqual(dmac.out_of_range, dmac.waitIdle(&f, 16, 1));
}

var hits: [2]u32 = .{ 0, 0 };

fn onFull(ctx: ?*anyopaque) void {
    _ = ctx;
    hits[0] += 1;
}

fn onHalf(ctx: ?*anyopaque) void {
    const n: *u32 = @ptrCast(@alignCast(ctx.?));
    n.* += 1;
    hits[1] += 1;
}

test "callback slots attach and dispatch per channel" {
    var s = dmac.Slots{};
    var counter: u32 = 0;
    hits = .{ 0, 0 };
    try expectEqual(dmac.ok, s.attach(1, false, &onFull, null));
    try expectEqual(dmac.ok, s.attach(1, true, &onHalf, &counter));
    s.dispatch(1, false);
    s.dispatch(1, true);
    s.dispatch(2, false);
    s.dispatch(16, true);
    try expectEqual(@as(u32, 1), hits[0]);
    try expectEqual(@as(u32, 1), hits[1]);
    try expectEqual(@as(u32, 1), counter);
    try expectEqual(dmac.out_of_range, s.attach(16, false, &onFull, null));
    try expectEqual(dmac.ok, s.attach(1, false, null, null));
    s.dispatch(1, false);
    try expectEqual(@as(u32, 1), hits[0]);
}

test "channel register block layout" {
    try expectEqual(@as(usize, 0x40), @sizeOf(dmac.ChannelRegs));
    try expectEqual(@as(usize, 0x20), @offsetOf(dmac.ChannelRegs, "dmsrr"));
}

test "startWithTrigger routes DELSR and sets DMTMD.DCTG=1 before DTE (RA8FW-2212)" {
    const TriggerFake = struct {
        regs: [dmac.channel_count]dmac.ChannelRegs = @splat(.{}),
        delsr_regs: [dmac.channel_count]u32 = @splat(0),
        dmast_reg: u8 = 0,
        pub fn channel(self: *@This(), ch: u8) ?*volatile dmac.ChannelRegs {
            if (ch >= dmac.channel_count) return null;
            return &self.regs[ch];
        }
        pub fn delsr(self: *@This(), ch: u8) *volatile u32 {
            return &self.delsr_regs[ch];
        }
        pub fn dmast(self: *@This()) *volatile u8 {
            return &self.dmast_reg;
        }
        pub fn mstpEnable(_: *@This(), _: u16) u16 {
            return dmac.ok;
        }
        pub fn mstpDisable(_: *@This(), _: u16) u16 {
            return dmac.ok;
        }
        pub fn nullPtr(_: *@This(), _: [:0]const u8) u16 {
            return dmac.null_ptr;
        }
        pub fn fail(_: *@This(), _: [:0]const u8, _: u16) void {}
        pub fn infoVal(_: *@This(), _: [:0]const u8, _: u32) void {}
        pub fn dsb(_: *@This()) void {}
    };
    var f = TriggerFake{};
    const cfg = dma.Config{ .src = 0x2000_0000, .dst = 0x4000_0000, .count = 8, .width = 2, .enable_dtie = true };
    try std.testing.expectEqual(dmac.ok, dmac.startWithTrigger(&f, 2, &cfg, 0x0134));
    try std.testing.expectEqual(@as(u32, 0x0134), f.delsr_regs[2]);
    try std.testing.expect((f.regs[2].dmtmd & dmac.dmtmd_dctg_hw) != 0);
    try std.testing.expect((f.regs[2].dmint & 0x10) != 0);
    try std.testing.expectEqual(@as(u8, 1), f.regs[2].dmcnt);

    try std.testing.expectEqual(dmac.ok, dmac.stop(&f, 2));
    try std.testing.expectEqual(@as(u32, 0), f.delsr_regs[2]);
}

test "DMAC0 (0..7) and DMAC1 (8..15) exact register, DMAST, DELSR, and MSTP mapping" {
    try expectEqual(@as(?usize, 0x4000_A000), dmac.channelAddr(0));
    try expectEqual(@as(?usize, 0x4000_A1C0), dmac.channelAddr(7));
    try expectEqual(@as(?usize, 0x4000_A400), dmac.channelAddr(8));
    try expectEqual(@as(?usize, 0x4000_A480), dmac.channelAddr(10));
    try expectEqual(@as(?usize, 0x4000_A5C0), dmac.channelAddr(15));
    try expectEqual(@as(?usize, null), dmac.channelAddr(16));

    try expectEqual(@as(?usize, 0x4000_A800), dmac.dmastAddr(0));
    try expectEqual(@as(?usize, 0x4000_A800), dmac.dmastAddr(7));
    try expectEqual(@as(?usize, 0x4000_A880), dmac.dmastAddr(8));
    try expectEqual(@as(?usize, 0x4000_A880), dmac.dmastAddr(15));
    try expectEqual(@as(?usize, null), dmac.dmastAddr(16));

    try expectEqual(@as(?usize, 0x4000_C280), dmac.delsrAddr(0));
    try expectEqual(@as(?usize, 0x4000_C29C), dmac.delsrAddr(7));
    try expectEqual(@as(?usize, 0x4000_C2A0), dmac.delsrAddr(8));
    try expectEqual(@as(?usize, 0x4000_C2BC), dmac.delsrAddr(15));
    try expectEqual(@as(?usize, null), dmac.delsrAddr(16));

    try expectEqual(@as(?u16, dmac.mstp_dmac0_dtc0), dmac.mstpIdForChannel(0));
    try expectEqual(@as(?u16, dmac.mstp_dmac0_dtc0), dmac.mstpIdForChannel(7));
    try expectEqual(@as(?u16, dmac.mstp_dmac1_dtc1), dmac.mstpIdForChannel(8));
    try expectEqual(@as(?u16, dmac.mstp_dmac1_dtc1), dmac.mstpIdForChannel(15));
    try expectEqual(@as(?u16, null), dmac.mstpIdForChannel(16));
}

test "DMAC1 channels 8..15 route R_DMA1.DMAST, DELSR8..15, MSTPA23, and callbacks" {
    const DualFake = struct {
        regs: [dmac.channel_count]dmac.ChannelRegs = @splat(.{}),
        delsr_regs: [dmac.channel_count]u32 = @splat(0),
        dmast0_reg: u8 = 0,
        dmast1_reg: u8 = 0,
        mstp_enabled: u16 = 0,
        mstp_disabled: u16 = 0,
        pub fn channel(self: *@This(), ch: u8) ?*volatile dmac.ChannelRegs {
            if (ch >= dmac.channel_count) return null;
            return &self.regs[ch];
        }
        pub fn delsr(self: *@This(), ch: u8) *volatile u32 {
            return &self.delsr_regs[ch];
        }
        pub fn dmastFor(self: *@This(), ch: u8) *volatile u8 {
            return if (dmac.isDmac1(ch)) &self.dmast1_reg else &self.dmast0_reg;
        }
        pub fn mstpEnable(self: *@This(), id: u16) u16 {
            self.mstp_enabled = id;
            return dmac.ok;
        }
        pub fn mstpDisable(self: *@This(), id: u16) u16 {
            self.mstp_disabled = id;
            return dmac.ok;
        }
        pub fn nullPtr(_: *@This(), _: [:0]const u8) u16 {
            return dmac.null_ptr;
        }
        pub fn fail(_: *@This(), _: [:0]const u8, _: u16) void {}
        pub fn infoVal(_: *@This(), _: [:0]const u8, _: u32) void {}
        pub fn dsb(_: *@This()) void {}
    };

    var f = DualFake{};
    const cfg = dma.Config{
        .src = 0x2200_1000,
        .dst = 0x4025_D000,
        .count = 32,
        .width = 2,
        .src_inc = true,
        .dst_inc = false,
        .enable_dtie = true,
    };
    try expectEqual(dmac.ok, dmac.startWithTrigger(&f, 10, &cfg, 0x00BF));
    try expectEqual(dmac.mstp_dmac1_dtc1, f.mstp_enabled);
    try expectEqual(@as(u8, 0), f.dmast0_reg);
    try expectEqual(dmac.dmast_dmst, f.dmast1_reg);
    try expectEqual(@as(u32, 0x00BF), f.delsr_regs[10]);
    try expectEqual(dmac.dmcnt_dte, f.regs[10].dmcnt);

    try expectEqual(dmac.ok, dmac.stop(&f, 10));
    try expectEqual(dmac.mstp_dmac1_dtc1, f.mstp_disabled);
    try expectEqual(@as(u32, 0), f.delsr_regs[10]);
    try expectEqual(@as(u8, 0), f.regs[10].dmcnt);

    var slots = dmac.Slots{};
    hits = .{ 0, 0 };
    try expectEqual(dmac.ok, slots.attach(15, false, &onFull, null));
    slots.dispatch(15, false);
    try expectEqual(@as(u32, 1), hits[0]);
}
