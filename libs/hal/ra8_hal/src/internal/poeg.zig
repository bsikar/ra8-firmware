//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! POEG port output enable for GPT (RA8FW-598). Pure: `regs` reaches a
//! group's POEGG register, `c` reaches module stop and logging, and the
//! per-group handler table is passed in as `slots`.
//! HUM Ch 21.2.1 "POEGGn" pp 872-873.

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_null_ptr: u16 = 0x504;

pub const base0: usize = 0x40212000;
pub const stride: usize = 0x100;
pub const group_count: u8 = 4;

pub const status_pidf: u32 = 0x0000_0001;
pub const status_iocf: u32 = 0x0000_0002;
pub const status_ovrf: u32 = 0x0000_0004;
pub const status_ostpf: u32 = status_ovrf;
pub const status_ssf: u32 = 0x0000_0008;
pub const status_st: u32 = 0x0001_0000;
pub const status_w0c: u32 = status_pidf | status_iocf | status_ovrf;
pub const status_all: u32 = status_w0c | status_ssf | status_st;

// HUM Ch 21.2.1 "POEGGn" pp 872-873:
// PIDE=b4, IOCE=b5, OSTPE=b6, CDRE0..3=b8..11, INV=b28, NFEN=b29, NFCS=b31:30.
const en_pide: u32 = 0x0000_0010;
pub const en_iocen: u32 = 0x0000_0020;
pub const en_osten: u32 = 0x0000_0040;
pub const en_cdre0: u32 = 0x0000_0100;
pub const en_cdre1: u32 = 0x0000_0200;
pub const en_cdre2: u32 = 0x0000_0400;
pub const en_cdre3: u32 = 0x0000_0800;
pub const cdre_shift: u5 = 8;
pub const cdre_mask: u32 = 0x0000_0F00;
pub const en_inv: u32 = 0x1000_0000;
pub const en_nfen: u32 = 0x2000_0000;
pub const nfcs_shift: u5 = 30;
pub const nfcs_mask: u32 = 0xC000_0000;

/// `ra8_poeg_cfg_t`.
pub const Cfg = extern struct {
    enable_pin: bool = false,
    enable_ioc: bool = false,
    enable_osc_stop: bool = false,
    invert_input: bool = false,
};

/// Extended POEG configuration adding ACMPHS0..3 trip (`CDRE0..3`) and
/// GTETRGn digital noise filter (`NFEN`, `NFCS[1:0]`).
/// HUM Ch 21.2.1 p 873: PIDE/IOCE/OSTPE/CDRE0..3 are write-once after reset.
pub const ExtCfg = extern struct {
    enable_pin: bool = false,
    enable_ioc: bool = false,
    enable_osc_stop: bool = false,
    invert_input: bool = false,
    acmphs_mask: u8 = 0,
    noise_filter_enable: bool = false,
    noise_filter_clk: u8 = 0,
};

/// `ra8_poeg_event_fn_t`.
pub const Handler = ?*const fn (?*anyopaque, u32) void;

pub const Slot = struct {
    handler: Handler = null,
    ctx: ?*anyopaque = null,
};

/// MSTPD14 group A down to MSTPD11 group D.
pub fn mstpId(group: u8) u16 {
    return (3 << 8) | @as(u16, 14 - group);
}

fn cfgToPoegg(cfg: Cfg) u32 {
    var v: u32 = 0;
    if (cfg.enable_pin) v |= en_pide;
    if (cfg.enable_ioc) v |= en_iocen;
    if (cfg.enable_osc_stop) v |= en_osten;
    if (cfg.invert_input) v |= en_inv;
    return v;
}

pub fn extCfgToPoegg(cfg: ExtCfg) ?u32 {
    if (cfg.acmphs_mask > 0x0F or cfg.noise_filter_clk > 3) return null;
    var v: u32 = 0;
    if (cfg.enable_pin) v |= en_pide;
    if (cfg.enable_ioc) v |= en_iocen;
    if (cfg.enable_osc_stop) v |= en_osten;
    v |= @as(u32, cfg.acmphs_mask) << cdre_shift;
    if (cfg.invert_input) v |= en_inv;
    if (cfg.noise_filter_enable) v |= en_nfen;
    v |= @as(u32, cfg.noise_filter_clk) << nfcs_shift;
    return v;
}

fn inRange(c: anytype, group: u8) bool {
    if (group < group_count) return true;
    c.err("group out of range");
    return false;
}

pub fn init(regs: anytype, c: anytype, group: u8, cfg: ?*const Cfg) u16 {
    const p = cfg orelse {
        c.err("cfg must not be nullptr");
        return err_null_ptr;
    };
    if (!inRange(c, group)) return err_invalid_arg;
    const err = c.mstpEnable(mstpId(group));
    if (err != ok) {
        c.fail("poeg_init: mstp enable", err);
        return err;
    }
    regs.write(group, cfgToPoegg(p.*));
    c.infoVal("init group", group);
    return ok;
}

/// Initialize POEG group with ACMPHS0..3 comparator trip (`CDRE0..3`) and
/// digital noise filter (`NFEN`/`NFCS[1:0]`) committed in one POEGG write.
pub fn initExt(regs: anytype, c: anytype, group: u8, cfg: ?*const ExtCfg) u16 {
    const p = cfg orelse {
        c.err("cfg must not be nullptr");
        return err_null_ptr;
    };
    if (!inRange(c, group)) return err_invalid_arg;
    const val = extCfgToPoegg(p.*) orelse return err_invalid_arg;
    const err = c.mstpEnable(mstpId(group));
    if (err != ok) {
        c.fail("poeg_init_ext: mstp enable", err);
        return err;
    }
    regs.write(group, val);
    c.infoVal("init group", group);
    return ok;
}

/// Update GTETRGn digital noise filter (`NFEN`/`NFCS[1:0]`) post-init while
/// preserving all W0C status flags (write 1 to PIDF/IOCF/OSTPF).
pub fn setNoiseFilter(regs: anytype, c: anytype, group: u8, enable: bool, clk_div: u8) u16 {
    if (!inRange(c, group)) return err_invalid_arg;
    if (clk_div > 3) return err_invalid_arg;
    const base_val = (regs.read(group) & ~(en_nfen | nfcs_mask | status_st)) | status_w0c;
    const nf_bits = (if (enable) en_nfen else @as(u32, 0)) | (@as(u32, clk_div) << nfcs_shift);
    regs.write(group, base_val | nf_bits);
    return ok;
}

pub fn deinit(regs: anytype, c: anytype, slots: []Slot, group: u8) u16 {
    if (!inRange(c, group)) return err_invalid_arg;
    regs.write(group, 0);
    slots[group] = .{};
    _ = c.mstpDisable(mstpId(group));
    return ok;
}

/// Assert software stop (`SSF=1`). Write 1 to W0C flags (PIDF/IOCF/OSTPF)
/// so a concurrent hardware fault flag is never wiped by the RMW.
pub fn triggerStop(regs: anytype, c: anytype, group: u8) u16 {
    if (!inRange(c, group)) return err_invalid_arg;
    regs.write(group, (regs.read(group) & ~status_st) | status_w0c | status_ssf);
    return ok;
}

pub fn getStatus(regs: anytype, c: anytype, group: u8, out: ?*u32) u16 {
    const p = out orelse {
        c.err("out_mask must not be nullptr");
        return err_null_ptr;
    };
    if (!inRange(c, group)) return err_invalid_arg;
    p.* = regs.read(group) & status_all;
    return ok;
}

/// Clear selected POEG status flags without wiping un-targeted W0C flags.
/// HUM Ch 21.2.1 p 873: PIDF/IOCF/OSTPF are W0C (write 1 to un-cleared
/// bits, 0 only to targeted bits); SSF is normal R/W.
pub fn clearStatus(regs: anytype, c: anytype, group: u8, mask: u32) u16 {
    if (!inRange(c, group)) return err_invalid_arg;
    const clear_bits = mask & (status_w0c | status_ssf);
    const keep_cfg_and_ssf = regs.read(group) & ~(status_w0c | status_st) & ~(clear_bits & status_ssf);
    const keep_w0c = status_w0c & ~clear_bits;
    regs.write(group, keep_cfg_and_ssf | keep_w0c);
    return ok;
}

pub fn attachHandler(slots: []Slot, group: u8, handler: Handler, ctx: ?*anyopaque) u16 {
    if (group >= group_count) return err_invalid_arg;
    slots[group] = .{ .handler = handler, .ctx = ctx };
    return ok;
}

pub fn enterStop(c: anytype, group: u8) u16 {
    if (group >= group_count) return err_invalid_arg;
    return c.mstpDisable(mstpId(group));
}

pub fn exitStop(c: anytype, group: u8) u16 {
    if (group >= group_count) return err_invalid_arg;
    return c.mstpEnable(mstpId(group));
}

/// ISR-safe: snapshot the latched status, then call the group's handler.
pub fn dispatch(regs: anytype, slots: []const Slot, group: u8) void {
    if (group >= group_count) return;
    const mask = regs.read(group) & status_all;
    if (slots[group].handler) |f| f(slots[group].ctx, mask);
}

const std = @import("std");
const poeg = @This();

const Regs = struct {
    poegg: [poeg.group_count]u32 = .{ 0, 0, 0, 0 },
    writes: u32 = 0,

    pub fn read(self: *Regs, group: u8) u32 {
        return self.poegg[group];
    }
    pub fn write(self: *Regs, group: u8, v: u32) void {
        self.poegg[group] = v;
        self.writes += 1;
    }
};

const Svc = struct {
    enable_err: u16 = 0,
    enabled: u16 = 0,
    disabled: u16 = 0,
    last: [:0]const u8 = "",
    info_val: u32 = 0xFF,

    pub fn mstpEnable(self: *Svc, id: u16) u16 {
        self.enabled = id;
        return self.enable_err;
    }
    pub fn mstpDisable(self: *Svc, id: u16) u16 {
        self.disabled = id;
        return 0x0BAD;
    }
    pub fn infoVal(self: *Svc, _: [:0]const u8, v: u32) void {
        self.info_val = v;
    }
    pub fn err(self: *Svc, msg: [:0]const u8) void {
        self.last = msg;
    }
    pub fn fail(self: *Svc, msg: [:0]const u8, _: u16) void {
        self.last = msg;
    }
};

const all_on: poeg.Cfg = .{ .enable_pin = true, .enable_ioc = true, .enable_osc_stop = true, .invert_input = true };

test "mstp ids follow MSTPD14 down to MSTPD11" {
    try std.testing.expectEqual(@as(u16, 0x030E), poeg.mstpId(0));
    try std.testing.expectEqual(@as(u16, 0x030B), poeg.mstpId(3));
}

test "cfg maps each flag to its POEGG enable bit" {
    try std.testing.expectEqual(@as(u32, 0x1000_0070), poeg.cfgToPoegg(all_on));
    const pin_only: poeg.Cfg = .{ .enable_pin = true, .enable_ioc = false, .enable_osc_stop = false, .invert_input = false };
    try std.testing.expectEqual(poeg.en_pide, poeg.cfgToPoegg(pin_only));
    try std.testing.expectEqual(@as(usize, 4), @sizeOf(poeg.Cfg));
}

test "initExt programs CDRE0..3 ACMPHS trip and noise filter in one write" {
    var r = Regs{};
    var c = Svc{};
    const ext: poeg.ExtCfg = .{
        .enable_pin = true,
        .enable_ioc = true,
        .enable_osc_stop = false,
        .invert_input = true,
        .acmphs_mask = 0x0A,
        .noise_filter_enable = true,
        .noise_filter_clk = 2,
    };
    try std.testing.expectEqual(poeg.ok, poeg.initExt(&r, &c, 1, &ext));
    try std.testing.expectEqual(@as(u32, 1), r.writes);
    try std.testing.expectEqual(@as(u32, 0xB000_0A30), r.poegg[1]);

    const bad_cdre: poeg.ExtCfg = .{ .acmphs_mask = 0x10 };
    const bad_clk: poeg.ExtCfg = .{ .noise_filter_clk = 4 };
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.initExt(&r, &c, 1, &bad_cdre));
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.initExt(&r, &c, 1, &bad_clk));
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.initExt(&r, &c, 4, &ext));
    try std.testing.expectEqual(poeg.err_null_ptr, poeg.initExt(&r, &c, 0, null));
}

test "setNoiseFilter preserves W0C flags and updates NFEN/NFCS" {
    var r = Regs{ .poegg = .{ 0x1001_0530, 0, 0, 0 } };
    var c = Svc{};
    try std.testing.expectEqual(poeg.ok, poeg.setNoiseFilter(&r, &c, 0, true, 3));
    try std.testing.expectEqual(@as(u32, 0xF000_0537), r.poegg[0]);
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.setNoiseFilter(&r, &c, 0, true, 4));
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.setNoiseFilter(&r, &c, 4, false, 0));
}

test "init enables the module and writes POEGG" {
    var r = Regs{};
    var c = Svc{};
    try std.testing.expectEqual(poeg.ok, poeg.init(&r, &c, 2, &all_on));
    try std.testing.expectEqual(poeg.mstpId(2), c.enabled);
    try std.testing.expectEqual(@as(u32, 0x1000_0070), r.poegg[2]);
    try std.testing.expectEqual(@as(u32, 2), c.info_val);
}

test "init rejects a null cfg before the group, and a bad group with err_invalid_arg" {
    var r = Regs{};
    var c = Svc{};
    try std.testing.expectEqual(poeg.err_null_ptr, poeg.init(&r, &c, 9, null));
    try std.testing.expectEqualStrings("cfg must not be nullptr", c.last);
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.init(&r, &c, 4, &all_on));
    try std.testing.expectEqualStrings("group out of range", c.last);
    try std.testing.expectEqual(@as(u32, 0), r.writes);
}

test "init returns the mstp error and leaves POEGG alone" {
    var r = Regs{};
    var c = Svc{ .enable_err = 0x201 };
    try std.testing.expectEqual(@as(u16, 0x201), poeg.init(&r, &c, 0, &all_on));
    try std.testing.expectEqual(@as(u32, 0), r.writes);
}

test "deinit clears POEGG and the slot and ignores the mstp result" {
    var r = Regs{ .poegg = .{ 0, 0x1000_0070, 0, 0 } };
    var c = Svc{};
    var slots: [poeg.group_count]poeg.Slot = @splat(.{});
    var dummy: u8 = 0;
    slots[1].ctx = &dummy;
    try std.testing.expectEqual(poeg.ok, poeg.deinit(&r, &c, &slots, 1));
    try std.testing.expectEqual(@as(u32, 0), r.poegg[1]);
    try std.testing.expect(slots[1].ctx == null);
    try std.testing.expectEqual(poeg.mstpId(1), c.disabled);
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.deinit(&r, &c, &slots, 4));
}

test "trigger stop sets SSF, preserves enables, and writes 1s to W0C bits" {
    var r = Regs{ .poegg = .{ 0x0001_0010, 0, 0, 0 } };
    var c = Svc{};
    try std.testing.expectEqual(poeg.ok, poeg.triggerStop(&r, &c, 0));
    try std.testing.expectEqual(@as(u32, 0x0000_001F), r.poegg[0]);
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.triggerStop(&r, &c, 4));
}

test "get status masks to the status bits and rejects bad group with err_invalid_arg" {
    var r = Regs{ .poegg = .{ 0, 0, 0, 0x1001_007F } };
    var c = Svc{};
    var out: u32 = 0;
    try std.testing.expectEqual(poeg.ok, poeg.getStatus(&r, &c, 3, &out));
    try std.testing.expectEqual(@as(u32, 0x0001_000F), out);
    try std.testing.expectEqual(poeg.err_null_ptr, poeg.getStatus(&r, &c, 3, null));
    try std.testing.expectEqualStrings("out_mask must not be nullptr", c.last);
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.getStatus(&r, &c, 4, &out));
}

test "clear status writes 0 only to targeted bits and 1 to un-cleared W0C bits" {
    var r = Regs{ .poegg = .{ 0x1001_0078, 0, 0, 0 } };
    var c = Svc{};
    try std.testing.expectEqual(poeg.ok, poeg.clearStatus(&r, &c, 0, 0xFFFF_FFF3));
    try std.testing.expectEqual(@as(u32, 0x1000_007C), r.poegg[0]);
    try std.testing.expectEqual(poeg.ok, poeg.clearStatus(&r, &c, 0, poeg.status_ssf));
    try std.testing.expectEqual(@as(u32, 0x1000_0077), r.poegg[0]);
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.clearStatus(&r, &c, 4, 1));
}

test "stop entry and exit toggle module stop, range checked" {
    var c = Svc{};
    try std.testing.expectEqual(@as(u16, 0x0BAD), poeg.enterStop(&c, 3));
    try std.testing.expectEqual(poeg.mstpId(3), c.disabled);
    try std.testing.expectEqual(poeg.ok, poeg.exitStop(&c, 0));
    try std.testing.expectEqual(poeg.mstpId(0), c.enabled);
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.enterStop(&c, 4));
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.exitStop(&c, 4));
}

var seen_mask: u32 = 0;
var seen_ctx: ?*anyopaque = null;
fn record(ctx: ?*anyopaque, mask: u32) void {
    seen_ctx = ctx;
    seen_mask = mask;
}

test "dispatch hands the latched status to the attached handler" {
    var r = Regs{ .poegg = .{ 0, 0, 0x1001_0079, 0 } };
    var slots: [poeg.group_count]poeg.Slot = @splat(.{});
    var token: u8 = 7;
    try std.testing.expectEqual(poeg.ok, poeg.attachHandler(&slots, 2, record, &token));
    try std.testing.expectEqual(poeg.err_invalid_arg, poeg.attachHandler(&slots, 4, record, null));
    poeg.dispatch(&r, &slots, 2);
    try std.testing.expectEqual(@as(u32, 0x0001_0009), seen_mask);
    try std.testing.expect(seen_ctx == @as(?*anyopaque, &token));
    seen_mask = 0;
    poeg.dispatch(&r, &slots, 1);
    poeg.dispatch(&r, &slots, 4);
    try std.testing.expectEqual(@as(u32, 0), seen_mask);
}
