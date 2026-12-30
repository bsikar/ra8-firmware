//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_ipc dispatch, per-event IRQ decode, NMI, and ISR registration.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const ipc_ch_unset: u8 = 0xFF;
const ra8_ipc_test_ch_first: u8 = 0;
const ra8_ipc_test_ch_mid: u8 = 2;
const ra8_ipc_test_ch_bad: u8 = 4;
const ra8_ipc_test_unit_bad: u8 = 7;

const ra8_ipc_test_msg_b: u32 = 0x12345678;
const ra8_ipc_test_attr_ctx: usize = 0xA5A5A5A5;
const ra8_ipc_test_irq_ctx: usize = 0x5A5A5A5A;
const ra8_ipc_test_nmi_ctx: usize = 0xC0FFEE00;

var ipc_cb_count: u32 = 0;
var ipc_cb_last_channel: u8 = ipc_ch_unset;
var ipc_cb_last_event_mask: u32 = 0;
var ipc_cb_last_message: u32 = 0;
var ipc_cb_last_ctx: ?*anyopaque = null;

var ipc_irq_cb_count: u32 = 0;
var ipc_irq_cb_last_channel: u8 = ipc_ch_unset;
var ipc_irq_cb_last_event: u8 = ipc_ch_unset;
var ipc_irq_cb_last_ctx: ?*anyopaque = null;

var ipc_nmi_cb_count: u32 = 0;
var ipc_nmi_cb_last_unit: u8 = ipc_ch_unset;
var ipc_nmi_cb_last_ctx: ?*anyopaque = null;

fn stubIpcCb(ctx: ?*anyopaque, channel: u8, event_mask: u32, message: u32) void {
    ipc_cb_count += 1;
    ipc_cb_last_channel = channel;
    ipc_cb_last_event_mask = event_mask;
    ipc_cb_last_message = message;
    ipc_cb_last_ctx = ctx;
    // Emulate hardware RX FIFO emptying on pop in static fake MMIO.
    if (soc.ipc.ra8_ipc_channel(channel)) |reg| {
        reg.*.STA &= ~@as(u32, soc.ipc.ra8_ipc_sta_mask_rdy);
    }
}

fn stubIpcIrqCb(ctx: ?*anyopaque, channel: u8, event_id: ht.Ra8IpcIrqEventId) void {
    ipc_irq_cb_count += 1;
    ipc_irq_cb_last_channel = channel;
    ipc_irq_cb_last_event = @intCast(event_id);
    ipc_irq_cb_last_ctx = ctx;
}

fn stubIpcNmiCb(ctx: ?*anyopaque, unit: u8) void {
    ipc_nmi_cb_count += 1;
    ipc_nmi_cb_last_unit = unit;
    ipc_nmi_cb_last_ctx = ctx;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_isr_init();
    ipc_cb_count = 0;
    ipc_cb_last_channel = ipc_ch_unset;
    ipc_cb_last_event_mask = 0;
    ipc_cb_last_message = 0;
    ipc_cb_last_ctx = null;
    ipc_irq_cb_count = 0;
    ipc_irq_cb_last_channel = ipc_ch_unset;
    ipc_irq_cb_last_event = ipc_ch_unset;
    ipc_irq_cb_last_ctx = null;
    ipc_nmi_cb_count = 0;
    ipc_nmi_cb_last_unit = ipc_ch_unset;
    ipc_nmi_cb_last_ctx = null;
    _ = hal.direct.ra8_ipc_attach_handler(null, null);
    _ = hal.direct.ra8_ipc_attach_nmi_handler(null, null);
}

fn makeCfg(channel: u8) ht.Ra8IpcConfig {
    return .{
        .channel = channel,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = @as(u32, ht.ra8_ipc_event_msg_ready) | @as(u32, ht.ra8_ipc_event_irq0),
    };
}

test "ipc attach + dispatch message" {
    prep();
    const cfg = makeCfg(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_ipc_attach_handler(stubIpcCb, @ptrFromInt(ra8_ipc_test_attr_ctx)),
    );
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.CLR = 0;
    reg.?.*.STA = @as(u32, soc.ipc.ra8_ipc_sta_mask_rdy) | 0x01;
    reg.?.*.RXD = ra8_ipc_test_msg_b;
    hal.direct.ra8_ipc_dispatch(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(@as(u32, 1), ipc_cb_count);
    try std.testing.expectEqual(ra8_ipc_test_ch_first, ipc_cb_last_channel);
    try std.testing.expectEqual(ra8_ipc_test_msg_b, ipc_cb_last_message);
    try std.testing.expect((ipc_cb_last_event_mask & @as(u32, ht.ra8_ipc_event_msg_ready)) != 0);
    try std.testing.expect((ipc_cb_last_event_mask & @as(u32, ht.ra8_ipc_event_irq0)) != 0);
    try std.testing.expectEqual(ra8_ipc_test_attr_ctx, @intFromPtr(ipc_cb_last_ctx));
    // RA8FW-2211: dispatch must clear IRQ bits without setting IPCCLR.RST.
    const expected_clr: u32 = 1;
    try std.testing.expectEqual(expected_clr, reg.?.*.CLR);
}

test "ipc dispatch without callback is safe" {
    prep();
    hal.direct.ra8_ipc_dispatch(ra8_ipc_test_ch_bad);
    try std.testing.expectEqual(@as(u32, 0), ipc_cb_count);
    const cfg = makeCfg(ra8_ipc_test_ch_mid);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_mid);
    try std.testing.expect(reg != null);
    reg.?.*.STA = 0x01;
    hal.direct.ra8_ipc_dispatch(ra8_ipc_test_ch_mid);
    try std.testing.expectEqual(@as(u32, 0), ipc_cb_count);
}

test "ipc per-event handler fires per line" {
    prep();
    var cfg = makeCfg(ra8_ipc_test_ch_first);
    cfg.event_mask = ht.ra8_ipc_event_irq_all;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));

    for (0..@intCast(soc.ipc.ra8_ipc_irq_event_count)) |i| {
        try std.testing.expectEqual(
            fw_core.err.ok,
            hal.direct.ra8_ipc_attach_event_handler(
                ra8_ipc_test_ch_first,
                @as(ht.Ra8IpcIrqEventId, @intCast(i)),
                stubIpcIrqCb,
                @ptrFromInt(ra8_ipc_test_irq_ctx),
            ),
        );
    }

    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_irq_all;
    hal.direct.ra8_ipc_dispatch(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(@as(u32, soc.ipc.ra8_ipc_irq_event_count), ipc_irq_cb_count);
    try std.testing.expectEqual(ra8_ipc_test_irq_ctx, @intFromPtr(ipc_irq_cb_last_ctx));
    try std.testing.expectEqual(@as(u8, soc.ipc.ra8_ipc_irq_event_count - 1), ipc_irq_cb_last_event);

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_ipc_attach_event_handler(ra8_ipc_test_ch_bad, ht.ra8_ipc_irq_event_0, stubIpcIrqCb, null),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_ipc_attach_event_handler(
            ra8_ipc_test_ch_first,
            @as(ht.Ra8IpcIrqEventId, soc.ipc.ra8_ipc_irq_event_count),
            stubIpcIrqCb,
            null,
        ),
    );
}

test "ipc nmi accessor" {
    prep();
    const nmi0 = soc.ipc.ra8_ipc_nmi(0);
    const nmi1 = soc.ipc.ra8_ipc_nmi(1);
    try std.testing.expect(nmi0 != null);
    try std.testing.expect(nmi1 != null);
    try std.testing.expectEqual(@as(usize, soc.ipc.ra8_ipc_nmi_stride), @intFromPtr(nmi1) - @intFromPtr(nmi0));
    try std.testing.expect(soc.ipc.ra8_ipc_nmi(@intCast(soc.ipc.ra8_ipc_nmi_unit_count)) == null);
}

test "ipc nmi send/clear/status" {
    prep();
    const nmi = soc.ipc.ra8_ipc_nmi(0);
    try std.testing.expect(nmi != null);
    nmi.?.*.NMISET = 0;
    nmi.?.*.NMISTA = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_nmi_send(0));
    try std.testing.expectEqual(@as(u32, soc.ipc.ra8_ipc_nmi_mask_bit), nmi.?.*.NMISET);

    nmi.?.*.NMISTA = soc.ipc.ra8_ipc_nmi_mask_bit;
    var pending: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_nmi_get_status(0, &pending));
    try std.testing.expect(pending);
    nmi.?.*.NMISTA = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_nmi_get_status(0, &pending));
    try std.testing.expect(!pending);

    nmi.?.*.NMICLR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_nmi_clear(0));
    try std.testing.expectEqual(@as(u32, soc.ipc.ra8_ipc_nmi_mask_bit), nmi.?.*.NMICLR);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_nmi_send(ra8_ipc_test_unit_bad));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_nmi_clear(ra8_ipc_test_unit_bad));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_nmi_get_status(0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_nmi_get_status(ra8_ipc_test_unit_bad, &pending));
}

test "ipc nmi dispatch invokes callback" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_ipc_attach_nmi_handler(stubIpcNmiCb, @ptrFromInt(ra8_ipc_test_nmi_ctx)),
    );
    const nmi = soc.ipc.ra8_ipc_nmi(1);
    try std.testing.expect(nmi != null);
    nmi.?.*.NMISTA = soc.ipc.ra8_ipc_nmi_mask_bit;
    nmi.?.*.NMICLR = 0;
    hal.direct.ra8_ipc_dispatch_nmi(1);
    try std.testing.expectEqual(@as(u32, 1), ipc_nmi_cb_count);
    try std.testing.expectEqual(@as(u8, 1), ipc_nmi_cb_last_unit);
    try std.testing.expectEqual(ra8_ipc_test_nmi_ctx, @intFromPtr(ipc_nmi_cb_last_ctx));
    try std.testing.expectEqual(@as(u32, soc.ipc.ra8_ipc_nmi_mask_bit), nmi.?.*.NMICLR);

    nmi.?.*.NMISTA = 0;
    hal.direct.ra8_ipc_dispatch_nmi(1);
    try std.testing.expectEqual(@as(u32, 1), ipc_nmi_cb_count);

    hal.direct.ra8_ipc_dispatch_nmi(ra8_ipc_test_unit_bad);
    try std.testing.expectEqual(@as(u32, 1), ipc_nmi_cb_count);
}

test "ipc install/uninstall ISR" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_install_isr(0, 8));
    try std.testing.expectEqual(fw_core.err.exists, hal.direct.ra8_ipc_install_isr(0, 8));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_install_isr(ra8_ipc_test_unit_bad, 8));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_uninstall_isr(0));
    try std.testing.expectEqual(fw_core.err.not_found, hal.direct.ra8_ipc_uninstall_isr(0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_uninstall_isr(ra8_ipc_test_unit_bad));
}

test "ipc uninstall propagates an ISR unregister failure" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_install_isr(0, 8));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
    try std.testing.expectEqual(fw_core.err.not_found, hal.direct.ra8_ipc_uninstall_isr(0));
}
