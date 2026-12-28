//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_ipc (Inter-Processor Communication driver).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const ipc_ch_unset: u8 = 0xFF;
const ra8_ipc_test_ch_first: u8 = 0;
const ra8_ipc_test_ch_mid: u8 = 2;
const ra8_ipc_test_ch_last: u8 = 3;
const ra8_ipc_test_ch_bad: u8 = 4;
const ra8_ipc_test_ch_way: u8 = 200;
const ra8_ipc_test_unit_bad: u8 = 7;
const ra8_ipc_test_burst: u32 = 6;

const ra8_ipc_test_msg_a: u32 = 0xDEADBEEF;
const ra8_ipc_test_msg_b: u32 = 0x12345678;
const ra8_ipc_test_msg_c: u32 = 0xCAFEBABE;
const ra8_ipc_test_irq_ctx: usize = 0x5A5A5A5A;

const ipc_test_sentinel: u32 = 0xFF;
const ipc_lit_xcafe: u32 = 0xCAFE;
const ipc_lit_xff: u32 = 0xFF;
const ipc_stamp_clr: u32 = 0xA5A5A5A5;

var ipc_irq_cb_count: u32 = 0;
var ipc_irq_cb_last_channel: u8 = ipc_ch_unset;
var ipc_irq_cb_last_event: u8 = ipc_ch_unset;
var ipc_irq_cb_last_ctx: ?*anyopaque = null;

fn stubIpcIrqCb(ctx: ?*anyopaque, channel: u8, event_id: ht.Ra8IpcIrqEventId) callconv(.c) void {
    ipc_irq_cb_count += 1;
    ipc_irq_cb_last_channel = channel;
    ipc_irq_cb_last_event = @intCast(event_id);
    ipc_irq_cb_last_ctx = ctx;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_isr_init();
    ipc_irq_cb_count = 0;
    ipc_irq_cb_last_channel = ipc_ch_unset;
    ipc_irq_cb_last_event = ipc_ch_unset;
    ipc_irq_cb_last_ctx = null;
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

test "ipc init happy" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    const cfg = makeCfg(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));
}

test "ipc init null cfg" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_init(null));
}

test "ipc init bad channel" {
    prep();
    var cfg = makeCfg(ra8_ipc_test_ch_bad);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_init(&cfg));
    cfg.channel = ra8_ipc_test_ch_way;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_init(&cfg));
}

test "ipc deinit clears state" {
    prep();
    const cfg = makeCfg(ra8_ipc_test_ch_mid);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_deinit(ra8_ipc_test_ch_mid));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_deinit(ra8_ipc_test_ch_bad));
}

test "ipc reset_fifo" {
    prep();
    const cfg = makeCfg(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.CLR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_reset_fifo(ra8_ipc_test_ch_first));
    try std.testing.expectEqual(@as(u32, soc.ipc.ra8_ipc_clr_mask_rst), reg.?.*.CLR);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_reset_fifo(ra8_ipc_test_ch_bad));
}

test "ipc set_event_mask" {
    prep();
    const cfg = makeCfg(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_ipc_set_event_mask(ra8_ipc_test_ch_first, ht.ra8_ipc_event_msg_ready),
    );
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_set_event_mask(ra8_ipc_test_ch_bad, 0));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_ipc_attach_event_handler(
            ra8_ipc_test_ch_first,
            ht.ra8_ipc_irq_event_0,
            stubIpcIrqCb,
            @ptrFromInt(ra8_ipc_test_irq_ctx),
        ),
    );

    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_irq0;
    hal.direct.ra8_ipc_dispatch(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(@as(u32, 0), ipc_irq_cb_count);
}

test "ipc channel-pair convention" {
    prep();
    var ch: u8 = @intCast(ipc_test_sentinel);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, 0, &ch));
    try std.testing.expectEqual(@as(u8, 2), ch);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, 1, &ch));
    try std.testing.expectEqual(@as(u8, 3), ch);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu1, 0, &ch));
    try std.testing.expectEqual(@as(u8, 0), ch);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_channel_for_recv(soc.ipc.ra8_ipc_core_cpu0, 1, &ch));
    try std.testing.expectEqual(@as(u8, 1), ch);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_channel_for_recv(soc.ipc.ra8_ipc_core_cpu1, 1, &ch));
    try std.testing.expectEqual(@as(u8, 3), ch);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, 0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_channel_for_send(@as(soc.ipc.Ra8IpcCoreId, 9), 0, &ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, 5, &ch));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_channel_for_recv(soc.ipc.ra8_ipc_core_cpu0, 0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_channel_for_recv(@as(soc.ipc.Ra8IpcCoreId, 9), 0, &ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_channel_for_recv(soc.ipc.ra8_ipc_core_cpu0, 5, &ch));
}

test "ipc send_event writes ISET" {
    prep();
    const cfg = makeCfg(ra8_ipc_test_ch_last);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_send_event(ra8_ipc_test_ch_last, ht.ra8_ipc_irq_event_3));
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_last);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 1) << 3, reg.?.*.ISET);
}

test "ipc send_event bad args" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_ipc_send_event(ra8_ipc_test_ch_bad, ht.ra8_ipc_irq_event_0),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_ipc_send_event(ra8_ipc_test_ch_first, @as(ht.Ra8IpcIrqEventId, soc.ipc.ra8_ipc_irq_event_count)),
    );
}

test "ipc clear_event writes CLR" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_clear_event(ra8_ipc_test_ch_first, ht.ra8_ipc_irq_event_5));
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 1) << 5, reg.?.*.CLR);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_ipc_clear_event(ra8_ipc_test_ch_bad, ht.ra8_ipc_irq_event_0),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_ipc_clear_event(ra8_ipc_test_ch_first, @as(ht.Ra8IpcIrqEventId, soc.ipc.ra8_ipc_irq_event_count)),
    );
}

test "ipc send_message happy" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_send_message(ra8_ipc_test_ch_first, ra8_ipc_test_msg_a));
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(ra8_ipc_test_msg_a, reg.?.*.TXD);
}

test "ipc send_message full" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_full;
    try std.testing.expectEqual(fw_core.err.busy, hal.direct.ra8_ipc_send_message(ra8_ipc_test_ch_first, ra8_ipc_test_msg_b));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_send_message(ra8_ipc_test_ch_bad, ra8_ipc_test_msg_b));
}

test "ipc send_message_retry eventually succeeds" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_send_message_retry(ra8_ipc_test_ch_first, ra8_ipc_test_msg_c, 8));
    try std.testing.expectEqual(ra8_ipc_test_msg_c, reg.?.*.TXD);
}

test "ipc send_message_retry times out" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_full;
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.direct.ra8_ipc_send_message_retry(ra8_ipc_test_ch_first, ra8_ipc_test_msg_a, 2),
    );
    try std.testing.expect((reg.?.*.CLR & @as(u32, soc.ipc.ra8_ipc_clr_mask_fclr)) != 0);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_send_message_retry(ra8_ipc_test_ch_bad, 0, 1));
}

test "ipc send_burst partial on full" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = 0;
    const data = [_]u32{
        0x11111111,
        0x22222222,
        0x33333333,
        0x44444444,
        0x55555555,
        0x66666666,
    };
    var written: u32 = ipc_test_sentinel;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_ipc_send_burst(ra8_ipc_test_ch_first, &data, ra8_ipc_test_burst, &written),
    );
    try std.testing.expectEqual(ra8_ipc_test_burst, written);
    try std.testing.expectEqual(@as(u32, 0x66666666), reg.?.*.TXD);

    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_full;
    written = ipc_test_sentinel;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_send_burst(ra8_ipc_test_ch_first, &data, 3, &written));
    try std.testing.expectEqual(@as(u32, 0), written);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_send_burst(ra8_ipc_test_ch_first, null, 1, &written));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_send_burst(ra8_ipc_test_ch_first, &data, 1, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_send_burst(ra8_ipc_test_ch_bad, &data, 1, &written));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_send_burst(ra8_ipc_test_ch_first, &data, 0, &written));
}

test "ipc recv_message no data" {
    prep();
    var msg: u32 = ipc_lit_xcafe;
    try std.testing.expectEqual(fw_core.err.no_data, hal.direct.ra8_ipc_recv_message(ra8_ipc_test_ch_first, &msg));
    try std.testing.expectEqual(@as(u32, 0xCAFE), msg);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_recv_message(ra8_ipc_test_ch_first, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_recv_message(ra8_ipc_test_ch_bad, &msg));
}

test "ipc recv_message happy" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_rdy;
    reg.?.*.RXD = ra8_ipc_test_msg_a;
    var msg: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_recv_message(ra8_ipc_test_ch_first, &msg));
    try std.testing.expectEqual(ra8_ipc_test_msg_a, msg);
}

test "ipc recv_message_retry succeeds" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_rdy;
    reg.?.*.RXD = ra8_ipc_test_msg_b;
    var msg: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_recv_message_retry(ra8_ipc_test_ch_first, &msg, 4));
    try std.testing.expectEqual(ra8_ipc_test_msg_b, msg);
}

test "ipc recv_message_retry times out" {
    prep();
    var msg: u32 = 0;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_ipc_recv_message_retry(ra8_ipc_test_ch_first, &msg, 2));
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    try std.testing.expect((reg.?.*.CLR & @as(u32, soc.ipc.ra8_ipc_clr_mask_rclr)) != 0);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_recv_message_retry(ra8_ipc_test_ch_first, null, 1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_recv_message_retry(ra8_ipc_test_ch_bad, &msg, 1));
}

test "ipc recv_burst" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_rdy;
    reg.?.*.RXD = ra8_ipc_test_msg_a;
    var buf: [3]u32 = @splat(0);
    var got: u32 = ipc_lit_xff;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_recv_burst(ra8_ipc_test_ch_first, &buf, 3, &got));
    try std.testing.expectEqual(@as(u32, 3), got);
    try std.testing.expectEqual(ra8_ipc_test_msg_a, buf[0]);

    reg.?.*.STA = 0;
    got = ipc_lit_xff;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_recv_burst(ra8_ipc_test_ch_first, &buf, 3, &got));
    try std.testing.expectEqual(@as(u32, 0), got);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_recv_burst(ra8_ipc_test_ch_first, null, 1, &got));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_recv_burst(ra8_ipc_test_ch_first, &buf, 1, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_recv_burst(ra8_ipc_test_ch_bad, &buf, 1, &got));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_recv_burst(ra8_ipc_test_ch_first, &buf, 0, &got));
}

test "ipc get_status passthrough" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = @as(u32, soc.ipc.ra8_ipc_sta_mask_rdy) | @as(u32, soc.ipc.ra8_ipc_sta_mask_ferr);
    var sta: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_get_status(ra8_ipc_test_ch_first, &sta));
    try std.testing.expectEqual(@as(u32, soc.ipc.ra8_ipc_sta_mask_rdy) | @as(u32, soc.ipc.ra8_ipc_sta_mask_ferr), sta);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_get_status(ra8_ipc_test_ch_first, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_get_status(ra8_ipc_test_ch_bad, &sta));
}

test "ipc clear_status translates bits" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_ipc_clear_status(
            ra8_ipc_test_ch_first,
            @as(u32, ht.ra8_ipc_event_irq2) |
                @as(u32, ht.ra8_ipc_event_msg_ready) |
                @as(u32, ht.ra8_ipc_event_err_empty) |
                @as(u32, ht.ra8_ipc_event_err_full),
        ),
    );
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    const expected: u32 = (@as(u32, 1) << 2) |
        @as(u32, soc.ipc.ra8_ipc_clr_mask_rst) |
        @as(u32, soc.ipc.ra8_ipc_clr_mask_rclr) |
        @as(u32, soc.ipc.ra8_ipc_clr_mask_fclr);
    try std.testing.expectEqual(expected, reg.?.*.CLR);

    reg.?.*.CLR = ipc_stamp_clr;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_clear_status(ra8_ipc_test_ch_first, 0));
    try std.testing.expectEqual(@as(u32, 0xA5A5A5A5), reg.?.*.CLR);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_clear_status(ra8_ipc_test_ch_bad, 0));
}

test "ipc clear_errors" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.CLR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_clear_errors(ra8_ipc_test_ch_first));
    const expected: u32 = @as(u32, soc.ipc.ra8_ipc_clr_mask_rclr) | @as(u32, soc.ipc.ra8_ipc_clr_mask_fclr);
    try std.testing.expectEqual(expected, reg.?.*.CLR);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_clear_errors(ra8_ipc_test_ch_bad));
}

test "ipc can_send + has_data" {
    prep();
    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = 0;
    var can: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_can_send(ra8_ipc_test_ch_first, &can));
    try std.testing.expect(can);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_full;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_can_send(ra8_ipc_test_ch_first, &can));
    try std.testing.expect(!can);

    var has: bool = true;
    reg.?.*.STA = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_has_data(ra8_ipc_test_ch_first, &has));
    try std.testing.expect(!has);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_rdy;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_has_data(ra8_ipc_test_ch_first, &has));
    try std.testing.expect(has);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_can_send(ra8_ipc_test_ch_first, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_has_data(ra8_ipc_test_ch_first, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_can_send(ra8_ipc_test_ch_bad, &can));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_has_data(ra8_ipc_test_ch_bad, &has));
}

test "ipc get_attribution decodes IPCSAR/IPCPAR" {
    prep();
    const sar = soc.ipc.ra8_ipc_ipcsar();
    const par = soc.ipc.ra8_ipc_ipcpar();
    try std.testing.expect(@intFromPtr(sar) != 0);
    try std.testing.expect(@intFromPtr(par) != 0);
    sar.* = soc.ipc.ra8_ipcsar_mask_saipcir1;
    par.* = 0;
    var attr: ht.Ra8IpcAttr = .{
        .world = ht.ra8_ipc_world_secure,
        .access = ht.ra8_ipc_access_unprivileged,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_get_attribution(1, &attr));
    try std.testing.expectEqual(ht.ra8_ipc_world_non_secure, attr.world);
    try std.testing.expectEqual(ht.ra8_ipc_access_privileged, attr.access);

    attr.world = ht.ra8_ipc_world_non_secure;
    attr.access = ht.ra8_ipc_access_unprivileged;
    sar.* = 0;
    par.* = soc.ipc.ra8_ipcpar_mask_paipcir0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_get_attribution(0, &attr));
    try std.testing.expectEqual(ht.ra8_ipc_world_secure, attr.world);
    try std.testing.expectEqual(ht.ra8_ipc_access_unprivileged, attr.access);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_get_attribution(0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_get_attribution(ra8_ipc_test_ch_bad, &attr));
}

test "ipc get_nmi_attribution" {
    prep();
    const sar = soc.ipc.ra8_ipc_ipcsar();
    const par = soc.ipc.ra8_ipc_ipcpar();
    sar.* = soc.ipc.ra8_ipcsar_mask_saipcnmi1;
    par.* = soc.ipc.ra8_ipcpar_mask_paipcnmi0;

    var attr: ht.Ra8IpcAttr = .{
        .world = ht.ra8_ipc_world_secure,
        .access = ht.ra8_ipc_access_privileged,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_get_nmi_attribution(@intCast(soc.ipc.ra8_ipc_unit_ipc1), &attr));
    try std.testing.expectEqual(ht.ra8_ipc_world_non_secure, attr.world);
    try std.testing.expectEqual(ht.ra8_ipc_access_privileged, attr.access);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_get_nmi_attribution(@intCast(soc.ipc.ra8_ipc_unit_ipc0), &attr));
    try std.testing.expectEqual(ht.ra8_ipc_world_secure, attr.world);
    try std.testing.expectEqual(ht.ra8_ipc_access_unprivileged, attr.access);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_get_nmi_attribution(0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_get_nmi_attribution(ra8_ipc_test_unit_bad, &attr));
}

test "ipc get_sem_attribution" {
    prep();
    const sar = soc.ipc.ra8_ipc_ipcsar();
    const par = soc.ipc.ra8_ipc_ipcpar();
    sar.* = soc.ipc.ra8_ipcsar_mask_saipcsem1;
    par.* = soc.ipc.ra8_ipcpar_mask_paipcsem0;

    var attr: ht.Ra8IpcAttr = .{
        .world = ht.ra8_ipc_world_secure,
        .access = ht.ra8_ipc_access_privileged,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_get_sem_attribution(soc.ipc.ra8_ipc_sem_group_high, &attr));
    try std.testing.expectEqual(ht.ra8_ipc_world_non_secure, attr.world);
    try std.testing.expectEqual(ht.ra8_ipc_access_privileged, attr.access);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_get_sem_attribution(soc.ipc.ra8_ipc_sem_group_low, &attr));
    try std.testing.expectEqual(ht.ra8_ipc_world_secure, attr.world);
    try std.testing.expectEqual(ht.ra8_ipc_access_unprivileged, attr.access);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_get_sem_attribution(soc.ipc.ra8_ipc_sem_group_low, null));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_ipc_get_sem_attribution(@as(soc.ipc.Ra8IpcSemAttrGroup, 9), &attr),
    );
}

test "ipc can_access predicate" {
    prep();
    const sar = soc.ipc.ra8_ipc_ipcsar();
    const par = soc.ipc.ra8_ipc_ipcpar();
    sar.* = soc.ipc.ra8_ipcsar_mask_saipcir2;
    par.* = soc.ipc.ra8_ipcpar_mask_paipcir2;

    var want: ht.Ra8IpcAttr = .{
        .world = ht.ra8_ipc_world_non_secure,
        .access = ht.ra8_ipc_access_unprivileged,
    };
    var ok: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_can_access(ra8_ipc_test_ch_mid, &want, &ok));
    try std.testing.expect(ok);

    want.world = ht.ra8_ipc_world_secure;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_can_access(ra8_ipc_test_ch_mid, &want, &ok));
    try std.testing.expect(!ok);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_can_access(ra8_ipc_test_ch_mid, null, &ok));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_can_access(ra8_ipc_test_ch_mid, &want, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_can_access(ra8_ipc_test_ch_bad, &want, &ok));
}
