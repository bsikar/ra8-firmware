// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_esp_hosted_spi`.

const std = @import("std");
const ep = @import("ra8_c6proto").esp_port;
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const ra8_io = @import("ra8_io");
const fw_core = @import("fw_core");

const spi_test_events_max: usize = 8;
const spi_test_frame_bytes: u32 = 1600;
const spi_test_oversize: u32 = 1601;
const spi_test_short_len: u32 = 12;
const spi_test_pclk_hz: u32 = 100_000_000;
const spi_test_sck_hz: u32 = 5_000_000;
const spi_test_bad_channel: u8 = 9;
const spi_test_tx_stamp: u8 = 0xA5;
const spi_test_rx_stamp: u8 = 0x5A;
const spi_test_alien: usize = 0xDEAD;
const spi_test_cs_setup_us: u32 = 25;

const SpiTestEvent = enum(u8) {
    none = 0,
    cs_low = 1,
    cs_high = 2,
    xfer = 3,
    cs_init = 4,
    cs_free = 5,
    usleep = 6,
};

var events: [spi_test_events_max]u8 = @splat(0);
var event_count: u32 = 0;
var seen_cs_setup_us: u32 = 0;
var seen_len: u32 = 0;
var seen_width: u8 = 0;
var bus_result: err.Err = 0;
var seen_tx: ?*const anyopaque = null;
var tx_frame: [spi_test_frame_bytes]u8 = @splat(0);
var rx_frame: [spi_test_frame_bytes]u8 = @splat(0);

fn logEvent(event: SpiTestEvent) void {
    if (event_count < spi_test_events_max) {
        events[event_count] = @backingInt(event);
        event_count += 1;
    }
}

fn mockOutputInit(ctx: ?*anyopaque, pin: ep.types.PortPin, init_level: ep.types.Level) callconv(.c) err.Err {
    _ = ctx;
    _ = pin;
    _ = init_level;
    logEvent(.cs_init);
    return err.ok;
}

fn mockWrite(ctx: ?*anyopaque, pin: ep.types.PortPin, level: ep.types.Level) callconv(.c) err.Err {
    _ = ctx;
    _ = pin;
    logEvent(if (level == ep.types.ra8_level_low) .cs_low else .cs_high);
    return err.ok;
}

fn mockRead(ctx: ?*anyopaque, pin: ep.types.PortPin, out_level: ?*ep.types.Level) callconv(.c) err.Err {
    _ = ctx;
    _ = pin;
    if (out_level != null) {
        out_level.?.* = ep.types.ra8_level_high;
    }
    return err.ok;
}

fn mockToggle(ctx: ?*anyopaque, pin: ep.types.PortPin) callconv(.c) err.Err {
    _ = ctx;
    _ = pin;
    return err.ok;
}

fn mockInputInit(ctx: ?*anyopaque, pin: ep.types.PortPin, pull: ep.types.PinPull) callconv(.c) err.Err {
    _ = ctx;
    _ = pin;
    _ = pull;
    return err.ok;
}

fn mockRelease(ctx: ?*anyopaque, pin: ep.types.PortPin) callconv(.c) err.Err {
    _ = ctx;
    _ = pin;
    logEvent(.cs_free);
    return err.ok;
}

const mock_pin_if: ep.types.Ra8PinInterface = .{
    .output_init = mockOutputInit,
    .input_init = mockInputInit,
    .write = mockWrite,
    .read = mockRead,
    .toggle = mockToggle,
    .release = mockRelease,
    .ctx = null,
};

fn mockXfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) callconv(.c) err.Err {
    _ = ctx;
    _ = tx;
    if (rx != null) {
        rx.?.* = 0;
    }
    return err.not_supported;
}

fn mockWriteRead(
    ctx: ?*anyopaque,
    tx: ?*const anyopaque,
    rx: ?*anyopaque,
    len: u32,
    width: u8,
) callconv(.c) err.Err {
    _ = ctx;
    logEvent(.xfer);
    seen_len = len;
    seen_width = @intCast(width);
    seen_tx = tx;
    if (rx != null and len > 0) {
        const dst: [*]u8 = @ptrCast(rx.?);
        @memset(dst[0..len], spi_test_rx_stamp);
    }
    return bus_result;
}

fn mockSetClock(ctx: ?*anyopaque, baud_hz: u32, pclk_hz: u32) callconv(.c) err.Err {
    _ = ctx;
    _ = baud_hz;
    _ = pclk_hz;
    return err.ok;
}

fn mockUsleep(usec: c_uint) callconv(.c) c_uint {
    seen_cs_setup_us = usec;
    logEvent(.usleep);
    return usec;
}

const mock_iface: ra8_io.spi_bus_mod.Iface = .{
    .xfer8 = mockXfer8,
    .write_read = mockWriteRead,
    .set_clock = mockSetClock,
};

const mock_bus: ra8_io.spi_bus_mod.Bus = .{
    .iface = &mock_iface,
    .ctx = null,
};

fn boundVtable() !ep.types.HostedOsiFuncs {
    var funcs: ep.types.HostedOsiFuncs = .{};
    try std.testing.expectEqual(err.ok, ep.spi.spiBind(&funcs));
    return funcs;
}

fn makeCtx(len: u32) ep.types.HostedTransportContext {
    return .{
        .tx_buf = &tx_frame,
        .tx_buf_size = len,
        .rx_buf = &rx_frame,
    };
}

fn resetState() void {
    if (ep.spi.spiIsOpen()) {
        _ = ep.spi.spiClose();
    }
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    @memset(&events, @backingInt(SpiTestEvent.none));
    event_count = 0;
    seen_cs_setup_us = 0;
    seen_len = 0;
    seen_width = 0;
    seen_tx = null;
    bus_result = err.ok;
    @memset(&tx_frame, spi_test_tx_stamp);
    @memset(&rx_frame, 0);
    ep.spi.spiSetPinInterface(&mock_pin_if);
    ep.spi.spiSetBus(@ptrCast(&mock_bus));
}

test "esp_hosted spi: bind populates the three transport rows" {
    resetState();
    try std.testing.expectEqual(err.null_ptr, ep.spi.spiBind(null));

    var funcs: ep.types.HostedOsiFuncs = .{};
    try std.testing.expectEqual(err.ok, ep.spi.spiBind(&funcs));
    try std.testing.expect(funcs._h_bus_init != null);
    try std.testing.expect(funcs._h_bus_deinit != null);
    try std.testing.expect(funcs._h_do_bus_transfer != null);
    try std.testing.expect(funcs._h_read_gpio == null);
}

test "esp_hosted spi: the transfer slot rejects every malformed frame" {
    resetState();
    const f = try boundVtable();

    try std.testing.expectEqual(ep.types.RET_INVALID, f._h_do_bus_transfer.?(null));

    var ctx = makeCtx(spi_test_frame_bytes);
    ctx.tx_buf = null;
    try std.testing.expectEqual(ep.types.RET_INVALID, f._h_do_bus_transfer.?(&ctx));

    ctx = makeCtx(spi_test_frame_bytes);
    ctx.rx_buf = null;
    try std.testing.expectEqual(ep.types.RET_INVALID, f._h_do_bus_transfer.?(&ctx));

    ctx = makeCtx(0);
    try std.testing.expectEqual(ep.types.RET_INVALID, f._h_do_bus_transfer.?(&ctx));

    ctx = makeCtx(spi_test_oversize);
    try std.testing.expectEqual(ep.types.RET_INVALID, f._h_do_bus_transfer.?(&ctx));

    try std.testing.expectEqual(@as(u32, 0), event_count);
}

test "esp_hosted spi: a good frame is clocked between chip-select edges" {
    resetState();
    const f = try boundVtable();
    var ctx = makeCtx(spi_test_frame_bytes);

    try std.testing.expectEqual(ep.types.RET_OK, f._h_do_bus_transfer.?(&ctx));

    try std.testing.expectEqual(@as(u32, 3), event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_low), events[0]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.xfer), events[1]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_high), events[2]);

    try std.testing.expectEqual(spi_test_frame_bytes, seen_len);
    try std.testing.expectEqual(@as(u8, ep.types.ra8_spi_width_8), seen_width);
    try std.testing.expect(@as(?*const anyopaque, &tx_frame) == seen_tx);
    try std.testing.expectEqual(spi_test_rx_stamp, rx_frame[0]);
    try std.testing.expectEqual(spi_test_rx_stamp, rx_frame[spi_test_frame_bytes - 1]);

    resetState();
    ctx = makeCtx(spi_test_short_len);
    try std.testing.expectEqual(ep.types.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(spi_test_short_len, seen_len);
}

test "esp_hosted spi: a backend error still releases the chip select" {
    resetState();
    const f = try boundVtable();
    var ctx = makeCtx(spi_test_frame_bytes);

    bus_result = err.hw_timeout;
    try std.testing.expectEqual(ep.types.RET_FAIL, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 3), event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_low), events[0]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.xfer), events[1]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_high), events[2]);
}

test "esp_hosted spi: no bound bus means refuse, not clock a dead channel" {
    resetState();
    const f = try boundVtable();
    var ctx = makeCtx(spi_test_frame_bytes);

    ep.spi.spiSetBus(null);
    try std.testing.expectEqual(ep.types.RET_FAIL, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 0), event_count);

    try std.testing.expect(f._h_bus_init.?() == null);

    ep.spi.spiSetBus(@ptrCast(&mock_bus));
    try std.testing.expect(f._h_bus_init.?() != null);
}

test "esp_hosted spi: bus deinit only accepts the handle it issued" {
    resetState();
    const f = try boundVtable();

    try std.testing.expectEqual(ep.types.RET_INVALID, f._h_bus_deinit.?(null));
    try std.testing.expectEqual(ep.types.RET_INVALID, f._h_bus_deinit.?(@ptrFromInt(spi_test_alien)));

    const handle = f._h_bus_init.?();
    try std.testing.expect(handle != null);
    try std.testing.expectEqual(ep.types.RET_FAIL, f._h_bus_deinit.?(handle));
}

test "esp_hosted spi: open rejects dead clocks and the wrong connector" {
    resetState();
    const channel: u8 = @intCast(ep.types.ra8_board_pmod1_sci_channel);

    try std.testing.expectEqual(err.invalid_arg, ep.spi.spiOpen(channel, 0, spi_test_sck_hz));
    try std.testing.expectEqual(err.invalid_arg, ep.spi.spiOpen(channel, spi_test_pclk_hz, 0));
    try std.testing.expectEqual(
        err.invalid_arg,
        ep.spi.spiOpen(spi_test_bad_channel, spi_test_pclk_hz, spi_test_sck_hz),
    );
    try std.testing.expect(!ep.spi.spiIsOpen());
    try std.testing.expectEqual(@as(u32, 0), event_count);
    try std.testing.expectEqual(err.not_initialized, ep.spi.spiClose());
}

test "esp_hosted spi: open, refuse to re-open, close, refuse to re-close" {
    resetState();
    const channel: u8 = @intCast(ep.types.ra8_board_pmod1_sci_channel);

    try std.testing.expectEqual(
        err.ok,
        ep.spi.spiOpen(channel, spi_test_pclk_hz, spi_test_sck_hz),
    );
    try std.testing.expect(ep.spi.spiIsOpen());
    try std.testing.expectEqual(@as(u32, 1), event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_init), events[0]);
    try std.testing.expect(fw_core.pin_validator.isClaimed(@intCast(ep.types.ra8_board_pmod1_spi_sck)));

    try std.testing.expectEqual(
        err.invalid_state,
        ep.spi.spiOpen(channel, spi_test_pclk_hz, spi_test_sck_hz),
    );

    try std.testing.expectEqual(err.ok, ep.spi.spiClose());
    try std.testing.expect(!ep.spi.spiIsOpen());
    try std.testing.expectEqual(@as(u32, 2), event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_free), events[1]);
    try std.testing.expect(!fw_core.pin_validator.isClaimed(@intCast(ep.types.ra8_board_pmod1_spi_sck)));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(@intCast(ep.types.ra8_esp_hosted_pin_chip_select)));
    try std.testing.expectEqual(err.not_initialized, ep.spi.spiClose());
}

test "esp_hosted spi: the chip-select seam falls back on the HAL" {
    resetState();
    const f = try boundVtable();
    var ctx = makeCtx(spi_test_short_len);

    ep.spi.spiSetPinInterface(null);
    try std.testing.expectEqual(ep.types.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 1), event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.xfer), events[0]);

    ep.spi.spiSetPinInterface(&mock_pin_if);
}

test "esp_hosted spi: CS setup delay runs between CS-low and SCK xfer" {
    resetState();
    const f = try boundVtable();
    var ctx = makeCtx(spi_test_frame_bytes);

    const saved_funcs = ep.types.g_h.funcs;
    try std.testing.expect(saved_funcs != null);

    var spy_funcs = saved_funcs.?.*;
    spy_funcs._h_usleep = mockUsleep;
    ep.types.g_h.funcs = &spy_funcs;

    try std.testing.expectEqual(ep.types.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 4), event_count);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_low), events[0]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.usleep), events[1]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.xfer), events[2]);
    try std.testing.expectEqual(@backingInt(SpiTestEvent.cs_high), events[3]);
    try std.testing.expectEqual(spi_test_cs_setup_us, seen_cs_setup_us);

    resetState();
    ep.types.g_h.funcs = null;
    try std.testing.expectEqual(ep.types.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 3), event_count);
    try std.testing.expectEqual(@as(u32, 0), seen_cs_setup_us);

    resetState();
    spy_funcs._h_usleep = null;
    ep.types.g_h.funcs = &spy_funcs;
    try std.testing.expectEqual(ep.types.RET_OK, f._h_do_bus_transfer.?(&ctx));
    try std.testing.expectEqual(@as(u32, 3), event_count);
    try std.testing.expectEqual(@as(u32, 0), seen_cs_setup_us);

    ep.types.g_h.funcs = saved_funcs;
}
