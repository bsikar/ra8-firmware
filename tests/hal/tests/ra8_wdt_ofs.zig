//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the OFSm option-setting decode in wdt_ofs_abi.zig.

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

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
var ofs_force_err: c.Ra8Err = c.k_ra8_ok;
var ofs_err_addr: usize = 0;

fn ofsStubReset() void {
    ofs_cell_count = 0;
    ofs_seen_count = 0;
    ofs_saw_unknown = false;
    ofs_force_err = c.k_ra8_ok;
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

fn stubOfsReaderMap(addr: usize, out: ?*u32) callconv(.c) c.Ra8Err {
    if (ofs_seen_count < ofs_cells_max) {
        ofs_seen[ofs_seen_count] = addr;
        ofs_seen_count += 1;
    }
    if (ofs_force_err != c.k_ra8_ok and addr == ofs_err_addr) {
        return ofs_force_err;
    }
    for (0..ofs_cell_count) |i| {
        if (ofs_cells[i].addr == addr) {
            out.?.* = ofs_cells[i].word;
            return c.k_ra8_ok;
        }
    }
    ofs_saw_unknown = true;
    out.?.* = ofs_unprogrammed_word;
    return c.k_ra8_ok;
}

fn ofsStubInstallWdt0(ofs0: u32) void {
    ofsStubReset();
    ofsStubSet(c.k_ra8_ofs0_addr, ofs0);
    _ = hal.direct.ra8_wdt_ofs_reader_set(stubOfsReaderMap);
}

fn ofsStubInstallWdt1(sel: u32, sec: u32, ns: u32) void {
    ofsStubReset();
    ofsStubSet(c.k_ra8_ofs3_sel_addr, sel);
    ofsStubSet(c.k_ra8_ofs3_sec_addr, sec);
    ofsStubSet(c.k_ra8_ofs3_addr, ns);
    _ = hal.direct.ra8_wdt_ofs_reader_set(stubOfsReaderMap);
}

test "ra8_wdt_ofs_get null out rejected" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_wdt_ofs_get(@as(c.Ra8WdtInstance, 0), null));
}

test "ra8_wdt_ofs_get oob instance rejected" {
    var out: c.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_wdt_ofs_get(@as(c.Ra8WdtInstance, c.k_ra8_wdt_instance_count), &out),
    );
}

test "ra8_wdt_ofs_get(WDT0) reads OFS0 exactly once" {
    ofsStubInstallWdt0(0x00000000);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: c.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt0, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expect(ofsStubSaw(c.k_ra8_ofs0_addr));
    try std.testing.expectEqual(@as(usize, 1), ofs_seen_count);
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_auto, out.start_mode);
    try std.testing.expect(out.auto_start);
}

test "ra8_wdt_ofs_get(WDT1) reads OFS3_SEL + OFS3_SEC + OFS3" {
    ofsStubInstallWdt1(0, 0, 0);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: c.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expect(ofsStubSaw(c.k_ra8_ofs3_sel_addr));
    try std.testing.expect(ofsStubSaw(c.k_ra8_ofs3_sec_addr));
    try std.testing.expect(ofsStubSaw(c.k_ra8_ofs3_addr));
    try std.testing.expectEqual(@as(usize, 3), ofs_seen_count);
}

test "ra8_wdt_ofs_get(WDT1) sel=0 takes OFS3_SEC" {
    ofsStubInstallWdt1(0, @as(u32, c.k_ra8_wdt_ofs_field_mask), 0);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: c.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_register, out.start_mode);
    try std.testing.expect(!out.auto_start);
    try std.testing.expectEqual(@as(c.Ra8WdtTimeoutSel, @intCast(c.k_ra8_wdt_ofs_mask_tops)), out.cfg.timeout);
    try std.testing.expectEqual(@as(c.Ra8WdtClockDiv, @intCast(c.k_ra8_wdt_ofs_mask_cks)), out.cfg.clock_div);
}

test "ra8_wdt_ofs_get(WDT1) sel=1s takes OFS3" {
    ofsStubInstallWdt1(@as(u32, c.k_ra8_wdt_ofs_field_mask), 0, @as(u32, c.k_ra8_wdt_ofs_field_mask));
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: c.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_register, out.start_mode);
    try std.testing.expectEqual(@as(c.Ra8WdtClockDiv, @intCast(c.k_ra8_wdt_ofs_mask_cks)), out.cfg.clock_div);
}

test "ra8_wdt_ofs_get(WDT1) per-field selector mixes both copies" {
    const sel_tops_only: u32 = @as(u32, c.k_ra8_wdt_ofs_mask_tops) << @intCast(c.k_ra8_wdt_ofs_shift_tops);
    ofsStubInstallWdt1(sel_tops_only, @as(u32, c.k_ra8_wdt_ofs_field_mask), 0);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: c.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    try std.testing.expect(!ofs_saw_unknown);
    try std.testing.expectEqual(@as(c.Ra8WdtTimeoutSel, 0), out.cfg.timeout);
    try std.testing.expectEqual(@as(c.Ra8WdtClockDiv, @intCast(c.k_ra8_wdt_ofs_mask_cks)), out.cfg.clock_div);
    try std.testing.expectEqual(@as(c.Ra8WdtWindowEnd, @intCast(c.k_ra8_wdt_ofs_mask_rpes)), out.cfg.window_end);
    try std.testing.expectEqual(@as(c.Ra8WdtWindowStart, @intCast(c.k_ra8_wdt_ofs_mask_rpss)), out.cfg.window_start);
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_register, out.start_mode);
}

test "ra8_wdt_ofs_get(WDT1) rejects prohibited OFS3_SEL encodings" {
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);
    var out: c.Ra8WdtOfsDecoded = .{};

    const uniform: u32 = @as(u32, c.k_ra8_wdt_ofs_mask_tops) << @intCast(c.k_ra8_wdt_ofs_shift_tops);
    ofsStubInstallWdt1(uniform, 0, 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));

    const bad_sels = [_]u32{
        @as(u32, 1) << @intCast(c.k_ra8_wdt_ofs_shift_tops),
        @as(u32, 1) << @intCast(c.k_ra8_wdt_ofs_shift_cks),
        @as(u32, 1) << @intCast(c.k_ra8_wdt_ofs_shift_rpes),
        @as(u32, 1) << @intCast(c.k_ra8_wdt_ofs_shift_rpss),
    };
    for (bad_sels) |bad_sel| {
        ofsStubInstallWdt1(bad_sel, 0, 0);
        try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    }
}

test "ra8_wdt_ofs_get propagates reader error from every word" {
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);
    var out: c.Ra8WdtOfsDecoded = .{};

    for ([_]usize{ c.k_ra8_ofs3_sel_addr, c.k_ra8_ofs3_sec_addr, c.k_ra8_ofs3_addr }) |err_addr| {
        ofsStubInstallWdt1(0, 0, 0);
        ofs_force_err = c.k_ra8_err_hw_error;
        ofs_err_addr = err_addr;
        try std.testing.expectEqual(c.k_ra8_err_hw_error, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    }

    ofsStubInstallWdt0(0);
    ofs_force_err = c.k_ra8_err_hw_error;
    ofs_err_addr = c.k_ra8_ofs0_addr;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt0, &out));
}

test "ra8_wdt_ofs_get decodes register-start correctly" {
    const strt_set: u32 = @as(u32, c.k_ra8_wdt_ofs_mask_strt) << @intCast(c.k_ra8_wdt_ofs_shift_strt);
    ofsStubInstallWdt0(strt_set);
    defer _ = hal.direct.ra8_wdt_ofs_reader_set(null);

    var out: c.Ra8WdtOfsDecoded = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_wdt_ofs_get(c.k_ra8_wdt0, &out));
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_register, out.start_mode);
    try std.testing.expect(!out.auto_start);
}
