//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_ipc dispatch, per-event IRQ decode, NMI, and ISR registration.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_ipc_ch_unset: u8 = 0xFF;
const k_ra8_ipc_test_ch_first: u8 = 0;
const k_ra8_ipc_test_ch_mid: u8 = 2;
const k_ra8_ipc_test_ch_bad: u8 = 4;
const k_ra8_ipc_test_unit_bad: u8 = 7;

const k_ra8_ipc_test_msg_b: u32 = 0x12345678;
const k_ra8_ipc_test_attr_ctx: usize = 0xA5A5A5A5;
const k_ra8_ipc_test_irq_ctx: usize = 0x5A5A5A5A;
const k_ra8_ipc_test_nmi_ctx: usize = 0xC0FFEE00;

var s_ipc_cb_count: u32 = 0;
var s_ipc_cb_last_channel: u8 = k_ipc_ch_unset;
var s_ipc_cb_last_event_mask: u32 = 0;
var s_ipc_cb_last_message: u32 = 0;
var s_ipc_cb_last_ctx: ?*anyopaque = null;

var s_ipc_irq_cb_count: u32 = 0;
var s_ipc_irq_cb_last_channel: u8 = k_ipc_ch_unset;
var s_ipc_irq_cb_last_event: u8 = k_ipc_ch_unset;
var s_ipc_irq_cb_last_ctx: ?*anyopaque = null;

var s_ipc_nmi_cb_count: u32 = 0;
var s_ipc_nmi_cb_last_unit: u8 = k_ipc_ch_unset;
var s_ipc_nmi_cb_last_ctx: ?*anyopaque = null;

fn stubIpcCb(ctx: ?*anyopaque, channel: u8, event_mask: u32, message: u32) callconv(.c) void {
    s_ipc_cb_count += 1;
    s_ipc_cb_last_channel = channel;
    s_ipc_cb_last_event_mask = event_mask;
    s_ipc_cb_last_message = message;
    s_ipc_cb_last_ctx = ctx;
}

fn stubIpcIrqCb(ctx: ?*anyopaque, channel: u8, event_id: c.ra8_ipc_irq_event_id_t) callconv(.c) void {
    s_ipc_irq_cb_count += 1;
    s_ipc_irq_cb_last_channel = channel;
    s_ipc_irq_cb_last_event = @intCast(event_id);
    s_ipc_irq_cb_last_ctx = ctx;
}

fn stubIpcNmiCb(ctx: ?*anyopaque, unit: u8) callconv(.c) void {
    s_ipc_nmi_cb_count += 1;
    s_ipc_nmi_cb_last_unit = unit;
    s_ipc_nmi_cb_last_ctx = ctx;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_isr_init();
    s_ipc_cb_count = 0;
    s_ipc_cb_last_channel = k_ipc_ch_unset;
    s_ipc_cb_last_event_mask = 0;
    s_ipc_cb_last_message = 0;
    s_ipc_cb_last_ctx = null;
    s_ipc_irq_cb_count = 0;
    s_ipc_irq_cb_last_channel = k_ipc_ch_unset;
    s_ipc_irq_cb_last_event = k_ipc_ch_unset;
    s_ipc_irq_cb_last_ctx = null;
    s_ipc_nmi_cb_count = 0;
    s_ipc_nmi_cb_last_unit = k_ipc_ch_unset;
    s_ipc_nmi_cb_last_ctx = null;
    _ = c.ra8_ipc_attach_handler(null, null);
    _ = c.ra8_ipc_attach_nmi_handler(null, null);
}

fn makeCfg(channel: u8) c.ra8_ipc_config_t {
    return .{
        .channel = channel,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = @as(u32, c.k_ra8_ipc_event_msg_ready) | @as(u32, c.k_ra8_ipc_event_irq0),
    };
}

test "ipc attach + dispatch message" {
    prep();
    const cfg = makeCfg(k_ra8_ipc_test_ch_first);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_attach_handler(stubIpcCb, @ptrFromInt(k_ra8_ipc_test_attr_ctx)),
    );
    const reg = c.ra8_ipc_channel(k_ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.CLR = 0;
    reg.?.*.STA = @as(u32, c.k_ra8_ipc_sta_mask_rdy) | 0x01;
    reg.?.*.RXD = k_ra8_ipc_test_msg_b;
    c.ra8_ipc_dispatch(k_ra8_ipc_test_ch_first);
    try std.testing.expectEqual(@as(u32, 1), s_ipc_cb_count);
    try std.testing.expectEqual(k_ra8_ipc_test_ch_first, s_ipc_cb_last_channel);
    try std.testing.expectEqual(k_ra8_ipc_test_msg_b, s_ipc_cb_last_message);
    try std.testing.expect((s_ipc_cb_last_event_mask & @as(u32, c.k_ra8_ipc_event_msg_ready)) != 0);
    try std.testing.expect((s_ipc_cb_last_event_mask & @as(u32, c.k_ra8_ipc_event_irq0)) != 0);
    try std.testing.expectEqual(k_ra8_ipc_test_attr_ctx, @intFromPtr(s_ipc_cb_last_ctx));
    const expected_clr: u32 = 1 | @as(u32, c.k_ra8_ipc_clr_mask_rst);
    try std.testing.expectEqual(expected_clr, reg.?.*.CLR);
}

test "ipc dispatch without callback is safe" {
    prep();
    c.ra8_ipc_dispatch(k_ra8_ipc_test_ch_bad);
    try std.testing.expectEqual(@as(u32, 0), s_ipc_cb_count);
    const cfg = makeCfg(k_ra8_ipc_test_ch_mid);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));
    const reg = c.ra8_ipc_channel(k_ra8_ipc_test_ch_mid);
    try std.testing.expect(reg != null);
    reg.?.*.STA = 0x01;
    c.ra8_ipc_dispatch(k_ra8_ipc_test_ch_mid);
    try std.testing.expectEqual(@as(u32, 0), s_ipc_cb_count);
}

test "ipc per-event handler fires per line" {
    prep();
    var cfg = makeCfg(k_ra8_ipc_test_ch_first);
    cfg.event_mask = c.k_ra8_ipc_event_irq_all;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));

    for (0..@intCast(c.k_ra8_ipc_irq_event_count)) |i| {
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_ipc_attach_event_handler(
                k_ra8_ipc_test_ch_first,
                @as(c.ra8_ipc_irq_event_id_t, @intCast(i)),
                stubIpcIrqCb,
                @ptrFromInt(k_ra8_ipc_test_irq_ctx),
            ),
        );
    }

    const reg = c.ra8_ipc_channel(k_ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = c.k_ra8_ipc_sta_mask_irq_all;
    c.ra8_ipc_dispatch(k_ra8_ipc_test_ch_first);
    try std.testing.expectEqual(@as(u32, c.k_ra8_ipc_irq_event_count), s_ipc_irq_cb_count);
    try std.testing.expectEqual(k_ra8_ipc_test_irq_ctx, @intFromPtr(s_ipc_irq_cb_last_ctx));
    try std.testing.expectEqual(@as(u8, c.k_ra8_ipc_irq_event_count - 1), s_ipc_irq_cb_last_event);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ipc_attach_event_handler(k_ra8_ipc_test_ch_bad, c.k_ra8_ipc_irq_event_0, stubIpcIrqCb, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ipc_attach_event_handler(
            k_ra8_ipc_test_ch_first,
            @as(c.ra8_ipc_irq_event_id_t, c.k_ra8_ipc_irq_event_count),
            stubIpcIrqCb,
            null,
        ),
    );
}

test "ipc nmi accessor" {
    prep();
    const nmi0 = c.ra8_ipc_nmi(0);
    const nmi1 = c.ra8_ipc_nmi(1);
    try std.testing.expect(nmi0 != null);
    try std.testing.expect(nmi1 != null);
    try std.testing.expectEqual(@as(usize, c.k_ra8_ipc_nmi_stride), @intFromPtr(nmi1) - @intFromPtr(nmi0));
    try std.testing.expect(c.ra8_ipc_nmi(@intCast(c.k_ra8_ipc_nmi_unit_count)) == null);
}

test "ipc nmi send/clear/status" {
    prep();
    const nmi = c.ra8_ipc_nmi(0);
    try std.testing.expect(nmi != null);
    nmi.?.*.NMISET = 0;
    nmi.?.*.NMISTA = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_nmi_send(0));
    try std.testing.expectEqual(@as(u32, c.k_ra8_ipc_nmi_mask_bit), nmi.?.*.NMISET);

    nmi.?.*.NMISTA = c.k_ra8_ipc_nmi_mask_bit;
    var pending: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_nmi_get_status(0, &pending));
    try std.testing.expect(pending);
    nmi.?.*.NMISTA = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_nmi_get_status(0, &pending));
    try std.testing.expect(!pending);

    nmi.?.*.NMICLR = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_nmi_clear(0));
    try std.testing.expectEqual(@as(u32, c.k_ra8_ipc_nmi_mask_bit), nmi.?.*.NMICLR);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_nmi_send(k_ra8_ipc_test_unit_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_nmi_clear(k_ra8_ipc_test_unit_bad));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_nmi_get_status(0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_nmi_get_status(k_ra8_ipc_test_unit_bad, &pending));
}

test "ipc nmi dispatch invokes callback" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_attach_nmi_handler(stubIpcNmiCb, @ptrFromInt(k_ra8_ipc_test_nmi_ctx)),
    );
    const nmi = c.ra8_ipc_nmi(1);
    try std.testing.expect(nmi != null);
    nmi.?.*.NMISTA = c.k_ra8_ipc_nmi_mask_bit;
    nmi.?.*.NMICLR = 0;
    c.ra8_ipc_dispatch_nmi(1);
    try std.testing.expectEqual(@as(u32, 1), s_ipc_nmi_cb_count);
    try std.testing.expectEqual(@as(u8, 1), s_ipc_nmi_cb_last_unit);
    try std.testing.expectEqual(k_ra8_ipc_test_nmi_ctx, @intFromPtr(s_ipc_nmi_cb_last_ctx));
    try std.testing.expectEqual(@as(u32, c.k_ra8_ipc_nmi_mask_bit), nmi.?.*.NMICLR);

    nmi.?.*.NMISTA = 0;
    c.ra8_ipc_dispatch_nmi(1);
    try std.testing.expectEqual(@as(u32, 1), s_ipc_nmi_cb_count);

    c.ra8_ipc_dispatch_nmi(k_ra8_ipc_test_unit_bad);
    try std.testing.expectEqual(@as(u32, 1), s_ipc_nmi_cb_count);
}

test "ipc install/uninstall ISR" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_install_isr(0, 8));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_ipc_install_isr(0, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_install_isr(k_ra8_ipc_test_unit_bad, 8));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_uninstall_isr(0));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_ipc_uninstall_isr(0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_uninstall_isr(k_ra8_ipc_test_unit_bad));
}

test "ipc uninstall propagates an ISR unregister failure" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_install_isr(0, 8));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_init());
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_ipc_uninstall_isr(0));
}
