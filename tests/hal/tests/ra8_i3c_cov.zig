//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage supplement for ra8_i3c -- drives branches not yet exercised by
//! ra8_i3c.zig.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const payload_byte: u8 = 0xAA;
const irq_out_of_range: u8 = 255;
const ibi_status_with_len: u32 = 0x00008409;
const ibi_status_error_a: u32 = 0x80000200;
const ibi_status_error_b: u32 = 0x80000400;
const probe_word: u32 = 0xDEADBEEF;

var cb_count: u32 = 0;
var cb_mask: u32 = 0;

fn stubCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    _ = ctx;
    cb_count += 1;
    cb_mask = mask;
}

const native_cfg: ht.Ra8I3cCfg = .{
    .mode = ht.ra8_i3c_mode_native,
    .bus_hz = 0,
    .pclka_hz = 0,
};

const i2c_cfg: ht.Ra8I3cCfg = .{
    .mode = ht.ra8_i3c_mode_i2c,
    .bus_hz = 100000,
    .pclka_hz = 8000000,
};

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    cb_count = 0;
    cb_mask = 0;
}

fn prepNative() !void {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
}

fn prepI2c() !void {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &i2c_cfg));
}

fn prepUninit() void {
    prep();
    _ = hal.direct.ra8_i3c_deinit(0);
}

test "i3c send_ccc large payload covers regular path + fifo partial" {
    try prepNative();
    const payload = [_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55 };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_send_ccc(0x80, 0x42, &payload, 5));
    try std.testing.expectEqual(@as(u32, 0x55), soc.i3c.ra8_i3c().*.NTDTBP0 & 0xFF);
}

test "i3c init i2c mode propagates internal error (line 319)" {
    prep();
    const i2c_fail_cfg: ht.Ra8I3cCfg = .{
        .mode = ht.ra8_i3c_mode_i2c,
        .bus_hz = 0,
        .pclka_hz = 8000000,
    };
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_init(0, &i2c_fail_cfg));
}

test "i3c deinit rejects out-of-range channel (line 345)" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_deinit(255));
}

test "i3c attach_handler rejects out-of-range channel (line 412)" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_attach_handler(255, null, null));
}

test "i3c dispatch: out-of-range channel + i2c-mode path" {
    prep();
    hal.direct.ra8_i3c_dispatch(irq_out_of_range);

    try prepI2c();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_attach_handler(0, stubCb, null));
    hal.direct.ra8_i3c_dispatch(0);
    try std.testing.expectEqual(@as(u32, 1), cb_count);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_attach_handler(0, null, null));
    hal.direct.ra8_i3c_dispatch(0);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
}

test "i3c recv_ccc: internal predicate triggers invalid_arg (line 593)" {
    try prepNative();
    var buf: [4]u8 = @splat(0);
    var got_len: u8 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_recv_ccc(0x8D, 0xFF, &buf, 4, &got_len));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_recv_ccc(0x8D, 0x10, &buf, 0, &got_len));
}

test "i3c write: oob channel / uninit / len overflow errors" {
    const dummy: u8 = payload_byte;

    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_write(255, 0x10, @ptrCast(&dummy), 1, false));

    prepUninit();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_i3c_write(0, 0x10, @ptrCast(&dummy), 1, false));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_write(0, 0x10, @ptrCast(&dummy), 0x10000, false));
}

test "i3c read: oob channel / uninit errors" {
    var buf: [4]u8 = @splat(0);

    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_read(255, 0x10, &buf, 4, false));

    prepUninit();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_i3c_read(0, 0x10, &buf, 4, false));
}

test "i3c transfer: oob channel / native-mode error paths" {
    var buf: [2]u8 = @splat(0);

    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_transfer(255, 0x10, null, 0, &buf, 2));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_i3c_transfer(0, 0x10, null, 0, &buf, 2));
}

test "i3c set_clock: full function coverage (lines 709-718)" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_set_clock(255, 100000, 8000000));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_i3c_set_clock(0, 100000, 8000000));

    try prepI2c();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_set_clock(0, 100000, 8000000));
}

test "i3c scan: oob channel / native-mode error returns" {
    var acked: bool = false;

    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_scan(255, 0x10, &acked));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_i3c_scan(0, 0x10, &acked));
}

test "i3c get_errors: full function coverage (lines 731-740)" {
    var mask: u8 = 0;

    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_get_errors(255, &mask));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_i3c_get_errors(0, &mask));

    try prepI2c();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_get_errors(0, &mask));
}

test "i3c clear_errors: full function coverage (lines 742-751)" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_clear_errors(255));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_i3c_clear_errors(0));

    try prepI2c();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_clear_errors(0));
}

test "i3c abort: full function coverage (lines 753-762)" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_abort(255));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_i3c_abort(0));
}

test "i3c peripheral_close: full function coverage (lines 787-796)" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_peripheral_close(255));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_i3c_peripheral_close(0));

    try prepI2c();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_peripheral_close(0));
}

test "i3c peripheral_send: full function coverage (lines 798-807)" {
    const data = [_]u8{0xA5};

    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_peripheral_send(255, &data, 1));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_i3c_peripheral_send(0, &data, 1));

    try prepI2c();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_peripheral_send(0, null, 0));
}

test "i3c peripheral_receive: full function coverage (lines 809-818)" {
    var buf: [1]u8 = @splat(0);

    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_peripheral_receive(255, &buf, 1));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_i3c_peripheral_receive(0, &buf, 1));

    try prepI2c();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_peripheral_receive(0, null, 0));
}

test "i3c peripheral_status: oob / native-mode error returns" {
    var mask: u8 = 0;

    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_peripheral_status(255, &mask));

    try prepNative();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_i3c_peripheral_status(0, &mask));
}

test "i3c ibi_read: hot-join type (line 939)" {
    try prepNative();
    soc.i3c.ra8_i3c().*.NTST = soc.i3c.ra8_i3c_ntst_ibiqeff_mask;
    soc.i3c.ra8_i3c().*.NIBIQP = ibi_status_error_a;

    var ibi: ht.Ra8I3cIbi = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_ibi_read(&ibi));
    try std.testing.expectEqual(ht.ra8_i3c_ibi_type_hot_join, ibi.type);
    try std.testing.expectEqual(@as(u8, 0), ibi.payload_len);
}

test "i3c ibi_read: main-request type (line 941)" {
    try prepNative();
    soc.i3c.ra8_i3c().*.NTST = soc.i3c.ra8_i3c_ntst_ibiqeff_mask;
    soc.i3c.ra8_i3c().*.NIBIQP = ibi_status_error_b;

    var ibi: ht.Ra8I3cIbi = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_ibi_read(&ibi));
    try std.testing.expectEqual(ht.ra8_i3c_ibi_type_main_request, ibi.type);
    try std.testing.expectEqual(@as(u8, 0), ibi.payload_len);
}

test "i3c ibi_read: payload length clamped to 8 (lines 947-948)" {
    try prepNative();
    soc.i3c.ra8_i3c().*.NTST = soc.i3c.ra8_i3c_ntst_ibiqeff_mask;
    soc.i3c.ra8_i3c().*.NIBIQP = ibi_status_with_len;
    soc.i3c.ra8_i3c().*.NTDTBP0 = probe_word;

    var ibi: ht.Ra8I3cIbi = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_ibi_read(&ibi));
    try std.testing.expectEqual(ht.ra8_i3c_ibi_type_interrupt, ibi.type);
    try std.testing.expectEqual(@as(u8, 8), ibi.payload_len);
}
