//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA default open: rings, queues, bring-up and the J-Link step trails
//! (RA8FW-859). Exports live in
//! src/eth_gwca_open.zig. `hw` supplies init(), initRing(...),
//! attachBuffers(...), bringUp(...), setMode(opc), configureQueue(...),
//! reloadQueue(qi), setPreStep(v), setOpenStep(v), nullPtr(msg) and
//! fail(msg, code), which logs msg plus error_val "Error" and returns code.

const recv = @import("eth_gwca_recv.zig");
const q = recv.q;
const DefaultState = recv.DefaultState;
const ExtDesc = q.ExtDesc;

pub const dt_fempty: u8 = 4;
/// The DS field is 12 bits, so a TX slot is at most 2048 bytes.
pub const tx_ext_max_bytes: u32 = 2048;
/// `k_ra8_gwmc_opc_config` and `k_ra8_gwmc_opc_operation`.
pub const opc_config: u32 = 2;
pub const opc_operation: u32 = 3;

/// `k_ra8_eth_gwca_step_fail_N`.
pub fn stepFail(n: u32) u32 {
    return 0x10 | n;
}

/// Prime the 16-byte TX chain: depth-1 FEMPTY slots of `slot` bytes each
/// pointing into `pool`, then a LINK terminator back to chain[0].
fn txExtInit(hw: anytype, chain: ?[*]volatile ExtDesc, depth: u32, slot: u32, pool: ?[*]u8) u16 {
    const c = chain orelse return hw.nullPtr("tx_ext_init: chain null");
    const p = pool orelse return hw.nullPtr("tx_ext_init: pool null");
    if (depth < 2 or slot > tx_ext_max_bytes) return q.invalid_arg;
    var i: u32 = 0;
    while (i < depth - 1) : (i += 1) {
        c[i] = .{};
        q.setLinkfixEntry(&c[i].base, @intFromPtr(p) + @as(usize, i) * slot);
        q.setDt(&c[i].base, dt_fempty);
        q.setDs(&c[i].base, slot);
    }
    const term = &c[depth - 1];
    term.* = .{};
    q.setLinkfixEntry(&term.base, @intFromPtr(&c[0]));
    q.setDt(&term.base, recv.dt_link);
    return q.ok;
}

fn head(p: anytype) ?*anyopaque {
    return if (p) |v| @ptrCast(@volatileCast(v)) else null;
}

fn mulBytes(count: u32, elem_bytes: u32) ?u32 {
    const res = @mulWithOverflow(count, elem_bytes);
    return if (res[1] != 0) null else res[0];
}

pub fn openRings(hw: anytype, s: *DefaultState) u16 {
    var err = hw.initRing(s.rx_chain, s.rx_depth, s.rx_slot_bytes);
    if (err != q.ok) return hw.fail("default_open: rx init_ring", err);
    err = hw.attachBuffers(s.rx_chain, s.rx_depth, s.rx_slot_bytes, s.rx_pool);
    if (err != q.ok) return hw.fail("default_open: rx attach", err);
    err = txExtInit(hw, s.tx_chain, s.tx_depth, s.tx_slot_bytes, s.tx_pool);
    if (err != q.ok) return err;
    if (s.rx_depth < 2) return q.invalid_arg;
    const rx_ring_bytes = mulBytes(s.rx_depth, @sizeOf(q.Desc)) orelse return q.invalid_arg;
    const rx_pool_bytes = mulBytes(s.rx_depth - 1, s.rx_slot_bytes) orelse return q.invalid_arg;
    const tx_ring_bytes = mulBytes(s.tx_depth, @sizeOf(ExtDesc)) orelse return q.invalid_arg;
    err = hw.dcacheClean(head(s.rx_chain), rx_ring_bytes);
    if (err != q.ok) return hw.fail("default_open: rx ring clean", err);
    err = hw.dcacheCleanInvalidate(s.rx_pool, rx_pool_bytes);
    if (err != q.ok) return hw.fail("default_open: rx pool clean_inv", err);
    err = hw.dcacheClean(head(s.tx_chain), tx_ring_bytes);
    if (err != q.ok) return hw.fail("default_open: tx ring clean", err);
    hw.dsb();
    return q.ok;
}

pub fn openQueues(hw: anytype, s: *DefaultState) u16 {
    const rx_cfg = q.QueueCfg{ .chain_head = head(s.rx_chain) };
    var err = hw.configureQueue(s.linkfix_table, s.rx_queue_index, &rx_cfg);
    if (err != q.ok) return hw.fail("default_open: rx config", err);
    const tx_cfg = q.QueueCfg{ .is_tx = true, .extended = true, .chain_head = head(s.tx_chain) };
    err = hw.configureQueue(s.linkfix_table, s.tx_queue_index, &tx_cfg);
    if (err != q.ok) return err;
    const table_bytes = mulBytes(s.linkfix_count, @sizeOf(q.Desc)) orelse return q.invalid_arg;
    err = hw.dcacheClean(head(s.linkfix_table), table_bytes);
    if (err != q.ok) return hw.fail("default_open: linkfix clean", err);
    hw.dsb();
    return q.ok;
}

/// One pre-phase step: run it, then record ok N or fail N on the pre trail.
fn preStep(hw: anytype, n: u32, err: u16) u16 {
    hw.setPreStep(if (err == q.ok) n else stepFail(n));
    return err;
}

pub fn pre(hw: anytype, s: *DefaultState) u16 {
    hw.setPreStep(0);
    var err = preStep(hw, 1, hw.init());
    if (err != q.ok) return err;
    err = preStep(hw, 2, openRings(hw, s));
    if (err != q.ok) return err;
    err = preStep(hw, 3, hw.bringUp(s.linkfix_table, s.linkfix_count));
    if (err != q.ok) return err;
    return preStep(hw, 4, hw.setMode(opc_config));
}

fn openStep(hw: anytype, n: u32, err: u16) u16 {
    if (err != q.ok) hw.setOpenStep(stepFail(n));
    return err;
}

pub fn open(hw: anytype, state: ?*DefaultState) u16 {
    const s = state orelse return hw.nullPtr("default_open: state null");
    hw.setOpenStep(0);
    var err = openStep(hw, 1, pre(hw, s));
    if (err != q.ok) return err;
    hw.setOpenStep(1);
    err = openStep(hw, 2, openQueues(hw, s));
    if (err != q.ok) return err;
    hw.setOpenStep(2);
    s.rx_head = 0;
    s.tx_tail = 0;
    err = openStep(hw, 3, hw.setMode(opc_operation));
    if (err != q.ok) return err;
    hw.setOpenStep(3);
    err = openStep(hw, 3, hw.reloadQueue(s.rx_queue_index));
    if (err != q.ok) return err;
    return openStep(hw, 3, hw.reloadQueue(s.tx_queue_index));
}

const std = @import("std");
const o = @This();

/// Each call appends a letter; `fail_on` makes that letter's call fail.
const Hw = struct {
    log: *std.ArrayList(u8),
    fail_on: u8 = 0,
    pre: *u32,
    opn: *u32,
    fn step(self: Hw, c: u8) u16 {
        self.log.append(std.testing.allocator, c) catch unreachable;
        return if (c == self.fail_on) q.invalid_arg else q.ok;
    }
    pub fn init(self: Hw) u16 {
        return self.step('i');
    }
    pub fn initRing(self: Hw, _: ?[*]volatile q.Desc, _: u32, _: u32) u16 {
        return self.step('n');
    }
    pub fn attachBuffers(self: Hw, _: ?[*]volatile q.Desc, _: u32, _: u32, _: ?[*]u8) u16 {
        return self.step('a');
    }
    pub fn bringUp(self: Hw, _: ?[*]volatile q.Desc, _: u32) u16 {
        return self.step('b');
    }
    pub fn setMode(self: Hw, opc: u32) u16 {
        return self.step(if (opc == o.opc_config) 'c' else 'o');
    }
    pub fn configureQueue(self: Hw, _: ?[*]volatile q.Desc, _: u32, cfg: *const q.QueueCfg) u16 {
        return self.step(if (cfg.is_tx and cfg.extended) 'T' else 'R');
    }
    pub fn reloadQueue(self: Hw, qi: u32) u16 {
        return self.step(if (qi == 1) 'x' else 'y');
    }
    pub fn dcacheClean(self: Hw, _: ?*const anyopaque, _: u32) u16 {
        return self.step('C');
    }
    pub fn dcacheCleanInvalidate(self: Hw, _: ?*const anyopaque, _: u32) u16 {
        return self.step('I');
    }
    pub fn dsb(self: Hw) void {
        self.log.append(std.testing.allocator, 'D') catch unreachable;
    }
    pub fn setPreStep(self: Hw, v: u32) void {
        self.pre.* = v;
    }
    pub fn setOpenStep(self: Hw, v: u32) void {
        self.opn.* = v;
    }
    pub fn nullPtr(_: Hw, _: [*:0]const u8) u16 {
        return q.null_ptr;
    }
    pub fn fail(self: Hw, _: [*:0]const u8, code: u16) u16 {
        self.log.append(std.testing.allocator, '!') catch unreachable;
        return code;
    }
};

/// Descriptor pointers are 40-bit, so the TX ring is a file-scope global.
var linkfix_test: [4]q.Desc = undefined;
var rx_test: [3]q.Desc = undefined;
var rx_test_pool: [2 * 64]u8 = undefined;
var tx: [3]o.ExtDesc = undefined;
var test_pool: [3 * 64]u8 = undefined;

fn freshState() !o.DefaultState {
    if (@intFromPtr(&tx) >= (@as(usize, 1) << 40)) return error.SkipZigTest;
    if (@intFromPtr(&test_pool) >= (@as(usize, 1) << 40)) return error.SkipZigTest;
    linkfix_test = @splat(.{});
    rx_test = @splat(.{});
    rx_test_pool = @splat(0);
    tx = @splat(.{ .info1_lo = 0xAA, .info1_hi = 0xBB });
    var s = std.mem.zeroes(o.DefaultState);
    s.linkfix_table = &linkfix_test;
    s.linkfix_count = 4;
    s.rx_chain = &rx_test;
    s.rx_depth = 3;
    s.rx_pool = &rx_test_pool;
    s.rx_slot_bytes = 64;
    s.tx_chain = &tx;
    s.tx_depth = 3;
    s.tx_pool = &test_pool;
    s.tx_slot_bytes = 64;
    s.rx_queue_index = 1;
    s.tx_queue_index = 2;
    s.rx_head = 5;
    s.tx_tail = 6;
    return s;
}

test "open runs every step in order and primes the TX chain" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var pre_v: u32 = 99;
    var opn: u32 = 99;
    var s = try freshState();
    try std.testing.expectEqual(q.ok, o.open(Hw{ .log = &log, .pre = &pre_v, .opn = &opn }, &s));
    try std.testing.expectEqualStrings("inaCICDbcRTCDoxy", log.items);
    try std.testing.expectEqual(@as(u32, 4), pre_v);
    try std.testing.expectEqual(@as(u32, 3), opn);
    try std.testing.expectEqual(@as(u32, 0), s.rx_head);
    try std.testing.expectEqual(@as(u32, 0), s.tx_tail);
    for (0..2) |i| {
        try std.testing.expectEqual(o.dt_fempty, q.getDt(&tx[i].base));
        try std.testing.expectEqual(@as(u32, 64), q.getDs(&tx[i].base));
        try std.testing.expectEqual(@intFromPtr(&test_pool) + i * 64, @intFromPtr(q.decodePtr(&tx[i].base).?));
        try std.testing.expectEqual(@as(u32, 0), tx[i].info1_lo);
    }
    try std.testing.expectEqual(@as(u8, 14), q.getDt(&tx[2].base));
    try std.testing.expectEqual(@intFromPtr(&tx[0]), @intFromPtr(q.decodePtr(&tx[2].base).?));
}

test "open records the failing step on both trails" {
    const Case = struct { fail_on: u8, log: []const u8, pre: u32, opn: u32 };
    const cases = [_]Case{
        .{ .fail_on = 'i', .log = "i", .pre = 0x11, .opn = 0x11 },
        .{ .fail_on = 'a', .log = "na!", .pre = 0x12, .opn = 0x11 },
        .{ .fail_on = 'C', .log = "inaC!", .pre = 0x12, .opn = 0x11 },
        .{ .fail_on = 'I', .log = "inaCI!", .pre = 0x12, .opn = 0x11 },
        .{ .fail_on = 'b', .log = "inaCICDb", .pre = 0x13, .opn = 0x11 },
        .{ .fail_on = 'c', .log = "inaCICDbc", .pre = 0x14, .opn = 0x11 },
        .{ .fail_on = 'R', .log = "inaCICDbcR!", .pre = 4, .opn = 0x12 },
        .{ .fail_on = 'o', .log = "inaCICDbcRTCDo", .pre = 4, .opn = 0x13 },
        .{ .fail_on = 'y', .log = "inaCICDbcRTCDoxy", .pre = 4, .opn = 0x13 },
    };
    for (cases) |c| {
        var log: std.ArrayList(u8) = .empty;
        defer log.deinit(std.testing.allocator);
        var pre_v: u32 = 99;
        var opn: u32 = 99;
        var s = try freshState();
        try std.testing.expectEqual(q.invalid_arg, o.open(Hw{ .log = &log, .fail_on = c.fail_on, .pre = &pre_v, .opn = &opn }, &s));
        try std.testing.expect(std.mem.endsWith(u8, log.items, c.log));
        try std.testing.expectEqual(c.pre, pre_v);
        try std.testing.expectEqual(c.opn, opn);
    }
}

test "txExtInit guards" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var pre_v: u32 = 0;
    var opn: u32 = 0;
    const hw = Hw{ .log = &log, .pre = &pre_v, .opn = &opn };
    _ = try freshState();
    try std.testing.expectEqual(q.null_ptr, o.open(hw, null));
    try std.testing.expectEqual(q.null_ptr, o.txExtInit(hw, null, 3, 64, &test_pool));
    try std.testing.expectEqual(q.null_ptr, o.txExtInit(hw, &tx, 3, 64, null));
    try std.testing.expectEqual(q.invalid_arg, o.txExtInit(hw, &tx, 1, 64, &test_pool));
    try std.testing.expectEqual(q.invalid_arg, o.txExtInit(hw, &tx, 3, 2049, &test_pool));
    try std.testing.expectEqual(q.ok, o.txExtInit(hw, &tx, 2, 2048, &test_pool));
}
