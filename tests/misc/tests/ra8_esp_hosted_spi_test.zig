// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_esp_hosted_spi.c`.

const std = @import("std");
const c = @import("misc_part2_esp_compat");
const fw_core = @import("fw_core");

const k_spi_test_events_max: usize = 8;
const k_spi_test_frame_bytes: u32 = 1600;
const k_spi_test_oversize: u32 = 1601;
const k_spi_test_short_len: u32 = 12;
const k_spi_test_pclk_hz: u32 = 100_000_000;
const k_spi_test_sck_hz: u32 = 5_000_000;
const k_spi_test_bad_channel: u8 = 9;
const k_spi_test_tx_stamp: u8 = 0xA5;
const k_spi_test_rx_stamp: u8 = 0x5A;
const k_spi_test_alien: usize = 0xDEAD;
const k_spi_test_cs_setup_us: c_uint = 25;

const SpiTestEvent = enum(u8) {
    none = 0,
    cs_low = 1,
    cs_high = 2,
    xfer = 3,
    cs_init = 4,
    cs_free = 5,
    usleep = 6,
};

var s_events: [k_spi_test_events_max]u8 = @splat(0);
var s_event_count: u32 = 0;
var s_seen_cs_setup_us: c_uint = 0;
var s_seen_len: u32 = 0;
var s_seen_width: u8 = 0;
var s_bus_result: c.ra8_err_t = 0;
var s_seen_tx: ?*const anyopaque = null;
var s_tx_frame: [k_spi_test_frame_bytes]u8 = @splat(0);
var s_rx_frame: [k_spi_test_frame_bytes]u8 = @splat(0);

fn internalLogEvent(event: SpiTestEvent) void {
    if (s_event_count < k_spi_test_events_max) {
        s_events[s_event_count] = @backingInt(event);
        s_event_count += 1;
    }
}

fn internalMockOutputInit(ctx: ?*anyopaque, pin: c.ra8_port_pin_t, init_level: c.ra8_level_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = pin;
    _ = init_level;
    internalLogEvent(.cs_init);
    return c.k_ra8_ok;
}

fn internalMockWrite(ctx: ?*anyopaque, pin: c.ra8_port_pin_t, level: c.ra8_level_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = pin;
    internalLogEvent(if (level == c.k_ra8_level_low) .cs_low else .cs_high);
    return c.k_ra8_ok;
}

fn internalMockRead(ctx: ?*anyopaque, pin: c.ra8_port_pin_t, out_level: [*c]c.ra8_level_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = pin;
    if (out_level != null) {
        out_level.* = c.k_ra8_level_high;
    }
    return c.k_ra8_ok;
}

fn internalMockToggle(ctx: ?*anyopaque, pin: c.ra8_port_pin_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = pin;
    return c.k_ra8_ok;
}

fn internalMockInputInit(ctx: ?*anyopaque, pin: c.ra8_port_pin_t, pull: c.ra8_pin_pull_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = pin;
    _ = pull;
    return c.k_ra8_ok;
}

fn internalMockRelease(ctx: ?*anyopaque, pin: c.ra8_port_pin_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = pin;
    internalLogEvent(.cs_free);
    return c.k_ra8_ok;
}

const s_mock_pin_if: c.ra8_pin_interface_t = .{
    .output_init = internalMockOutputInit,
    .input_init = internalMockInputInit,
    .write = internalMockWrite,
    .read = internalMockRead,
    .toggle = internalMockToggle,
    .release = internalMockRelease,
    .ctx = null,
};

fn internalMockXfer8(ctx: ?*anyopaque, tx: u8, rx: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = tx;
    if (rx != null) {
        rx.* = 0;
    }
    return c.k_ra8_err_not_supported;
}

fn internalMockWriteRead(
    ctx: ?*anyopaque,
    tx: ?*const anyopaque,
    rx: ?*anyopaque,
    len: u32,
    width: c.ra8_spi_bit_width_t,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    internalLogEvent(.xfer);
    s_seen_len = len;
    s_seen_width = @intCast(width);
    s_seen_tx = tx;
    if (rx != null and len > 0) {
        const dst: [*]u8 = @ptrCast(rx.?);
        @memset(dst[0..len], k_spi_test_rx_stamp);
    }
    return s_bus_result;
}

fn internalMockSetClock(ctx: ?*anyopaque, baud_hz: u32, pclk_hz: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = baud_hz;
    _ = pclk_hz;
    return c.k_ra8_ok;
}

fn internalMockUsleep(usec: c_uint) callconv(.c) c_uint {
    s_seen_cs_setup_us = usec;
    internalLogEvent(.usleep);
    return usec;
}

const s_mock_iface: c.ra8_io_spi_bus_iface_t = .{
    .xfer8 = internalMockXfer8,
    .write_read = internalMockWriteRead,
    .set_clock = internalMockSetClock,
};

const s_mock_bus: c.ra8_io_spi_bus_t = .{
    .iface = &s_mock_iface,
    .ctx = null,
};

fn internalBoundVtable() !c.hosted_osi_funcs_t {
    var funcs = std.mem.zeroes(c.hosted_osi_funcs_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_spi_bind(&funcs));
    return funcs;
}

fn internalMakeCtx(len: u32) c.struct_hosted_transport_context_t {
    return .{
        .tx_buf = &s_tx_frame,
        .tx_buf_size = len,
        .rx_buf = &s_rx_frame,
    };
}

fn internalResetState() void {
    if (c.priv_ra8_esp_hosted_spi_is_open()) {
        _ = c.priv_ra8_esp_hosted_spi_close();
    }
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    @memset(&s_events, @backingInt(SpiTestEvent.none));
    s_event_count = 0;
    s_seen_cs_setup_us = 0;
    s_seen_len = 0;
    s_seen_width = 0;
    s_seen_tx = null;
    s_bus_result = c.k_ra8_ok;
    @memset(&s_tx_frame, k_spi_test_tx_stamp);
    @memset(&s_rx_frame, 0);
    c.priv_ra8_esp_hosted_spi_set_pin_interface(&s_mock_pin_if);
    c.priv_ra8_esp_hosted_spi_set_bus(&s_mock_bus);
}

test "esp_hosted spi: bind populates the three transport rows" {
    internalResetState();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_spi_bind(null));

    var funcs = std.mem.zeroes(c.hosted_osi_funcs_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_spi_bind(&funcs));
    try std.testing.expect(funcs._h_bus_init != null);
    try std.testing.expect(funcs._h_bus_deinit != null);
    try std.testing.expect(funcs._h_do_bus_transfer != null);
    try std.testing.expect(funcs._h_read_gpio == null);
}

test "esp_hosted spi: the transfer slot rejects every malformed frame" {
    internalResetState();
    const f = try internalBoundVtable();

    try std.testing.expectEqual(c.RET_INVALID, f._h_do_bus_transfer.?(null));

    var ctx = internalMakeCtx(k_spi_test_frame_bytes);
    ctx.tx_buf = null;
    try std.testing.expectEqual(c.RET_INVALID, f._h_do_bus_transfer.?(&ctx));

    ctx = internalMakeCtx(k_spi_test_frame_bytes);
    ctx.rx_buf = null;
    try std.testing.expectEqual(c.RET_INVALID, f._h_do_bus_transfer.?(&ctx));

    ctx = internalMakeCtx(0);
    try std.testing.expectEqual(c.RET_INVALID, f._h_do_bus_transfer.?(&ctx));

    ctx = internalMakeCtx(k_spi_test_oversize);
    try std.testing.expectEqual(c.RET_INVALID, f._h_do_bus_transfer.?(&ctx));

    try std.testing.expectEqual(@as(u32, 0), s_event_count);
}

test "esp_hosted spi: a good frame is clocked between chip-select edges" {
    internalResetState();
    const f = try internalBoundVtable();
    var ctx = internalMakeCtx(k_spi_test_frame_bytes);

    try std.testing.expectEqual(c.RET_OK, f._h_do_bus_transfer.?(&ctx));

    try std.testing.expectEqual(@as(u32, 3), s_event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_low), s_events[0]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.xfer), s_events[1]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_high), s_events[2]);

    try std.testing.expectEqual(k_spi_test_frame_bytes, s_seen_len);
    try std.testing.expectEqual(@as(u8, c.k_ra8_spi_width_8), s_seen_width);
    try std.testing.expect(@as(?*const anyopaque, &s_tx_frame) == s_seen_tx);
    try std.testing.expectEqual(k_spi_test_rx_stamp, s_rx_frame[0]);
    try std.testing.expectEqual(k_spi_test_rx_stamp, s_rx_frame[k_spi_test_frame_bytes - 1]);

    internalResetState();
    ctx = internalMakeCtx(k_spi_test_short_len);
    try std.testing.expectEqual(c.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(k_spi_test_short_len, s_seen_len);
}

test "esp_hosted spi: a backend error still releases the chip select" {
    internalResetState();
    const f = try internalBoundVtable();
    var ctx = internalMakeCtx(k_spi_test_frame_bytes);

    s_bus_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.RET_FAIL, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 3), s_event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_low), s_events[0]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.xfer), s_events[1]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_high), s_events[2]);
}

test "esp_hosted spi: no bound bus means refuse, not clock a dead channel" {
    internalResetState();
    const f = try internalBoundVtable();
    var ctx = internalMakeCtx(k_spi_test_frame_bytes);

    c.priv_ra8_esp_hosted_spi_set_bus(null);
    try std.testing.expectEqual(c.RET_FAIL, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 0), s_event_count);

    try std.testing.expect(f._h_bus_init.?() == null);

    c.priv_ra8_esp_hosted_spi_set_bus(&s_mock_bus);
    try std.testing.expect(f._h_bus_init.?() != null);
}

test "esp_hosted spi: bus deinit only accepts the handle it issued" {
    internalResetState();
    const f = try internalBoundVtable();

    try std.testing.expectEqual(c.RET_INVALID, f._h_bus_deinit.?(null));
    try std.testing.expectEqual(c.RET_INVALID, f._h_bus_deinit.?(@ptrFromInt(k_spi_test_alien)));

    const handle = f._h_bus_init.?();
    try std.testing.expect(handle != null);
    try std.testing.expectEqual(c.RET_FAIL, f._h_bus_deinit.?(handle));
}

test "esp_hosted spi: open rejects dead clocks and the wrong connector" {
    internalResetState();
    const channel: u8 = @intCast(c.k_ra8_board_pmod1_sci_channel);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_spi_open(channel, 0, k_spi_test_sck_hz));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_spi_open(channel, k_spi_test_pclk_hz, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_ra8_esp_hosted_spi_open(k_spi_test_bad_channel, k_spi_test_pclk_hz, k_spi_test_sck_hz),
    );
    try std.testing.expect(!c.priv_ra8_esp_hosted_spi_is_open());
    try std.testing.expectEqual(@as(u32, 0), s_event_count);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.priv_ra8_esp_hosted_spi_close());
}

test "esp_hosted spi: open, refuse to re-open, close, refuse to re-close" {
    internalResetState();
    const channel: u8 = @intCast(c.k_ra8_board_pmod1_sci_channel);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_esp_hosted_spi_open(channel, k_spi_test_pclk_hz, k_spi_test_sck_hz),
    );
    try std.testing.expect(c.priv_ra8_esp_hosted_spi_is_open());
    try std.testing.expectEqual(@as(u32, 1), s_event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_init), s_events[0]);
    try std.testing.expect(fw_core.pin_validator.isClaimed(@intCast(c.k_ra8_board_pmod1_spi_sck)));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.priv_ra8_esp_hosted_spi_open(channel, k_spi_test_pclk_hz, k_spi_test_sck_hz),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_spi_close());
    try std.testing.expect(!c.priv_ra8_esp_hosted_spi_is_open());
    try std.testing.expectEqual(@as(u32, 2), s_event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_free), s_events[1]);
    try std.testing.expect(!fw_core.pin_validator.isClaimed(@intCast(c.k_ra8_board_pmod1_spi_sck)));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(@intCast(c.k_ra8_esp_hosted_pin_chip_select)));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.priv_ra8_esp_hosted_spi_close());
}

test "esp_hosted spi: the chip-select seam falls back on the HAL" {
    internalResetState();
    const f = try internalBoundVtable();
    var ctx = internalMakeCtx(k_spi_test_short_len);

    c.priv_ra8_esp_hosted_spi_set_pin_interface(null);
    try std.testing.expectEqual(c.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 1), s_event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.xfer), s_events[0]);

    c.priv_ra8_esp_hosted_spi_set_pin_interface(&s_mock_pin_if);
}

test "esp_hosted spi: CS setup delay runs between CS-low and SCK xfer" {
    internalResetState();
    const f = try internalBoundVtable();
    var ctx = internalMakeCtx(k_spi_test_frame_bytes);

    const saved_funcs = c.g_h.funcs;
    try std.testing.expect(saved_funcs != null);

    var spy_funcs = saved_funcs[0];
    spy_funcs._h_usleep = internalMockUsleep;
    c.g_h.funcs = &spy_funcs;

    try std.testing.expectEqual(c.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 4), s_event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_low), s_events[0]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.usleep), s_events[1]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.xfer), s_events[2]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_high), s_events[3]);
    try std.testing.expectEqual(k_spi_test_cs_setup_us, s_seen_cs_setup_us);

    internalResetState();
    c.g_h.funcs = null;
    try std.testing.expectEqual(c.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 3), s_event_count);
    try std.testing.expectEqual(@as(c_uint, 0), s_seen_cs_setup_us);

    internalResetState();
    spy_funcs._h_usleep = null;
    c.g_h.funcs = &spy_funcs;
    try std.testing.expectEqual(c.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 3), s_event_count);
    try std.testing.expectEqual(@as(c_uint, 0), s_seen_cs_setup_us);

    c.g_h.funcs = saved_funcs;
}
