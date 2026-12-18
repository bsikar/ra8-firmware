//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the OFSm option-setting decode in wdt_ofs_abi.zig.

const std = @import("std");
const c = @import("hal_part2_compat");

const OfsCell = struct {
    addr: usize = 0,
    word: u32 = 0,
};

const k_ofs_cells_max: usize = 4;
const k_ofs_unprogrammed_word: u32 = 0xDEADBEEF;

var s_ofs_cells: [k_ofs_cells_max]OfsCell = @splat(.{});
var s_ofs_cell_count: usize = 0;
var s_ofs_seen: [k_ofs_cells_max]usize = @splat(0);
var s_ofs_seen_count: usize = 0;
var s_ofs_saw_unknown: bool = false;
var s_ofs_force_err: c.ra8_err_t = c.k_ra8_ok;
var s_ofs_err_addr: usize = 0;

fn ofsStubReset() void {
    s_ofs_cell_count = 0;
    s_ofs_seen_count = 0;
    s_ofs_saw_unknown = false;
    s_ofs_force_err = c.k_ra8_ok;
    s_ofs_err_addr = 0;
}

fn ofsStubSet(addr: usize, word: u32) void {
    if (s_ofs_cell_count < k_ofs_cells_max) {
        s_ofs_cells[s_ofs_cell_count] = .{ .addr = addr, .word = word };
        s_ofs_cell_count += 1;
    }
}

fn ofsStubSaw(addr: usize) bool {
    for (0..s_ofs_seen_count) |i| {
        if (s_ofs_seen[i] == addr) return true;
    }
    return false;
}

fn stubOfsReaderMap(addr: usize, out: [*c]u32) callconv(.c) c.ra8_err_t {
    if (s_ofs_seen_count < k_ofs_cells_max) {
        s_ofs_seen[s_ofs_seen_count] = addr;
        s_ofs_seen_count += 1;
    }
    if (s_ofs_force_err != c.k_ra8_ok and addr == s_ofs_err_addr) {
        return s_ofs_force_err;
    }
    for (0..s_ofs_cell_count) |i| {
        if (s_ofs_cells[i].addr == addr) {
            out.* = s_ofs_cells[i].word;
            return c.k_ra8_ok;
        }
    }
    s_ofs_saw_unknown = true;
    out.* = k_ofs_unprogrammed_word;
    return c.k_ra8_ok;
}

fn ofsStubInstallWdt0(ofs0: u32) void {
    ofsStubReset();
    ofsStubSet(c.k_ra8_ofs0_addr, ofs0);
    _ = c.ra8_wdt_ofs_reader_set(stubOfsReaderMap);
}

fn ofsStubInstallWdt1(sel: u32, sec: u32, ns: u32) void {
    ofsStubReset();
    ofsStubSet(c.k_ra8_ofs3_sel_addr, sel);
    ofsStubSet(c.k_ra8_ofs3_sec_addr, sec);
    ofsStubSet(c.k_ra8_ofs3_addr, ns);
    _ = c.ra8_wdt_ofs_reader_set(stubOfsReaderMap);
}

test "ra8_wdt_ofs_get null out rejected" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_wdt_ofs_get(@as(c.ra8_wdt_instance_t, 0), null));
}

test "ra8_wdt_ofs_get oob instance rejected" {
    var out: c.ra8_wdt_ofs_decoded_t = std.mem.zeroes(c.ra8_wdt_ofs_decoded_t);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_wdt_ofs_get(@as(c.ra8_wdt_instance_t, c.k_ra8_wdt_instance_count), &out),
    );
}

test "ra8_wdt_ofs_get(WDT0) reads OFS0 exactly once" {
    ofsStubInstallWdt0(0x00000000);
    defer _ = c.ra8_wdt_ofs_reader_set(null);

    var out: c.ra8_wdt_ofs_decoded_t = std.mem.zeroes(c.ra8_wdt_ofs_decoded_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_wdt_ofs_get(c.k_ra8_wdt0, &out));
    try std.testing.expect(!s_ofs_saw_unknown);
    try std.testing.expect(ofsStubSaw(c.k_ra8_ofs0_addr));
    try std.testing.expectEqual(@as(usize, 1), s_ofs_seen_count);
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_auto, out.start_mode);
    try std.testing.expect(out.auto_start);
}

test "ra8_wdt_ofs_get(WDT1) reads OFS3_SEL + OFS3_SEC + OFS3" {
    ofsStubInstallWdt1(0, 0, 0);
    defer _ = c.ra8_wdt_ofs_reader_set(null);

    var out: c.ra8_wdt_ofs_decoded_t = std.mem.zeroes(c.ra8_wdt_ofs_decoded_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    try std.testing.expect(!s_ofs_saw_unknown);
    try std.testing.expect(ofsStubSaw(c.k_ra8_ofs3_sel_addr));
    try std.testing.expect(ofsStubSaw(c.k_ra8_ofs3_sec_addr));
    try std.testing.expect(ofsStubSaw(c.k_ra8_ofs3_addr));
    try std.testing.expectEqual(@as(usize, 3), s_ofs_seen_count);
}

test "ra8_wdt_ofs_get(WDT1) sel=0 takes OFS3_SEC" {
    ofsStubInstallWdt1(0, @as(u32, c.k_ra8_wdt_ofs_field_mask), 0);
    defer _ = c.ra8_wdt_ofs_reader_set(null);

    var out: c.ra8_wdt_ofs_decoded_t = std.mem.zeroes(c.ra8_wdt_ofs_decoded_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    try std.testing.expect(!s_ofs_saw_unknown);
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_register, out.start_mode);
    try std.testing.expect(!out.auto_start);
    try std.testing.expectEqual(@as(c.ra8_wdt_timeout_sel_t, @intCast(c.k_ra8_wdt_ofs_mask_tops)), out.cfg.timeout);
    try std.testing.expectEqual(@as(c.ra8_wdt_clock_div_t, @intCast(c.k_ra8_wdt_ofs_mask_cks)), out.cfg.clock_div);
}

test "ra8_wdt_ofs_get(WDT1) sel=1s takes OFS3" {
    ofsStubInstallWdt1(@as(u32, c.k_ra8_wdt_ofs_field_mask), 0, @as(u32, c.k_ra8_wdt_ofs_field_mask));
    defer _ = c.ra8_wdt_ofs_reader_set(null);

    var out: c.ra8_wdt_ofs_decoded_t = std.mem.zeroes(c.ra8_wdt_ofs_decoded_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    try std.testing.expect(!s_ofs_saw_unknown);
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_register, out.start_mode);
    try std.testing.expectEqual(@as(c.ra8_wdt_clock_div_t, @intCast(c.k_ra8_wdt_ofs_mask_cks)), out.cfg.clock_div);
}

test "ra8_wdt_ofs_get(WDT1) per-field selector mixes both copies" {
    const sel_tops_only: u32 = @as(u32, c.k_ra8_wdt_ofs_mask_tops) << @intCast(c.k_ra8_wdt_ofs_shift_tops);
    ofsStubInstallWdt1(sel_tops_only, @as(u32, c.k_ra8_wdt_ofs_field_mask), 0);
    defer _ = c.ra8_wdt_ofs_reader_set(null);

    var out: c.ra8_wdt_ofs_decoded_t = std.mem.zeroes(c.ra8_wdt_ofs_decoded_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    try std.testing.expect(!s_ofs_saw_unknown);
    try std.testing.expectEqual(@as(c.ra8_wdt_timeout_sel_t, 0), out.cfg.timeout);
    try std.testing.expectEqual(@as(c.ra8_wdt_clock_div_t, @intCast(c.k_ra8_wdt_ofs_mask_cks)), out.cfg.clock_div);
    try std.testing.expectEqual(@as(c.ra8_wdt_window_end_t, @intCast(c.k_ra8_wdt_ofs_mask_rpes)), out.cfg.window_end);
    try std.testing.expectEqual(@as(c.ra8_wdt_window_start_t, @intCast(c.k_ra8_wdt_ofs_mask_rpss)), out.cfg.window_start);
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_register, out.start_mode);
}

test "ra8_wdt_ofs_get(WDT1) rejects prohibited OFS3_SEL encodings" {
    defer _ = c.ra8_wdt_ofs_reader_set(null);
    var out: c.ra8_wdt_ofs_decoded_t = std.mem.zeroes(c.ra8_wdt_ofs_decoded_t);

    const uniform: u32 = @as(u32, c.k_ra8_wdt_ofs_mask_tops) << @intCast(c.k_ra8_wdt_ofs_shift_tops);
    ofsStubInstallWdt1(uniform, 0, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));

    const bad_sels = [_]u32{
        @as(u32, 1) << @intCast(c.k_ra8_wdt_ofs_shift_tops),
        @as(u32, 1) << @intCast(c.k_ra8_wdt_ofs_shift_cks),
        @as(u32, 1) << @intCast(c.k_ra8_wdt_ofs_shift_rpes),
        @as(u32, 1) << @intCast(c.k_ra8_wdt_ofs_shift_rpss),
    };
    for (bad_sels) |bad_sel| {
        ofsStubInstallWdt1(bad_sel, 0, 0);
        try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    }
}

test "ra8_wdt_ofs_get propagates reader error from every word" {
    defer _ = c.ra8_wdt_ofs_reader_set(null);
    var out: c.ra8_wdt_ofs_decoded_t = std.mem.zeroes(c.ra8_wdt_ofs_decoded_t);

    for ([_]usize{ c.k_ra8_ofs3_sel_addr, c.k_ra8_ofs3_sec_addr, c.k_ra8_ofs3_addr }) |err_addr| {
        ofsStubInstallWdt1(0, 0, 0);
        s_ofs_force_err = c.k_ra8_err_hw_error;
        s_ofs_err_addr = err_addr;
        try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_wdt_ofs_get(c.k_ra8_wdt1, &out));
    }

    ofsStubInstallWdt0(0);
    s_ofs_force_err = c.k_ra8_err_hw_error;
    s_ofs_err_addr = c.k_ra8_ofs0_addr;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_wdt_ofs_get(c.k_ra8_wdt0, &out));
}

test "ra8_wdt_ofs_get decodes register-start correctly" {
    const strt_set: u32 = @as(u32, c.k_ra8_wdt_ofs_mask_strt) << @intCast(c.k_ra8_wdt_ofs_shift_strt);
    ofsStubInstallWdt0(strt_set);
    defer _ = c.ra8_wdt_ofs_reader_set(null);

    var out: c.ra8_wdt_ofs_decoded_t = std.mem.zeroes(c.ra8_wdt_ofs_decoded_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_wdt_ofs_get(c.k_ra8_wdt0, &out));
    try std.testing.expectEqual(c.k_ra8_wdt_ofs_strt_register, out.start_mode);
    try std.testing.expect(!out.auto_start);
}
