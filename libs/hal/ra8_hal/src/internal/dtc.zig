//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DTC driver (RA8FW-588). Pure: the DTC0 register block
//! comes in through a `regs` value (read/write by offset and width) and
//! MSTP, cache clean, ICU DTCE routing and logging through an `ops` value.
//! HUM Ch 18 "Data Transfer Controller" p 786..799.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const null_ptr: u16 = 0x504;

pub const base_addr: usize = 0x4000_AC00;
pub const dtc0_base_addr: usize = 0x4000_AC00;
/// CPU1 DTC1 control register base (`RA8FW-2471`).
pub const dtc1_base_addr: usize = 0x4000_AC80;
pub const unit_count: u8 = 2;

pub const off_cr: usize = 0x00; // DTCCR, u8
const off_vbr: usize = 0x04; // DTCVBR, u32 (Non-secure alias)
pub const off_st: usize = 0x0C; // DTCST, u8
pub const off_sts: usize = 0x0E; // DTCSTS, u16
const off_vbr_sec: usize = 0x14; // DTCVBR_SEC, u32

const cr_rrs_disable: u8 = 0x08;
const cr_rrs_enable: u8 = 0x18;
const st_start: u8 = 0x01;
/// MSTPA22, shared by DMAC0 and DTC0 (ra8_mstp keeps the ref count).
pub const mstp_dmac0_dtc0: u16 = 22;
/// MSTPA23, shared by DMAC1 and DTC1 (CPU1).
pub const mstp_dmac1_dtc1: u16 = 23;

pub fn baseAddrFor(unit: u8) ?usize {
    return switch (unit) {
        0 => dtc0_base_addr,
        1 => dtc1_base_addr,
        else => null,
    };
}

pub fn mstpIdFor(unit: u8) ?u16 {
    return switch (unit) {
        0 => mstp_dmac0_dtc0,
        1 => mstp_dmac1_dtc1,
        else => null,
    };
}

pub const ti_size: u32 = 16;
pub const ti_align: usize = 16;
pub const table_align: u32 = 1024;
pub const vector_entries: u16 = 96;
pub const block_units_max: u16 = 256;

pub const mode_normal: u8 = 0;
pub const mode_block: u8 = 2;
pub const unit_byte: u8 = 0;
pub const unit_half: u8 = 1;
pub const unit_word: u8 = 2;
pub const addr_fixed: u8 = 0;
pub const addr_inc: u8 = 2;

/// `RDtcXferInfo`: one 16-byte transfer-information block.
pub const Ti = extern struct { mr: u32 = 0, sar: u32 = 0, dar: u32 = 0, crb: u16 = 0, cra: u16 = 0 };

/// `ra8_dtc_xfer_cfg_t`.
pub const Cfg = extern struct {
    src: ?*const anyopaque = null,
    dst: ?*anyopaque = null,
    src_mode: u8 = 0,
    dst_mode: u8 = 0,
    unit: u8 = 0,
    mode: u8 = 0,
    unit_count: u16 = 0,
    block_count: u16 = 0,
};

pub const EventFn = *const fn (ctx: ?*anyopaque, status: u16) void;

fn modeValid(m: u8) bool {
    return m == mode_normal or m == mode_block;
}

fn unitValid(u: u8) bool {
    return u == unit_byte or u == unit_half or u == unit_word;
}

fn addrValid(a: u8) bool {
    return a == addr_fixed or a == addr_inc;
}

fn addr32(p: anytype) u32 {
    return @truncate(@intFromPtr(p));
}

/// CRA/CRB for the transfer mode, or null when the counts don't fit it.
/// Block mode: CRAH = CRAL = block size, 256 encoded as 0 (HUM p 790).
fn counts(cfg: *const Cfg) ?[2]u16 {
    if (cfg.mode == mode_block) {
        if (cfg.unit_count == 0 or cfg.unit_count > block_units_max or cfg.block_count == 0) return null;
        const size8: u16 = cfg.unit_count & 0xFF;
        return .{ (size8 << 8) | size8, cfg.block_count };
    }
    if (cfg.unit_count == 0 or cfg.block_count != 0) return null;
    return .{ cfg.unit_count, 0 };
}

/// Fills a TI block from `cfg`; MRC stays 0 (no chained transfer).
pub fn describe(ops: anytype, cfg_in: ?*const Cfg, ti_in: ?*Ti) u16 {
    const cfg = cfg_in orelse return ops.nullPtr("cfg must not be nullptr");
    const ti = ti_in orelse return ops.nullPtr("out_ti must not be nullptr");
    const src = cfg.src orelse return ops.nullPtr("cfg->src must not be nullptr");
    const dst = cfg.dst orelse return ops.nullPtr("cfg->dst must not be nullptr");
    if (!modeValid(cfg.mode) or !unitValid(cfg.unit) or !addrValid(cfg.src_mode) or !addrValid(cfg.dst_mode)) {
        ops.logError("describe: unsupported mode/unit/address encoding");
        return invalid_arg;
    }
    const cr = counts(cfg) orelse {
        if (cfg.mode == mode_block) {
            ops.logError("describe: block counts out of range");
        } else {
            ops.logError("describe: normal mode wants a unit count and no block count");
        }
        return invalid_arg;
    };
    const mra: u32 = (@as(u32, cfg.mode & 3) << 6) | (@as(u32, cfg.unit & 3) << 4) | (@as(u32, cfg.src_mode & 3) << 2);
    const mrb: u32 = @as(u32, cfg.dst_mode & 3) << 2;
    ti.mr = (mra << 24) | (mrb << 16);
    ti.sar = addr32(src);
    ti.dar = addr32(dst);
    ti.crb = cr[1];
    ti.cra = cr[0];
    return ok;
}

pub const State = struct {
    unit: u8 = 0,
    handler: ?EventFn = null,
    ctx: ?*anyopaque = null,
    vector_base: ?*anyopaque = null,

    /// Both vector bases are written: a secure engine reads DTCVBR_SEC and
    /// drops secure writes to the Non-secure DTCVBR alias (HUM p 789).
    pub fn init(s: *State, regs: anytype, ops: anytype, base_in: ?*anyopaque) u16 {
        const base = base_in orelse return ops.nullPtr("vector_base must not be nullptr");
        const mstp_id = mstpIdFor(s.unit) orelse return invalid_arg;
        const e = ops.mstpEnable(mstp_id);
        if (e != ok) {
            ops.fail("dtc_init: mstp enable", e);
            return e;
        }
        regs.write8(off_cr, 0);
        regs.write32(off_vbr, addr32(base));
        regs.write32(off_vbr_sec, addr32(base));
        regs.write8(off_st, 0);
        s.vector_base = base;
        ops.logInfo("dtc_init");
        return ok;
    }

    pub fn deinit(s: *State, regs: anytype, ops: anytype) u16 {
        const unit = s.unit;
        const mstp_id = mstpIdFor(unit) orelse return invalid_arg;
        regs.write8(off_st, 0);
        regs.write8(off_cr, 0);
        regs.write32(off_vbr, 0);
        regs.write32(off_vbr_sec, 0);
        s.* = .{ .unit = unit };
        return ops.mstpDisable(mstp_id);
    }

    /// Cleans the vector table so the engine sees entries written since init.
    pub fn enable(s: *const State, regs: anytype, ops: anytype) u16 {
        if (s.vector_base) |b| {
            const cerr = ops.cacheClean(b, table_align);
            if (cerr != ok) {
                ops.fail("dtc_enable: cache clean", cerr);
                return cerr;
            }
        }
        regs.write8(off_st, st_start);
        return ok;
    }

    /// New table, then an RRS toggle to drop the engine's cached TI reads.
    pub fn reconfigure(s: *State, regs: anytype, ops: anytype, base_in: ?*anyopaque) u16 {
        const base = base_in orelse return ops.nullPtr("vector_base must not be nullptr");
        regs.write8(off_st, 0);
        regs.write32(off_vbr, addr32(base));
        regs.write32(off_vbr_sec, addr32(base));
        s.vector_base = base;
        const cerr = ops.cacheClean(base, table_align);
        if (cerr != ok) {
            ops.fail("dtc_reconfigure: cache clean", cerr);
            return cerr;
        }
        regs.write8(off_cr, cr_rrs_disable);
        regs.write8(off_cr, cr_rrs_enable);
        return ok;
    }

    pub fn attach(s: *State, f: ?EventFn, ctx: ?*anyopaque) u16 {
        s.handler = f;
        s.ctx = ctx;
        return ok;
    }

    /// ISR path: latch DTCSTS, clear it, then call the handler.
    pub fn dispatch(s: *const State, regs: anytype) void {
        const mask = regs.read16(off_sts);
        const f = s.handler;
        const ctx = s.ctx;
        regs.write16(off_sts, 0);
        if (f) |cb| cb(ctx, mask);
    }

    /// Describe, point vector slot `slot` at the TI, clean both, set DTCE.
    pub fn bind(s: *const State, ops: anytype, slot: u16, cfg_in: ?*const Cfg, ti_in: ?*Ti) u16 {
        const cfg = cfg_in orelse return ops.nullPtr("cfg must not be nullptr");
        const ti = ti_in orelse return ops.nullPtr("ti must not be nullptr");
        const base = s.vector_base orelse {
            ops.logError("bind_activation: ra8_dtc_init has not run");
            return invalid_state;
        };
        if (slot >= vector_entries) {
            ops.logError("bind_activation: slot outside the vector table");
            return invalid_arg;
        }
        const d = describe(ops, cfg, ti);
        if (d != ok) return d;
        const table: [*]u32 = @ptrCast(@alignCast(base));
        table[slot] = addr32(ti);
        const ti_err = ops.cacheClean(ti, ti_size);
        if (ti_err != ok) {
            ops.fail("dtc_bind: ti cache clean", ti_err);
            return ti_err;
        }
        const tbl_err = ops.cacheClean(base, table_align);
        if (tbl_err != ok) {
            ops.fail("dtc_bind: table cache clean", tbl_err);
            return tbl_err;
        }
        return ops.isrSetDtc(slot, true);
    }
};

pub fn disable(regs: anytype) u16 {
    regs.write8(off_st, 0);
    return ok;
}

pub fn status(regs: anytype) u16 {
    return regs.read16(off_sts);
}

pub fn clearStatus(regs: anytype, mask: u16) u16 {
    regs.write16(off_sts, regs.read16(off_sts) & ~mask);
    return ok;
}

pub fn enterStopUnit(regs: anytype, ops: anytype, unit: u8) u16 {
    const mstp_id = mstpIdFor(unit) orelse return invalid_arg;
    regs.write8(off_st, 0);
    return ops.mstpDisable(mstp_id);
}

pub fn exitStopUnit(ops: anytype, unit: u8) u16 {
    const mstp_id = mstpIdFor(unit) orelse return invalid_arg;
    return ops.mstpEnable(mstp_id);
}

pub fn enterStop(regs: anytype, ops: anytype) u16 {
    return enterStopUnit(regs, ops, 0);
}

pub fn exitStop(ops: anytype) u16 {
    return exitStopUnit(ops, 0);
}

const std = @import("std");
const dtc = @This();

/// DTC0 register block as bytes; records the order of 8-bit writes.
const Regs = struct {
    mem: [0x18]u8 = @splat(0),
    w8: [8][2]u8 = undefined,
    n8: usize = 0,

    pub fn read16(self: *Regs, off: usize) u16 {
        return std.mem.readInt(u16, self.mem[off..][0..2], .little);
    }
    pub fn write8(self: *Regs, off: usize, v: u8) void {
        self.w8[self.n8] = .{ @intCast(off), v };
        self.n8 += 1;
        self.mem[off] = v;
    }
    pub fn write16(self: *Regs, off: usize, v: u16) void {
        std.mem.writeInt(u16, self.mem[off..][0..2], v, .little);
    }
    pub fn write32(self: *Regs, off: usize, v: u32) void {
        std.mem.writeInt(u32, self.mem[off..][0..4], v, .little);
    }
    fn r32(self: *Regs, off: usize) u32 {
        return std.mem.readInt(u32, self.mem[off..][0..4], .little);
    }
};

const Ops = struct {
    mstp_err: u16 = 0,
    clean_err: u16 = 0,
    clean_fail_at: ?usize = null,
    enabled: usize = 0,
    disabled: usize = 0,
    cleans: [4]usize = undefined,
    sizes: [4]u32 = undefined,
    nc: usize = 0,
    dtce: ?u16 = null,
    err: ?[]const u8 = null,
    info: usize = 0,
    fail_err: u16 = 0,

    last_enable_id: u16 = 0xFFFF,
    last_disable_id: u16 = 0xFFFF,

    pub fn mstpEnable(self: *Ops, id: u16) u16 {
        std.debug.assert(id == dtc.mstp_dmac0_dtc0 or id == dtc.mstp_dmac1_dtc1);
        self.last_enable_id = id;
        self.enabled += 1;
        return self.mstp_err;
    }
    pub fn mstpDisable(self: *Ops, id: u16) u16 {
        std.debug.assert(id == dtc.mstp_dmac0_dtc0 or id == dtc.mstp_dmac1_dtc1);
        self.last_disable_id = id;
        self.disabled += 1;
        return 0x77;
    }
    pub fn cacheClean(self: *Ops, addr: anytype, size: u32) u16 {
        const idx = self.nc;
        if (idx < self.cleans.len) {
            self.cleans[idx] = @intFromPtr(addr);
            self.sizes[idx] = size;
        }
        self.nc += 1;
        if (self.clean_fail_at) |at| {
            if (idx == at) return self.clean_err;
            return 0;
        }
        return self.clean_err;
    }
    pub fn isrSetDtc(self: *Ops, slot: u16, enable: bool) u16 {
        std.debug.assert(enable);
        self.dtce = slot;
        return 0;
    }
    pub fn nullPtr(self: *Ops, msg: [:0]const u8) u16 {
        self.err = msg;
        return dtc.null_ptr;
    }
    pub fn logError(self: *Ops, msg: [:0]const u8) void {
        self.err = msg;
    }
    pub fn logInfo(self: *Ops, _: [:0]const u8) void {
        self.info += 1;
    }
    pub fn fail(self: *Ops, msg: [:0]const u8, e: u16) void {
        self.err = msg;
        self.fail_err = e;
    }
};

const Table = struct { entry: [dtc.vector_entries]u32 align(1024) = @splat(0) };

var src_buf: [8]u8 = undefined;
var dst_buf: [8]u8 = undefined;

fn cfgOf(mode: u8, unit: u8, units: u16, blocks: u16) dtc.Cfg {
    return .{ .src = &src_buf, .dst = &dst_buf, .src_mode = dtc.addr_inc, .dst_mode = dtc.addr_fixed, .unit = unit, .mode = mode, .unit_count = units, .block_count = blocks };
}

test "the TI block is 16 bytes with CRB then CRA" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(dtc.Ti));
    try std.testing.expectEqual(@as(usize, 0x0C), @offsetOf(dtc.Ti, "crb"));
    try std.testing.expectEqual(@as(usize, 0x0E), @offsetOf(dtc.Ti, "cra"));
    try std.testing.expectEqual(@as(usize, 16), @offsetOf(dtc.Cfg, "src_mode"));
}

test "init programs both vector bases and stops the engine" {
    var r = Regs{};
    var o = Ops{};
    var t = Table{};
    var s = dtc.State{};
    try std.testing.expectEqual(dtc.ok, s.init(&r, &o, &t));
    const want: u32 = @truncate(@intFromPtr(&t));
    try std.testing.expectEqual(want, r.r32(dtc.off_vbr));
    try std.testing.expectEqual(want, r.r32(dtc.off_vbr_sec));
    try std.testing.expectEqual([2]u8{ 0x00, 0 }, r.w8[0]);
    try std.testing.expectEqual([2]u8{ 0x0C, 0 }, r.w8[1]);
    try std.testing.expectEqual(@as(usize, 1), o.info);
}

test "init rejects a null base and returns an MSTP failure with its step" {
    var r = Regs{};
    var o = Ops{};
    var s = dtc.State{};
    try std.testing.expectEqual(dtc.null_ptr, s.init(&r, &o, null));
    try std.testing.expectEqualStrings("vector_base must not be nullptr", o.err.?);
    var t = Table{};
    o = .{ .mstp_err = 0x201 };
    try std.testing.expectEqual(@as(u16, 0x201), s.init(&r, &o, &t));
    try std.testing.expectEqualStrings("dtc_init: mstp enable", o.err.?);
    try std.testing.expect(s.vector_base == null);
    try std.testing.expectEqual(@as(usize, 0), r.n8);
}

test "enable cleans the table first, and deinit clears everything" {
    var r = Regs{};
    var o = Ops{};
    var t = Table{};
    var s = dtc.State{};
    try std.testing.expectEqual(dtc.ok, s.enable(&r, &o));
    try std.testing.expectEqual(@as(usize, 0), o.nc);
    _ = s.init(&r, &o, &t);
    try std.testing.expectEqual(dtc.ok, s.enable(&r, &o));
    try std.testing.expectEqual(@intFromPtr(&t), o.cleans[0]);
    try std.testing.expectEqual(@as(u32, 1024), o.sizes[0]);
    try std.testing.expectEqual(dtc.st_start, r.mem[dtc.off_st]);
    try std.testing.expectEqual(@as(u16, 0x77), s.deinit(&r, &o));
    try std.testing.expect(s.vector_base == null and s.handler == null);
    try std.testing.expectEqual(@as(u32, 0), r.r32(dtc.off_vbr_sec));
    try std.testing.expectEqual(dtc.ok, dtc.disable(&r));
}

test "reconfigure swaps the table and toggles RRS" {
    var r = Regs{};
    var o = Ops{};
    var t = Table{};
    var s = dtc.State{};
    try std.testing.expectEqual(dtc.null_ptr, s.reconfigure(&r, &o, null));
    try std.testing.expectEqual(dtc.ok, s.reconfigure(&r, &o, &t));
    try std.testing.expectEqual([2]u8{ 0x0C, 0 }, r.w8[0]);
    try std.testing.expectEqual([2]u8{ 0x00, dtc.cr_rrs_disable }, r.w8[1]);
    try std.testing.expectEqual([2]u8{ 0x00, dtc.cr_rrs_enable }, r.w8[2]);
    try std.testing.expectEqual(@as(usize, 1), o.nc);
    try std.testing.expect(s.vector_base != null);
}

var seen_mask: u16 = 0;
var seen_ctx: ?*anyopaque = null;

fn handler(ctx: ?*anyopaque, mask: u16) void {
    seen_mask = mask;
    seen_ctx = ctx;
}

test "status, clear_status and dispatch" {
    var r = Regs{};
    r.write16(dtc.off_sts, 0x8012);
    try std.testing.expectEqual(@as(u16, 0x8012), dtc.status(&r));
    try std.testing.expectEqual(dtc.ok, dtc.clearStatus(&r, 0x0002));
    try std.testing.expectEqual(@as(u16, 0x8010), dtc.status(&r));
    var s = dtc.State{};
    s.dispatch(&r);
    try std.testing.expectEqual(@as(u16, 0), dtc.status(&r));
    var token: u8 = 0;
    _ = s.attach(handler, &token);
    r.write16(dtc.off_sts, 0x8005);
    s.dispatch(&r);
    try std.testing.expectEqual(@as(u16, 0x8005), seen_mask);
    try std.testing.expectEqual(@as(?*anyopaque, &token), seen_ctx);
    try std.testing.expectEqual(@as(u16, 0), dtc.status(&r));
}

test "describe encodes a normal transfer" {
    var o = Ops{};
    var ti: dtc.Ti = undefined;
    const c = cfgOf(dtc.mode_normal, dtc.unit_word, 7, 0);
    try std.testing.expectEqual(dtc.ok, dtc.describe(&o, &c, &ti));
    try std.testing.expectEqual(@as(u32, 0x2800_0000), ti.mr);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&src_buf))), ti.sar);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&dst_buf))), ti.dar);
    try std.testing.expectEqual(@as(u16, 7), ti.cra);
    try std.testing.expectEqual(@as(u16, 0), ti.crb);
}

test "describe encodes block mode with 256 as zero" {
    var o = Ops{};
    var ti: dtc.Ti = undefined;
    var c = cfgOf(dtc.mode_block, dtc.unit_byte, 256, 3);
    c.dst_mode = dtc.addr_inc;
    try std.testing.expectEqual(dtc.ok, dtc.describe(&o, &c, &ti));
    try std.testing.expectEqual(@as(u32, 0x8808_0000), ti.mr);
    try std.testing.expectEqual(@as(u16, 0), ti.cra);
    try std.testing.expectEqual(@as(u16, 3), ti.crb);
    c.unit_count = 16;
    try std.testing.expectEqual(dtc.ok, dtc.describe(&o, &c, &ti));
    try std.testing.expectEqual(@as(u16, 0x1010), ti.cra);
}

test "describe rejects nulls, bad encodings and bad counts" {
    var o = Ops{};
    var ti: dtc.Ti = undefined;
    var c = cfgOf(dtc.mode_normal, dtc.unit_byte, 1, 0);
    try std.testing.expectEqual(dtc.null_ptr, dtc.describe(&o, null, &ti));
    try std.testing.expectEqual(dtc.null_ptr, dtc.describe(&o, &c, null));
    try std.testing.expectEqualStrings("out_ti must not be nullptr", o.err.?);
    c.src = null;
    try std.testing.expectEqual(dtc.null_ptr, dtc.describe(&o, &c, &ti));
    try std.testing.expectEqualStrings("cfg->src must not be nullptr", o.err.?);
    c = cfgOf(dtc.mode_normal, 3, 1, 0);
    try std.testing.expectEqual(dtc.invalid_arg, dtc.describe(&o, &c, &ti));
    c = cfgOf(1, dtc.unit_byte, 1, 0);
    try std.testing.expectEqual(dtc.invalid_arg, dtc.describe(&o, &c, &ti));
    c = cfgOf(dtc.mode_normal, dtc.unit_byte, 1, 1);
    try std.testing.expectEqual(dtc.invalid_arg, dtc.describe(&o, &c, &ti));
    try std.testing.expectEqualStrings("describe: normal mode wants a unit count and no block count", o.err.?);
    c = cfgOf(dtc.mode_block, dtc.unit_byte, 257, 1);
    try std.testing.expectEqual(dtc.invalid_arg, dtc.describe(&o, &c, &ti));
    try std.testing.expectEqualStrings("describe: block counts out of range", o.err.?);
    c = cfgOf(dtc.mode_block, dtc.unit_byte, 4, 0);
    try std.testing.expectEqual(dtc.invalid_arg, dtc.describe(&o, &c, &ti));
}

test "bind writes the slot, cleans TI then table and sets DTCE" {
    var r = Regs{};
    var o = Ops{};
    var t = Table{};
    var s = dtc.State{};
    var ti: dtc.Ti = undefined;
    const c = cfgOf(dtc.mode_normal, dtc.unit_half, 2, 0);
    try std.testing.expectEqual(dtc.invalid_state, s.bind(&o, 5, &c, &ti));
    try std.testing.expectEqualStrings("bind_activation: ra8_dtc_init has not run", o.err.?);
    _ = s.init(&r, &o, &t);
    try std.testing.expectEqual(dtc.invalid_arg, s.bind(&o, 96, &c, &ti));
    try std.testing.expectEqual(dtc.ok, s.bind(&o, 95, &c, &ti));
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&ti))), t.entry[95]);
    try std.testing.expectEqual(@intFromPtr(&ti), o.cleans[0]);
    try std.testing.expectEqual(@as(u32, 16), o.sizes[0]);
    try std.testing.expectEqual(@intFromPtr(&t), o.cleans[1]);
    try std.testing.expectEqual(@as(?u16, 95), o.dtce);
    try std.testing.expectEqual(dtc.null_ptr, s.bind(&o, 1, null, &ti));
}

test "a failed describe in bind leaves the slot alone" {
    var r = Regs{};
    var o = Ops{};
    var t = Table{};
    var s = dtc.State{};
    var ti: dtc.Ti = undefined;
    _ = s.init(&r, &o, &t);
    const c = cfgOf(dtc.mode_normal, dtc.unit_byte, 0, 0);
    try std.testing.expectEqual(dtc.invalid_arg, s.bind(&o, 3, &c, &ti));
    try std.testing.expectEqual(@as(u32, 0), t.entry[3]);
    try std.testing.expectEqual(@as(?u16, null), o.dtce);
}

test "stop entry gates MSTP after stopping the engine" {
    var r = Regs{};
    var o = Ops{};
    r.mem[dtc.off_st] = 1;
    try std.testing.expectEqual(@as(u16, 0x77), dtc.enterStop(&r, &o));
    try std.testing.expectEqual(@as(u8, 0), r.mem[dtc.off_st]);
    try std.testing.expectEqual(@as(u16, 0), dtc.exitStop(&o));
    try std.testing.expectEqual(@as(usize, 1), o.enabled);
}

test "DTC enable, reconfigure, and bind fail closed when D-cache clean fails" {
    var r = Regs{};
    var o = Ops{ .clean_err = dtc.null_ptr };
    var t = Table{};
    var s = dtc.State{};
    _ = s.init(&r, &o, &t);

    try std.testing.expectEqual(dtc.null_ptr, s.enable(&r, &o));
    try std.testing.expectEqual(@as(u8, 0), r.mem[dtc.off_st]);

    try std.testing.expectEqual(dtc.null_ptr, s.reconfigure(&r, &o, &t));
    try std.testing.expectEqual(@as(u8, 0), r.mem[dtc.off_cr]);

    var ti: dtc.Ti = undefined;
    const c = cfgOf(dtc.mode_normal, dtc.unit_byte, 4, 0);
    o.nc = 0;
    o.clean_fail_at = 0;
    try std.testing.expectEqual(dtc.null_ptr, s.bind(&o, 2, &c, &ti));
    try std.testing.expectEqual(@as(?u16, null), o.dtce);

    o.nc = 0;
    o.clean_fail_at = 1;
    try std.testing.expectEqual(dtc.null_ptr, s.bind(&o, 2, &c, &ti));
    try std.testing.expectEqual(@as(?u16, null), o.dtce);
}

test "CPU1 DTC1 resolves 0x4000_AC80 and MSTPA23 across init, bind, dispatch, stop, and deinit" {
    try std.testing.expectEqual(@as(?usize, 0x4000_AC00), dtc.baseAddrFor(0));
    try std.testing.expectEqual(@as(?usize, 0x4000_AC80), dtc.baseAddrFor(1));
    try std.testing.expectEqual(@as(?usize, null), dtc.baseAddrFor(2));
    try std.testing.expectEqual(@as(?u16, 22), dtc.mstpIdFor(0));
    try std.testing.expectEqual(@as(?u16, 23), dtc.mstpIdFor(1));
    try std.testing.expectEqual(@as(?u16, null), dtc.mstpIdFor(2));

    var r = Regs{};
    var o = Ops{};
    var t = Table{};
    var s = dtc.State{ .unit = 1 };
    var ti: dtc.Ti = undefined;
    const c = cfgOf(dtc.mode_normal, dtc.unit_word, 4, 0);

    try std.testing.expectEqual(dtc.ok, s.init(&r, &o, &t));
    try std.testing.expectEqual(dtc.mstp_dmac1_dtc1, o.last_enable_id);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&t))), r.r32(dtc.off_vbr));
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&t))), r.r32(dtc.off_vbr_sec));

    try std.testing.expectEqual(dtc.ok, s.bind(&o, 12, &c, &ti));
    try std.testing.expectEqual(@as(?u16, 12), o.dtce);
    try std.testing.expectEqual(dtc.ok, s.enable(&r, &o));
    try std.testing.expectEqual(dtc.st_start, r.mem[dtc.off_st]);

    var token: u8 = 0;
    try std.testing.expectEqual(dtc.ok, s.attach(handler, &token));
    r.write16(dtc.off_sts, 0x800C);
    s.dispatch(&r);
    try std.testing.expectEqual(@as(u16, 0x800C), seen_mask);
    try std.testing.expectEqual(@as(?*anyopaque, &token), seen_ctx);

    try std.testing.expectEqual(@as(u16, 0x77), dtc.enterStopUnit(&r, &o, 1));
    try std.testing.expectEqual(dtc.mstp_dmac1_dtc1, o.last_disable_id);
    try std.testing.expectEqual(dtc.ok, dtc.exitStopUnit(&o, 1));
    try std.testing.expectEqual(dtc.mstp_dmac1_dtc1, o.last_enable_id);
    try std.testing.expectEqual(dtc.invalid_arg, dtc.enterStopUnit(&r, &o, 2));
    try std.testing.expectEqual(dtc.invalid_arg, dtc.exitStopUnit(&o, 2));

    try std.testing.expectEqual(@as(u16, 0x77), s.deinit(&r, &o));
    try std.testing.expectEqual(dtc.mstp_dmac1_dtc1, o.last_disable_id);
    try std.testing.expectEqual(@as(u8, 1), s.unit);
}
