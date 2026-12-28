//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the OFSm option-setting decode in wdt_ofs_abi.zig.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const OfsCell = struct {
    addr: usize = 0,
    word: u32 = 0,
};

const ofs_cells_max: usize = 4;
const ofs_unprogrammed_word: u32 = 0xDEADBEEF;

var ofs_cells: [ofs_cells_max]OfsCell = @splat(.{});
var ofs_cell_count: usize = 0;
var ofs_seen: [ofs_cells_max]usize = @splat(0);
var ofs_seen_count: usize = 0;
var ofs_saw_unknown: bool = false;
var ofs_force_err: fw_core.err.Err = fw_core.err.ok;
var ofs_err_addr: usize = 0;

fn ofsStubReset() void {
    ofs_cell_count = 0;
    ofs_seen_count = 0;
    ofs_saw_unknown = false;
    ofs_force_err = fw_core.err.ok;
    ofs_err_addr = 0;
}

fn ofsStubSet(addr: usize, word: u32) void {
    if (ofs_cell_count < ofs_cells_max) {
        ofs_cells[ofs_cell_count] = .{ .addr = addr, .word = word };
        ofs_cell_count += 1;
    }
}

fn ofsStubSaw(addr: usize) bool {
    for (0..ofs_seen_count) |i| {
        if (ofs_seen[i] == addr) return true;
    }
    return false;
}

fn stubOfsReaderMap(addr: usize, out: ?*u32) callconv(.c) fw_core.err.Err {
    if (ofs_seen_count < ofs_cells_max) {
        ofs_seen[ofs_seen_count] = addr;
        ofs_seen_count += 1;
    }
    if (ofs_force_err != fw_core.err.ok and addr == ofs_err_addr) {
        return ofs_force_err;
    }
    for (0..ofs_cell_count) |i| {
        if (ofs_cells[i].addr == addr) {
            out.?.* = ofs_cells[i].word;
            return fw_core.err.ok;
        }
    }
    ofs_saw_unknown = true;
    out.?.* = ofs_unprogrammed_word;
    return fw_core.err.ok;
}

fn ofsStubInstallWdt0(ofs0: u32) void {
    ofsStubReset();
    ofsStubSet(ht.ra8_ofs0_addr, ofs0);
    _ = hal.direct.ra8_wdt_ofs_reader_set(stubOfsReaderMap);
}

fn ofsStubInstallWdt1(sel: u32, sec: u32, ns: u32) void {
    ofsStubReset();
    ofsStubSet(ht.ra8_ofs3_sel_addr, sel);
    ofsStubSet(ht.ra8_ofs3_sec_addr, sec);
    ofsStubSet(ht.ra8_ofs3_addr, ns);
    _ = hal.direct.ra8_wdt_ofs_reader_set(stubOfsReaderMap);
}

test "ra8_wdt_ofs_get null out rejected" {
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_wdt_ofs_get(@as(soc.wdt.Ra8WdtInstance, 0), null));
}

test "ra8_wdt_ofs_get oob instance rejected" {
    var out: ht.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_wdt_ofs_get(@as(soc.wdt.Ra8WdtInstance, soc.wdt.ra8_wdt_instance_count), &out),
    );
}

test "ra8_wdt_ofs_get(WDT0) reads OFS0 exactly once" {
    ofsStubInstallWdt0(0x00000000);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: ht.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt0, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expect(ofsStubSaw(ht.ra8_ofs0_addr));
    try std.testing.expectEqual(@as(usize, 1), ofs_seen_count);
    try std.testing.expectEqual(ht.ra8_wdt_ofs_strt_auto, out.start_mode);
    try std.testing.expect(out.auto_start);
}

test "ra8_wdt_ofs_get(WDT1) reads OFS3_SEL + OFS3_SEC + OFS3" {
    ofsStubInstallWdt1(0, 0, 0);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: ht.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt1, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expect(ofsStubSaw(ht.ra8_ofs3_sel_addr));
    try std.testing.expect(ofsStubSaw(ht.ra8_ofs3_sec_addr));
    try std.testing.expect(ofsStubSaw(ht.ra8_ofs3_addr));
    try std.testing.expectEqual(@as(usize, 3), ofs_seen_count);
}

test "ra8_wdt_ofs_get(WDT1) sel=0 takes OFS3_SEC" {
    ofsStubInstallWdt1(0, @as(u32, soc.wdt.ra8_wdt_ofs_field_mask), 0);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: ht.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt1, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expectEqual(ht.ra8_wdt_ofs_strt_register, out.start_mode);
    try std.testing.expect(!out.auto_start);
    try std.testing.expectEqual(@as(ht.Ra8WdtTimeoutSel, @intCast(soc.wdt.ra8_wdt_ofs_mask_tops)), out.cfg.timeout);
    try std.testing.expectEqual(@as(ht.Ra8WdtClockDiv, @intCast(soc.wdt.ra8_wdt_ofs_mask_cks)), out.cfg.clock_div);
}

test "ra8_wdt_ofs_get(WDT1) sel=1s takes OFS3" {
    ofsStubInstallWdt1(@as(u32, soc.wdt.ra8_wdt_ofs_field_mask), 0, @as(u32, soc.wdt.ra8_wdt_ofs_field_mask));
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: ht.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt1, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expectEqual(ht.ra8_wdt_ofs_strt_register, out.start_mode);
    try std.testing.expectEqual(@as(ht.Ra8WdtClockDiv, @intCast(soc.wdt.ra8_wdt_ofs_mask_cks)), out.cfg.clock_div);
}

test "ra8_wdt_ofs_get(WDT1) per-field selector mixes both copies" {
    const sel_tops_only: u32 = @as(u32, soc.wdt.ra8_wdt_ofs_mask_tops) << @intCast(soc.wdt.ra8_wdt_ofs_shift_tops);
    ofsStubInstallWdt1(sel_tops_only, @as(u32, soc.wdt.ra8_wdt_ofs_field_mask), 0);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: ht.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt1, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expectEqual(@as(ht.Ra8WdtTimeoutSel, 0), out.cfg.timeout);
    try std.testing.expectEqual(@as(ht.Ra8WdtClockDiv, @intCast(soc.wdt.ra8_wdt_ofs_mask_cks)), out.cfg.clock_div);
    try std.testing.expectEqual(@as(ht.Ra8WdtWindowEnd, @intCast(soc.wdt.ra8_wdt_ofs_mask_rpes)), out.cfg.window_end);
    try std.testing.expectEqual(@as(ht.Ra8WdtWindowStart, @intCast(soc.wdt.ra8_wdt_ofs_mask_rpss)), out.cfg.window_start);
    try std.testing.expectEqual(ht.ra8_wdt_ofs_strt_register, out.start_mode);
}

test "ra8_wdt_ofs_get(WDT1) rejects prohibited OFS3_SEL encodings" {
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);
    var out: ht.Ra8WdtOfsDecoded = .{};

    const uniform: u32 = @as(u32, soc.wdt.ra8_wdt_ofs_mask_tops) << @intCast(soc.wdt.ra8_wdt_ofs_shift_tops);
    ofsStubInstallWdt1(uniform, 0, 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt1, &out));

    const bad_sels = [_]u32{
        @as(u32, 1) << @intCast(soc.wdt.ra8_wdt_ofs_shift_tops),
        @as(u32, 1) << @intCast(soc.wdt.ra8_wdt_ofs_shift_cks),
        @as(u32, 1) << @intCast(soc.wdt.ra8_wdt_ofs_shift_rpes),
        @as(u32, 1) << @intCast(soc.wdt.ra8_wdt_ofs_shift_rpss),
    };
    for (bad_sels) |bad_sel| {
        ofsStubInstallWdt1(bad_sel, 0, 0);
        try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt1, &out));
    }
}

test "ra8_wdt_ofs_get propagates reader error from every word" {
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);
    var out: ht.Ra8WdtOfsDecoded = .{};

    for ([_]usize{ ht.ra8_ofs3_sel_addr, ht.ra8_ofs3_sec_addr, ht.ra8_ofs3_addr }) |err_addr| {
        ofsStubInstallWdt1(0, 0, 0);
        ofs_force_err = fw_core.err.hw_error;
        ofs_err_addr = err_addr;
        try std.testing.expectEqual(fw_core.err.hw_error, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt1, &out));
    }

    ofsStubInstallWdt0(0);
    ofs_force_err = fw_core.err.hw_error;
    ofs_err_addr = ht.ra8_ofs0_addr;
    try std.testing.expectEqual(fw_core.err.hw_error, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt0, &out));
}

test "ra8_wdt_ofs_get decodes register-start correctly" {
    const strt_set: u32 = @as(u32, soc.wdt.ra8_wdt_ofs_mask_strt) << @intCast(soc.wdt.ra8_wdt_ofs_shift_strt);
    ofsStubInstallWdt0(strt_set);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: ht.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_wdt_ofs_get(soc.wdt.ra8_wdt0, &out));
    try std.testing.expectEqual(ht.ra8_wdt_ofs_strt_register, out.start_mode);
    try std.testing.expect(!out.auto_start);
}
