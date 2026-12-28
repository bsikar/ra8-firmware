//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_ipc shared-memory ring buffer, channel helpers, and MC/DC vectors.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const ipc_ch_unset: u8 = 0xFF;
const ra8_ipc_test_ch_first: u8 = 0;
const ra8_ipc_test_ch_one: u8 = 1;
const ra8_ipc_test_ch_mid: u8 = 2;
const ra8_ipc_test_ch_bad: u8 = 4;
const ra8_ipc_test_ch_way: u8 = 200;
const ra8_ipc_test_sem_bad: u8 = 16;
const ra8_ipc_test_ring_cap: u32 = 4;

const ra8_ipc_test_msg_a: u32 = 0xDEADBEEF;
const ra8_ipc_test_msg_b: u32 = 0x12345678;
const ra8_ipc_test_msg_c: u32 = 0xCAFEBABE;
const ra8_ipc_test_irq_ctx: usize = 0x5A5A5A5A;

const ipc_ring_lit_xff: u32 = 0xFF;

var ipc_cb_count: u32 = 0;
var ipc_cb_last_channel: u8 = ipc_ch_unset;
var ipc_cb_last_event_mask: u32 = 0;
var ipc_cb_last_message: u32 = 0;
var ipc_cb_last_ctx: ?*anyopaque = null;

var ipc_irq_cb_count: u32 = 0;
var ipc_irq_cb_last_channel: u8 = ipc_ch_unset;
var ipc_irq_cb_last_event: u8 = ipc_ch_unset;
var ipc_irq_cb_last_ctx: ?*anyopaque = null;

var ring_slots: [ra8_ipc_test_ring_cap]u32 = @splat(0);
var ring_head: u32 = 0;
var ring_tail: u32 = 0;

fn stubIpcCb(ctx: ?*anyopaque, channel: u8, event_mask: u32, message: u32) callconv(.c) void {
    ipc_cb_count += 1;
    ipc_cb_last_channel = channel;
    ipc_cb_last_event_mask = event_mask;
    ipc_cb_last_message = message;
    ipc_cb_last_ctx = ctx;
}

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
    ipc_cb_count = 0;
    ipc_cb_last_channel = ipc_ch_unset;
    ipc_cb_last_event_mask = 0;
    ipc_cb_last_message = 0;
    ipc_cb_last_ctx = null;
    ipc_irq_cb_count = 0;
    ipc_irq_cb_last_channel = ipc_ch_unset;
    ipc_irq_cb_last_event = ipc_ch_unset;
    ipc_irq_cb_last_ctx = null;
    ring_head = 0;
    ring_tail = 0;
    for (&ring_slots) |*slot| {
        slot.* = 0;
    }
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

fn makeRing() ht.Ra8IpcRing {
    return .{
        .slots = &ring_slots,
        .head = &ring_head,
        .tail = &ring_tail,
        .capacity = ra8_ipc_test_ring_cap,
        .channel = ra8_ipc_test_ch_one,
        .sem_id = 0,
        .notify_id = ht.ra8_ipc_irq_event_2,
    };
}

test "ipc ring init + predicates" {
    prep();
    var r = makeRing();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_init(&r));
    var empty: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_is_empty(&r, &empty));
    try std.testing.expect(empty);
    var full: bool = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_is_full(&r, &full));
    try std.testing.expect(!full);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_init(null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_is_empty(null, &empty));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_is_empty(&r, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_is_full(null, &full));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_is_full(&r, null));
}

test "ipc ring init bad params" {
    prep();
    var r = makeRing();
    r.slots = null;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.head = null;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.tail = null;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.capacity = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.capacity = 3;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.channel = ra8_ipc_test_ch_bad;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.sem_id = ra8_ipc_test_sem_bad;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.notify_id = @as(ht.Ra8IpcIrqEventId, soc.ipc.ra8_ipc_irq_event_count);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_ring_init(&r));
}

test "ipc ring produce/consume" {
    prep();
    var r = makeRing();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_init(&r));

    var got: u32 = ipc_ring_lit_xff;
    try std.testing.expectEqual(fw_core.err.no_data, hal.direct.ra8_ipc_ring_consume(&r, &got));
    try std.testing.expectEqual(@as(u32, 0xFF), got);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_produce(&r, ra8_ipc_test_msg_a));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_produce(&r, ra8_ipc_test_msg_b));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_consume(&r, &got));
    try std.testing.expectEqual(ra8_ipc_test_msg_a, got);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_consume(&r, &got));
    try std.testing.expectEqual(ra8_ipc_test_msg_b, got);
}

test "ipc ring full -> busy" {
    prep();
    var r = makeRing();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_init(&r));
    for (0..ra8_ipc_test_ring_cap) |i| {
        try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_produce(&r, ra8_ipc_test_msg_a + @as(u32, @intCast(i))));
    }
    var full: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_ring_is_full(&r, &full));
    try std.testing.expect(full);
    try std.testing.expectEqual(fw_core.err.busy, hal.direct.ra8_ipc_ring_produce(&r, 0xFF));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_produce(null, 0));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_consume(null, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_ring_consume(&r, null));
}

test "ipc send through channel_for_send (happy)" {
    prep();
    var send_ch: u8 = @intCast(ipc_ring_lit_xff);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, 0, &send_ch));
    try std.testing.expect(send_ch < ra8_ipc_test_ch_bad);

    const cfg = makeCfg(send_ch);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_send_message(send_ch, ra8_ipc_test_msg_c));
}

test "ipc recv through channel_for_recv (happy)" {
    prep();
    var recv_ch: u8 = @intCast(ipc_ring_lit_xff);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_channel_for_recv(soc.ipc.ra8_ipc_core_cpu0, 0, &recv_ch));
    try std.testing.expect(recv_ch < ra8_ipc_test_ch_bad);

    const cfg = makeCfg(recv_ch);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));

    const reg = soc.ipc.ra8_ipc_channel(recv_ch);
    try std.testing.expect(reg != null);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_rdy;
    reg.?.*.RXD = ra8_ipc_test_msg_a;

    var got: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_recv_message(recv_ch, &got));
    try std.testing.expectEqual(ra8_ipc_test_msg_a, got);
}

test "ipc attach recv handler -> dispatch" {
    prep();
    const cfg = makeCfg(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));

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
    try std.testing.expect(ipc_irq_cb_count >= 1);
    try std.testing.expectEqual(ra8_ipc_test_ch_first, ipc_irq_cb_last_channel);
    try std.testing.expectEqual(@as(u8, ht.ra8_ipc_irq_event_0), ipc_irq_cb_last_event);
}

test "ipc NULL-arg sweep" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_init(null));

    var out_ch: u8 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, 0, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_channel_for_recv(soc.ipc.ra8_ipc_core_cpu1, 0, null));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, 0, &out_ch));

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_recv_message(ra8_ipc_test_ch_first, null));

    var written: u32 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_send_burst(ra8_ipc_test_ch_first, null, 1, &written));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ipc_get_status(ra8_ipc_test_ch_first, null));
}

test "ipc channel out-of-range sweep" {
    prep();

    const bad_cfg = makeCfg(ra8_ipc_test_ch_bad);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_init(&bad_cfg));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_deinit(ra8_ipc_test_ch_way));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_reset_fifo(ra8_ipc_test_ch_bad));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_send_message(ra8_ipc_test_ch_bad, ra8_ipc_test_msg_a));
    var got: u32 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_recv_message(ra8_ipc_test_ch_bad, &got));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ipc_clear_errors(ra8_ipc_test_ch_bad));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_ipc_attach_event_handler(ra8_ipc_test_ch_bad, ht.ra8_ipc_irq_event_0, stubIpcIrqCb, null),
    );
}

test "ipc mailbox full rejection" {
    prep();
    const cfg = makeCfg(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));

    const reg = soc.ipc.ra8_ipc_channel(ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = soc.ipc.ra8_ipc_sta_mask_full;
    try std.testing.expectEqual(fw_core.err.busy, hal.direct.ra8_ipc_send_message(ra8_ipc_test_ch_first, ra8_ipc_test_msg_b));
}

test "ipc mailbox empty rejection" {
    prep();
    const cfg = makeCfg(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));

    var got: u32 = 0;
    try std.testing.expectEqual(fw_core.err.no_data, hal.direct.ra8_ipc_recv_message(ra8_ipc_test_ch_first, &got));
}

test "ipc MC/DC: can_access + dispatch 2-cond decisions" {
    prep();
    const sar = soc.ipc.ra8_ipc_ipcsar();
    const par = soc.ipc.ra8_ipc_ipcpar();
    var ok: bool = false;
    const live_bit: u32 = @as(u32, 1) << (@as(u5, @intCast(soc.ipc.ra8_ipc_attr_shift_ir_base)) + @as(u5, ra8_ipc_test_ch_mid));
    sar.* = live_bit;
    par.* = live_bit;
    const want_v1: ht.Ra8IpcAttr = .{
        .world = ht.ra8_ipc_world_non_secure,
        .access = ht.ra8_ipc_access_unprivileged,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_can_access(ra8_ipc_test_ch_mid, &want_v1, &ok));
    try std.testing.expect(ok);

    const want_v2: ht.Ra8IpcAttr = .{
        .world = ht.ra8_ipc_world_secure,
        .access = ht.ra8_ipc_access_unprivileged,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_can_access(ra8_ipc_test_ch_mid, &want_v2, &ok));
    try std.testing.expect(!ok);

    const want_v3: ht.Ra8IpcAttr = .{
        .world = ht.ra8_ipc_world_non_secure,
        .access = ht.ra8_ipc_access_privileged,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_can_access(ra8_ipc_test_ch_mid, &want_v3, &ok));
    try std.testing.expect(!ok);

    prep();
    const cfg = makeCfg(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ipc_attach_handler(stubIpcCb, null));
    hal.direct.ra8_ipc_dispatch(ra8_ipc_test_ch_first);
    try std.testing.expectEqual(@as(u32, 0), ipc_cb_count);
}
