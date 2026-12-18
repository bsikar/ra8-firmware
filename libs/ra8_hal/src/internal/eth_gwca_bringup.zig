//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA LINKFIX install and the bring-up sequence (RA8FW-850, was part of
//! ra8_eth_gwca.c). Exports and the J-Link step globals live in
//! src/eth_gwca_bringup_abi.zig.

pub const q = @import("eth_gwca_queue.zig");

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const null_ptr: u16 = 0x504;

/// LINKFIX table limit, one entry per queue.
pub const linkfix_max_entries: u32 = 32;
/// `k_ra8_gwdcc_dt_lempty`: queue disabled.
pub const dt_lempty: u8 = 12;

/// `ra8_gwmc_opc_t`.
pub const opc_disable: u32 = 1;
pub const opc_config: u32 = 2;
pub const opc_operation: u32 = 3;

/// `k_ra8_eth_gwca_step_ok_N` is N; `step_fail_N` is 0x10 + N.
pub fn stepOk(n: u32) u32 {
    return n;
}
pub fn stepFail(n: u32) u32 {
    return 0x10 + n;
}

/// Mark every entry LEMPTY, then point GWDCBAC0/1 at the table.
/// `hw` supplies logError.
pub fn installLinkfix(hw: anytype, table: ?[*]volatile q.Desc, count: u32, gwdcbac0: *volatile u32, gwdcbac1: *volatile u32) u16 {
    const t = table orelse {
        hw.logError("install_linkfix: table must not be null");
        return null_ptr;
    };
    if (count == 0 or count > linkfix_max_entries) {
        hw.logError("install_linkfix: entry_count out of range");
        return invalid_arg;
    }
    for (t[0..count]) |*d| {
        d.* = .{};
        q.setDt(d, dt_lempty);
    }
    const addr: u64 = @intFromPtr(t);
    gwdcbac0.* = @truncate((addr >> 32) & 0xFF);
    gwdcbac1.* = @truncate(addr & 0xFFFF_FFFF);
    return ok;
}

/// DISABLE, CONFIG, AXI init, LINKFIX. On a failure past the first step the
/// block is dropped back to DISABLE. `ops` supplies setMode, axiInit,
/// installLinkfix and step.
fn toConfig(ops: anytype, table: ?[*]volatile q.Desc, count: u32) u16 {
    var err = ops.setMode(opc_disable);
    if (err != ok) {
        ops.step(stepFail(1));
        return err;
    }
    ops.step(stepOk(1));
    err = ops.setMode(opc_config);
    if (err == ok) {
        ops.step(stepOk(2));
        err = ops.axiInit();
        if (err == ok) {
            ops.step(stepOk(3));
            err = ops.installLinkfix(table, count);
            if (err == ok) {
                ops.step(stepOk(4));
                return ok;
            }
            ops.step(stepFail(4));
        } else ops.step(stepFail(3));
    } else ops.step(stepFail(2));
    _ = ops.setMode(opc_disable);
    return err;
}

/// Full bring-up: config phase, then DISABLE and OPERATION.
pub fn bringUp(ops: anytype, table: ?[*]volatile q.Desc, count: u32) u16 {
    ops.step(0);
    const phase1 = toConfig(ops, table, count);
    if (phase1 != ok) return phase1;
    const dis = ops.setMode(opc_disable);
    if (dis != ok) {
        ops.step(stepFail(5));
        return dis;
    }
    ops.step(stepOk(5));
    const op = ops.setMode(opc_operation);
    if (op != ok) {
        ops.step(stepFail(6));
        return op;
    }
    ops.step(stepOk(6));
    return ok;
}

// --- tests ---

const std = @import("std");
const b = @This();

const Log = struct {
    count: *u32,
    pub fn logError(self: Log, _: [*:0]const u8) void {
        self.count.* += 1;
    }
};

/// Records every call; `fail_at` is the 1-based call that returns 0x203.
const Ops = struct {
    trace: *std.ArrayList(u32),
    calls: *u32,
    fail_at: u32,
    last_step: *u32,
    fn next(self: Ops, tag: u32) u16 {
        self.calls.* += 1;
        self.trace.append(std.testing.allocator, tag) catch unreachable;
        return if (self.calls.* == self.fail_at) 0x203 else 0;
    }
    pub fn setMode(self: Ops, mode: u32) u16 {
        return self.next(mode);
    }
    pub fn axiInit(self: Ops) u16 {
        return self.next(0xA);
    }
    pub fn installLinkfix(self: Ops, _: ?[*]volatile q.Desc, _: u32) u16 {
        return self.next(0xF);
    }
    pub fn step(self: Ops, v: u32) void {
        self.last_step.* = v;
    }
};

fn run(fail_at: u32, step: *u32, trace: *std.ArrayList(u32)) u16 {
    var calls: u32 = 0;
    var table: [2]q.Desc = @splat(.{});
    return b.bringUp(Ops{ .trace = trace, .calls = &calls, .fail_at = fail_at, .last_step = step }, &table, 2);
}

test "installLinkfix marks entries LEMPTY and splits the address" {
    var errs: u32 = 0;
    var table: [3]q.Desc = @splat(.{ .ds_l = 9, .ptr_l = 7 });
    var hi: u32 = 0xDEAD;
    var lo: u32 = 0;
    try std.testing.expectEqual(b.ok, b.installLinkfix(Log{ .count = &errs }, &table, 3, &hi, &lo));
    for (table) |d| {
        try std.testing.expectEqual(@as(u8, 0), d.ds_l);
        try std.testing.expectEqual(@as(u8, b.dt_lempty << 4), d.b2);
        try std.testing.expectEqual(@as(u32, 0), d.ptr_l);
    }
    const addr: u64 = @intFromPtr(&table);
    try std.testing.expectEqual(@as(u32, @truncate(addr)), lo);
    try std.testing.expectEqual(@as(u32, @truncate((addr >> 32) & 0xFF)), hi);
}

test "installLinkfix rejects a null table and bad counts" {
    var errs: u32 = 0;
    var hi: u32 = 0;
    var lo: u32 = 0;
    var table: [1]q.Desc = @splat(.{});
    try std.testing.expectEqual(b.null_ptr, b.installLinkfix(Log{ .count = &errs }, null, 1, &hi, &lo));
    try std.testing.expectEqual(b.invalid_arg, b.installLinkfix(Log{ .count = &errs }, &table, 0, &hi, &lo));
    try std.testing.expectEqual(b.invalid_arg, b.installLinkfix(Log{ .count = &errs }, &table, 33, &hi, &lo));
    try std.testing.expectEqual(@as(u32, 3), errs);
}

test "bringUp runs the full sequence and ends on step 6" {
    var trace: std.ArrayList(u32) = .empty;
    defer trace.deinit(std.testing.allocator);
    var step: u32 = 0xFF;
    try std.testing.expectEqual(b.ok, run(0, &step, &trace));
    try std.testing.expectEqualSlices(u32, &.{ 1, 2, 0xA, 0xF, 1, 3 }, trace.items);
    try std.testing.expectEqual(@as(u32, 6), step);
}

test "bringUp failures record the step and fall back to DISABLE" {
    var trace: std.ArrayList(u32) = .empty;
    defer trace.deinit(std.testing.allocator);
    var step: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0x203), run(1, &step, &trace));
    try std.testing.expectEqual(@as(u32, 0x11), step);
    try std.testing.expectEqualSlices(u32, &.{1}, trace.items);
    trace.clearRetainingCapacity();
    try std.testing.expectEqual(@as(u16, 0x203), run(3, &step, &trace));
    try std.testing.expectEqual(@as(u32, 0x13), step);
    try std.testing.expectEqualSlices(u32, &.{ 1, 2, 0xA, 1 }, trace.items);
    trace.clearRetainingCapacity();
    try std.testing.expectEqual(@as(u16, 0x203), run(6, &step, &trace));
    try std.testing.expectEqual(@as(u32, 0x16), step);
}
