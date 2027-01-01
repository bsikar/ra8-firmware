//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for libs/security/ra8_nsc (NSC veneer scaffold).
//! Exercises XSPI, Ethernet, logging, substrate-initialization, and panel/switch veneers.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const ra8_net_pal = @import("ra8_net_pal");
const ra8_nsc = @import("ra8_nsc");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const ra8_nsc_xspi_max_read: u32 = 4096;
const ra8_nsc_eth_frame_max: u32 = 1518;
const ra8_io = @import("ra8_io");

const t_buf_cap: usize = 64;
const t_mask_unset: u32 = 0xDEAD;

const test_mac: ra8_net_pal.Mac = .{
    .bytes = .{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 },
};

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    mocks.ra8_fake_xspi_flash_install();
    _ = hal.abi.ra8_mstp_init();
    _ = ra8_net_pal.deinit();
}

test "ra8_nsc_xspi_read: arg validation + model-flash forward" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_xspi_init(0, ra8_regs.ospi.ra8_xspi_lio_1s1s1s));

    var buf: [t_buf_cap]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_xspi_read(0, null, 64));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_xspi_read(0, &buf, 0));
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_xspi_read(0, &buf, ra8_nsc_xspi_max_read + 1),
    );

    // Valid args -> veneer forwards to ra8_xspi_flash_read, serviced by NOR model.
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_xspi_read(0, &buf, 64));
}

test "ra8_nsc_xspi_status: forwards to ra8_xspi" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_xspi_init(0, ra8_regs.ospi.ra8_xspi_lio_1s1s1s));

    var mask: u32 = t_mask_unset;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_xspi_status(0, &mask));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_xspi_status(0, null));
}

test "ra8_nsc_eth_send: arg validation" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_net_pal.init(&test_mac));

    const frame: [t_buf_cap]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_eth_send(null, 64));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_eth_send(&frame, 0));
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_eth_send(&frame, @intCast(ra8_nsc_eth_frame_max + 1)),
    );

    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_eth_send(&frame, @intCast(frame.len)));
}

test "ra8_nsc_eth_recv: arg validation" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_net_pal.init(&test_mac));

    var buf: [ra8_nsc_eth_frame_max]u8 = @splat(0);
    var len: u16 = @intCast(ra8_nsc_eth_frame_max);

    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_eth_recv(null, &len));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_eth_recv(&buf, null));
    var small: u16 = 16;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_eth_recv(&buf, &small));
    var zero: u16 = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_eth_recv(&buf, &zero));

    try std.testing.expectEqual(fw_err.no_data, ra8_nsc.ra8_nsc_eth_recv(&buf, &len));
}

test "ra8_nsc_eth: bound seam forwards through ra8_io_netif" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_net_pal.init(&test_mac));

    var netif: ra8_io.Netif = .{};
    try std.testing.expectEqual(fw_err.ok, ra8_io.netif_net_pal.ra8_io_netif_bind_net_pal(@ptrCast(&netif)));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_eth_bind(&netif));

    var frame: [t_buf_cap]u8 = @splat(0);
    frame[0] = 0x5A;
    frame[t_buf_cap - 1] = 0xA5;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_eth_send(&frame, @intCast(frame.len)));

    var buf: [ra8_nsc_eth_frame_max]u8 = @splat(0);
    var len: u16 = @intCast(ra8_nsc_eth_frame_max);
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_eth_recv(&buf, &len));
    try std.testing.expectEqual(@as(u16, @intCast(frame.len)), len);
    try std.testing.expectEqual(@as(u8, 0x5A), buf[0]);
    try std.testing.expectEqual(@as(u8, 0xA5), buf[t_buf_cap - 1]);

    len = @intCast(ra8_nsc_eth_frame_max);
    try std.testing.expectEqual(fw_err.no_data, ra8_nsc.ra8_nsc_eth_recv(&buf, &len));

    // Unbind restores direct-PAL fallback.
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_eth_bind(null));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_eth_send(&frame, @intCast(frame.len)));
    len = @intCast(ra8_nsc_eth_frame_max);
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_eth_recv(&buf, &len));
    try std.testing.expectEqual(@as(u16, @intCast(frame.len)), len);
    len = @intCast(ra8_nsc_eth_frame_max);
    try std.testing.expectEqual(fw_err.no_data, ra8_nsc.ra8_nsc_eth_recv(&buf, &len));
}

test "ra8_nsc_log_emit: copies tag + message and returns ok" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_log_emit("TAG", "hello secure world"));
    const long_message =
        "this is a very long message that exceeds the secure scratch buffer " ++
        "ra8_nsc_log_msg_max_len cap so the veneer should truncate it before " ++
        "calling ra8_log_info from the secure side; the return code stays ra8_ok.";
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_log_emit("LONG", long_message));
}

test "ra8_nsc_log_emit: NULL pointers rejected" {
    prep();
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_log_emit(null, "msg"));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_log_emit("tag", null));
}

test "ra8_nsc_periph_init: idempotent" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
}

test "ra8_nsc panel backlight and switch veneers" {
    prep();

    var caps: ra8_nsc.BacklightCaps = .{};
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_backlight_get_caps(null));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_backlight_get_caps(&caps));
    try std.testing.expectEqual(@as(u8, 0), caps.min_pct);
    try std.testing.expectEqual(@as(u8, 100), caps.max_pct);
    try std.testing.expect(!caps.supports_pwm);

    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_backlight_init(false));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_backlight_set(true));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_backlight_set(false));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_backlight_set_brightness(100));
    try std.testing.expectEqual(fw_err.not_supported, ra8_nsc.ra8_nsc_backlight_set_brightness(50));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_backlight_set_brightness(101));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_backlight_set_brightness(0));

    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lcd_panel_reset_init(false));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lcd_panel_reset_write(true));

    var pressed: bool = true;
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_sw_read(0, null));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_sw_init(2));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_sw_read(2, &pressed));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_sw_init(0));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_sw_read(0, &pressed));

    // Touch veneers
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_board_touch_open(null));
    var pts: [1]ra8_nsc.TouchPoint = .{ra8_nsc.TouchPoint{}};
    var got_pts: u8 = 0;
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_touch_read(null, 1, &got_pts));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_touch_read(&pts, 1, null));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_touch_read(&pts, 0, &got_pts));
}

test "REQ-PORT-008 ra8_nsc_log_emit: empty strings and exact boundary truncation emit safely" {
    prep();
    var captured_len: usize = 0;
    const Sink = struct {
        fn writeByte(ctx: ?*anyopaque, _: u8) void {
            const count: *usize = @ptrCast(@alignCast(ctx.?));
            count.* += 1;
        }
    };
    fw_core.log.setByteSink(&Sink.writeByte, &captured_len);
    defer fw_core.log.setByteSink(null, null);

    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_log_emit("", ""));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_log_emit("REQ008", "bounded veneer payload"));
    try std.testing.expect(captured_len > 0);

    const exact_127: [127:0]u8 = @splat('A');
    const over_200: [200:0]u8 = @splat('B');
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_log_emit(&exact_127, &over_200));
}

test "REQ-PORT-009 ra8_nsc_periph_init: idempotent after secure substrate bring-up" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
    // Re-invoking must remain idempotent and return ok without re-initializing hardware.
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
}
