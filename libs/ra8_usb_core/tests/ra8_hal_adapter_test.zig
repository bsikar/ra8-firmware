//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `Ra8DcdAdapter` and `Ra8HcdAdapter` verifying RA8D2 USBFS/USBHS
//! pipe allocation rules, control/bulk bridging, and HAL error propagation.

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const hal = usb.ra8_hal_adapter;

const MockState = struct {
    dev_inited: bool = false,
    attached: bool = false,
    last_addr: u8 = 0,
    last_pipe: u8 = 0,
    last_ep_type: hal.Ra8EpType = .bulk,
    stalled_pipe: u8 = 0,
    host_inited: bool = false,
    uact: bool = false,
    reset_pulses: u32 = 0,
    line_state: u16 = 0x01, // J-state (full-speed connected)
    fail_next: bool = false,
};

var g_mock: MockState = .{};

fn okOrFail() hal.Ra8Err {
    if (g_mock.fail_next) {
        g_mock.fail_next = false;
        return -1;
    }
    return hal.ra8_ok;
}

fn mockDevInit(_: hal.Ra8Speed) callconv(.c) hal.Ra8Err {
    g_mock.dev_inited = true;
    return okOrFail();
}
fn mockDevDeinit(_: hal.Ra8Speed) callconv(.c) hal.Ra8Err {
    g_mock.dev_inited = false;
    return hal.ra8_ok;
}
fn mockDevAttach(_: hal.Ra8Speed, attached: bool) callconv(.c) hal.Ra8Err {
    g_mock.attached = attached;
    return okOrFail();
}
fn mockSetAddr(_: hal.Ra8Speed, addr: u8) callconv(.c) hal.Ra8Err {
    g_mock.last_addr = addr;
    return okOrFail();
}
fn mockCfgEp(
    _: hal.Ra8Speed,
    pipe: u8,
    _: u8,
    _: hal.Ra8EpDir,
    ep_type: hal.Ra8EpType,
    _: u16,
) callconv(.c) hal.Ra8Err {
    g_mock.last_pipe = pipe;
    g_mock.last_ep_type = ep_type;
    return okOrFail();
}
fn mockStall(_: hal.Ra8Speed, pipe: u8) callconv(.c) hal.Ra8Err {
    g_mock.stalled_pipe = pipe;
    return okOrFail();
}
fn mockQueueIn(_: hal.Ra8Speed, _: u8, _: [*]const u8, _: u16) callconv(.c) hal.Ra8Err {
    return okOrFail();
}
fn mockQueueOut(_: hal.Ra8Speed, _: u8, buf: [*]u8, cap: u16, out_rx: *u16) callconv(.c) hal.Ra8Err {
    const n: u16 = @min(cap, 4);
    for (0..n) |i| buf[i] = 0x42;
    out_rx.* = n;
    return okOrFail();
}
fn mockCtrlResp(_: hal.Ra8Speed, _: bool) callconv(.c) hal.Ra8Err {
    return okOrFail();
}
fn mockDcpIn(_: hal.Ra8Speed, _: [*]const u8, _: u16) callconv(.c) hal.Ra8Err {
    return okOrFail();
}
fn mockDcpOutArm(_: hal.Ra8Speed) callconv(.c) hal.Ra8Err {
    return okOrFail();
}
fn mockDcpOutRead(_: hal.Ra8Speed, buf: [*]u8, cap: u16, out_rx: *u16) callconv(.c) hal.Ra8Err {
    const n: u16 = @min(cap, 2);
    for (0..n) |i| buf[i] = 0x77;
    out_rx.* = n;
    return okOrFail();
}
fn mockHostInit(_: hal.Ra8Speed) callconv(.c) hal.Ra8Err {
    g_mock.host_inited = true;
    return okOrFail();
}
fn mockHostDeinit(_: hal.Ra8Speed) callconv(.c) hal.Ra8Err {
    g_mock.host_inited = false;
    return hal.ra8_ok;
}
fn mockHostReset(_: hal.Ra8Speed, assert_reset: bool) callconv(.c) hal.Ra8Err {
    if (assert_reset) g_mock.reset_pulses += 1;
    return okOrFail();
}
fn mockHostUact(_: hal.Ra8Speed, en: bool) callconv(.c) hal.Ra8Err {
    g_mock.uact = en;
    return okOrFail();
}
fn mockHostLineState(_: hal.Ra8Speed) callconv(.c) u16 {
    return g_mock.line_state;
}
fn mockHostTarget(_: hal.Ra8Speed, addr: u8) callconv(.c) hal.Ra8Err {
    g_mock.last_addr = addr;
    return okOrFail();
}
fn mockHostCtrl(
    _: hal.Ra8Speed,
    _: *const hal.Ra8Setup,
    buf: ?[*]u8,
    len: u16,
    out_actual: *u16,
) callconv(.c) hal.Ra8Err {
    if (buf) |b| {
        for (0..len) |i| b[i] = @truncate(i);
    }
    out_actual.* = len;
    return okOrFail();
}
fn mockHostPipe(_: hal.Ra8Speed, pipe: u8, _: u8, _: hal.Ra8EpDir, _: u16) callconv(.c) hal.Ra8Err {
    g_mock.last_pipe = pipe;
    return okOrFail();
}
fn mockHostBulkOut(_: hal.Ra8Speed, _: u8, _: [*]const u8, _: u16) callconv(.c) hal.Ra8Err {
    return okOrFail();
}
fn mockHostBulkIn(_: hal.Ra8Speed, _: u8, buf: [*]u8, cap: u16, out_rx: *u16) callconv(.c) hal.Ra8Err {
    const n: u16 = @min(cap, 8);
    for (0..n) |i| buf[i] = 0xAA;
    out_rx.* = n;
    return okOrFail();
}

const mock_ops = hal.Ra8HalOps{
    .device_init = mockDevInit,
    .device_deinit = mockDevDeinit,
    .device_attach = mockDevAttach,
    .set_address = mockSetAddr,
    .configure_endpoint = mockCfgEp,
    .stall_endpoint = mockStall,
    .queue_in = mockQueueIn,
    .queue_out = mockQueueOut,
    .control_response = mockCtrlResp,
    .dcp_in_data = mockDcpIn,
    .dcp_out_arm = mockDcpOutArm,
    .dcp_out_read = mockDcpOutRead,
    .host_init = mockHostInit,
    .host_deinit = mockHostDeinit,
    .host_bus_reset = mockHostReset,
    .host_set_uact = mockHostUact,
    .host_line_state = mockHostLineState,
    .host_set_target = mockHostTarget,
    .host_control_xfer = mockHostCtrl,
    .host_pipe_setup = mockHostPipe,
    .host_bulk_out = mockHostBulkOut,
    .host_bulk_in = mockHostBulkIn,
};

test "Ra8DcdAdapter enforces RA8D2 pipe ranges, stall tracking, and event delivery" {
    g_mock = .{};
    var adapter = hal.Ra8DcdAdapter.init(.hs, &mock_ops);
    const d = adapter.dcd();

    try d.init();
    try std.testing.expect(g_mock.dev_inited);
    try std.testing.expectEqual(ch9.Speed.high, d.getSpeed());
    try d.attach(true);
    try std.testing.expect(g_mock.attached);

    // Bulk maps to PIPE1..PIPE5, Interrupt maps to PIPE6..PIPE9.
    const ep_bulk = ch9.EndpointAddr.init(1, .in);
    try d.configureEndpoint(.{ .addr = ep_bulk, .xfer_type = .bulk, .max_packet_size = 512 });
    try std.testing.expect(g_mock.last_pipe >= 1 and g_mock.last_pipe <= 5);

    const ep_intr = ch9.EndpointAddr.init(2, .in);
    try d.configureEndpoint(.{ .addr = ep_intr, .xfer_type = .interrupt, .max_packet_size = 16 });
    try std.testing.expect(g_mock.last_pipe >= 6 and g_mock.last_pipe <= 9);

    try d.stallEndpoint(ep_bulk);
    try std.testing.expect(d.isStalled(ep_bulk));
    try d.clearStall(ep_bulk);
    try std.testing.expect(!d.isStalled(ep_bulk));

    try d.queueIn(ep_bulk, "ping");
    const ev = d.pollEvent().?;
    try std.testing.expectEqual(@as(usize, 4), ev.xfer_complete.bytes_transferred);

    g_mock.fail_next = true;
    try std.testing.expectError(error.IoError, d.setAddress(7));
    d.deinit();
}

test "Ra8HcdAdapter manages host reset, speed detection, pipes, and transfers" {
    g_mock = .{};
    var adapter = hal.Ra8HcdAdapter.init(.fs, &mock_ops);
    const h = adapter.hcd();

    try h.init();
    try std.testing.expect(g_mock.host_inited);
    try h.portPower(true);
    try h.portReset();
    try std.testing.expectEqual(@as(u32, 1), g_mock.reset_pulses);
    try std.testing.expect(g_mock.uact);

    const st = h.portStatus();
    try std.testing.expect(st.connected and st.enabled and st.powered);
    try std.testing.expectEqual(ch9.Speed.full, st.speed);

    const p_bulk = try h.openPipe(.{
        .dev_addr = 3,
        .ep_addr = ch9.EndpointAddr.init(1, .in),
        .xfer_type = .bulk,
        .max_packet_size = 64,
    });
    try std.testing.expect(p_bulk.id >= 1 and p_bulk.id <= 5);

    var rx: [16]u8 = @splat(0);
    const got = try h.bulkIn(p_bulk, &rx);
    try std.testing.expectEqual(@as(usize, 8), got);
    try std.testing.expectEqual(@as(u8, 0xAA), rx[0]);

    h.closePipe(p_bulk);
    h.deinit();
    try std.testing.expect(!g_mock.host_inited);
}
