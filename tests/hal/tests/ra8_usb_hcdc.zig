//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB host-side CDC ACM class layer.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const test_hcdc_max_steps: u8 = 16;
const test_hcdc_ctx_token: usize = 0xCAFEBABE;

var attach_count: u32 = 0;
var attach_last_device: ht.Ra8UsbHcdcDevice = .{};
var attach_last_ctx: ?*anyopaque = null;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.direct.ra8_usb_hcdc_close();
    attach_count = 0;
    attach_last_device = .{};
    attach_last_ctx = null;
}

fn stubOnAttach(ctx: ?*anyopaque, device: ?*const ht.Ra8UsbHcdcDevice) callconv(.c) void {
    attach_count += 1;
    attach_last_ctx = ctx;
    attach_last_device = device.?.*;
}

fn walkToAttach() !void {
    for (0..test_hcdc_max_steps) |_| {
        if (attach_count != 0) break;
        soc.usb.ra8_usb_fs().*.DCPCTR = 0;
        try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_step());
    }
}

test "ra8_usb_hcdc_init FS returns k_ra8_ok and flips DCFM" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_init(ht.ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    const dcfm: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_dcfm);
    const drpd: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_drpd);
    const dprpu: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dcfm) != 0);
    try std.testing.expect((reg.*.SYSCFG & drpd) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dprpu);
}

test "ra8_usb_hcdc_init HS returns k_ra8_ok and sets HSE" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_init(ht.ra8_usb_speed_hs));
    const hse: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_hse);
    try std.testing.expect((soc.usb.ra8_usb_hs().*.SYSCFG & hse) != 0);
}

test "ra8_usb_hcdc_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_usb_hcdc_init(@as(ht.Ra8UsbSpeed, 9)));
}

test "ra8_usb_hcdc_close before init returns invalid_state" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_usb_hcdc_close());
}

test "attach callback fires once after the enum step machine completes" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_usb_hcdc_attach_callback(stubOnAttach, @ptrFromInt(test_hcdc_ctx_token)),
    );
    try walkToAttach();

    try std.testing.expectEqual(@as(u32, 1), attach_count);
    try std.testing.expectEqual(test_hcdc_ctx_token, @intFromPtr(attach_last_ctx));
    try std.testing.expectEqual(@as(u8, 1), attach_last_device.bulk_in_ep);
    try std.testing.expectEqual(@as(u8, 2), attach_last_device.bulk_out_ep);
    try std.testing.expectEqual(@as(u8, 3), attach_last_device.intr_in_ep);
    try std.testing.expectEqual(@as(u8, 1), attach_last_device.device_address);
}

test "ra8_usb_hcdc_send rejects null buffer with non-zero len" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_usb_hcdc_send(null, 0));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_attach_callback(stubOnAttach, null));
    try walkToAttach();
    try std.testing.expectEqual(@as(u32, 1), attach_count);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_usb_hcdc_send(null, 8));
}

test "ra8_usb_hcdc_recv rejects null buf / null got_len / zero max_len" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_init(ht.ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_usb_hcdc_recv(null, buf.len, &got));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_usb_hcdc_recv(&buf, buf.len, null));
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_usb_hcdc_recv(&buf, buf.len, &got));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_attach_callback(stubOnAttach, null));
    try walkToAttach();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_usb_hcdc_recv(&buf, 0, &got));
}

test "ra8_usb_hcdc_set_line_coding rejects bogus args" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.direct.ra8_usb_hcdc_set_line_coding(9600, ht.ra8_hcdc_parity_none, ht.ra8_hcdc_stop_1),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.direct.ra8_usb_hcdc_set_line_coding(9600, ht.ra8_hcdc_parity_none, ht.ra8_hcdc_stop_1),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_attach_callback(stubOnAttach, null));
    try walkToAttach();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_usb_hcdc_set_line_coding(0, ht.ra8_hcdc_parity_none, ht.ra8_hcdc_stop_1),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_usb_hcdc_set_line_coding(9600, @as(ht.Ra8UsbHcdcParity, 99), ht.ra8_hcdc_stop_1),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_usb_hcdc_set_line_coding(9600, ht.ra8_hcdc_parity_none, @as(ht.Ra8UsbHcdcStopBits, 99)),
    );

    soc.usb.ra8_usb_fs().*.DCPCTR = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_usb_hcdc_set_line_coding(115200, ht.ra8_hcdc_parity_even, ht.ra8_hcdc_stop_2),
    );
}

test "attach_callback / step / send / recv reject pre-init" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_usb_hcdc_attach_callback(stubOnAttach, null));
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_usb_hcdc_step());

    var buf: [4]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_usb_hcdc_send(&buf, buf.len));
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_usb_hcdc_recv(&buf, buf.len, &got));
}

test "ra8_usb_host_set_uact + bus_reset toggle DVSTCTR0 bits" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_host_init(ht.ra8_usb_speed_fs));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_host_set_uact(ht.ra8_usb_speed_fs, true));
    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expect((reg.*.DVSTCTR0 & 0x10) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_host_bus_reset(ht.ra8_usb_speed_fs, true));
    try std.testing.expect((reg.*.DVSTCTR0 & 0x40) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.DVSTCTR0 & 0x10);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_host_bus_reset(ht.ra8_usb_speed_fs, false));
    try std.testing.expectEqual(@as(u16, 0), reg.*.DVSTCTR0 & 0x40);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_host_set_uact(@as(ht.Ra8UsbSpeed, 9), true));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_host_bus_reset(@as(ht.Ra8UsbSpeed, 9), true));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_host_deinit(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_host_init(@as(ht.Ra8UsbSpeed, 9)));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_host_deinit(@as(ht.Ra8UsbSpeed, 9)));
}

test "ra8_usb_host_setup_request validates args" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_host_init(ht.ra8_usb_speed_fs));

    const setup: ht.Ra8UsbSetup = .{
        .bm_request_type = 0x80,
        .b_request = 0x06,
        .w_value = 0x0100,
        .w_index = 0,
        .w_length = 18,
    };

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_usb_host_setup_request(ht.ra8_usb_speed_fs, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_host_setup_request(@as(ht.Ra8UsbSpeed, 9), &setup));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.DCPCTR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_host_setup_request(ht.ra8_usb_speed_fs, &setup));
    try std.testing.expectEqual(@as(u16, 0x0680), reg.*.USBREQ);
    try std.testing.expectEqual(@as(u16, 0x0100), reg.*.USBVAL);
    try std.testing.expectEqual(@as(u16, 18), reg.*.USBLENG);
    try std.testing.expectEqual(fw_core.err.busy, hal.abi.ra8_usb_host_setup_request(ht.ra8_usb_speed_fs, &setup));
}

test "hcdc MC/DC: init speed / send NULL-with-len" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_init(ht.ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_init(ht.ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_usb_hcdc_init(@as(ht.Ra8UsbSpeed, 9)));

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_usb_hcdc_attach_callback(stubOnAttach, null));
    try walkToAttach();

    const buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_usb_hcdc_send(null, 4));
    try std.testing.expect(hal.direct.ra8_usb_hcdc_send(null, 0) != fw_core.err.invalid_arg);
    try std.testing.expect(hal.direct.ra8_usb_hcdc_send(&buf, 4) != fw_core.err.invalid_arg);
}
