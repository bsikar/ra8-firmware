//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_ipc shared-memory ring buffer, channel helpers, and MC/DC vectors.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_ipc_ch_unset: u8 = 0xFF;
const k_ra8_ipc_test_ch_first: u8 = 0;
const k_ra8_ipc_test_ch_one: u8 = 1;
const k_ra8_ipc_test_ch_mid: u8 = 2;
const k_ra8_ipc_test_ch_bad: u8 = 4;
const k_ra8_ipc_test_ch_way: u8 = 200;
const k_ra8_ipc_test_sem_bad: u8 = 16;
const k_ra8_ipc_test_ring_cap: u32 = 4;

const k_ra8_ipc_test_msg_a: u32 = 0xDEADBEEF;
const k_ra8_ipc_test_msg_b: u32 = 0x12345678;
const k_ra8_ipc_test_msg_c: u32 = 0xCAFEBABE;
const k_ra8_ipc_test_irq_ctx: usize = 0x5A5A5A5A;

const k_ipc_ring_lit_xff: u32 = 0xFF;

var s_ipc_cb_count: u32 = 0;
var s_ipc_cb_last_channel: u8 = k_ipc_ch_unset;
var s_ipc_cb_last_event_mask: u32 = 0;
var s_ipc_cb_last_message: u32 = 0;
var s_ipc_cb_last_ctx: ?*anyopaque = null;

var s_ipc_irq_cb_count: u32 = 0;
var s_ipc_irq_cb_last_channel: u8 = k_ipc_ch_unset;
var s_ipc_irq_cb_last_event: u8 = k_ipc_ch_unset;
var s_ipc_irq_cb_last_ctx: ?*anyopaque = null;

var s_ring_slots: [k_ra8_ipc_test_ring_cap]u32 = @splat(0);
var s_ring_head: u32 = 0;
var s_ring_tail: u32 = 0;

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
    s_ring_head = 0;
    s_ring_tail = 0;
    for (&s_ring_slots) |*slot| {
        slot.* = 0;
    }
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

fn makeRing() c.ra8_ipc_ring_t {
    return .{
        .slots = &s_ring_slots,
        .head = &s_ring_head,
        .tail = &s_ring_tail,
        .capacity = k_ra8_ipc_test_ring_cap,
        .channel = k_ra8_ipc_test_ch_one,
        .sem_id = 0,
        .notify_id = c.k_ra8_ipc_irq_event_2,
    };
}

test "ipc ring init + predicates" {
    prep();
    var r = makeRing();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_init(&r));
    var empty: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_is_empty(&r, &empty));
    try std.testing.expect(empty);
    var full: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_is_full(&r, &full));
    try std.testing.expect(!full);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_init(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_is_empty(null, &empty));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_is_empty(&r, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_is_full(null, &full));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_is_full(&r, null));
}

test "ipc ring init bad params" {
    prep();
    var r = makeRing();
    r.slots = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.head = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.tail = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.capacity = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.capacity = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.channel = k_ra8_ipc_test_ch_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.sem_id = k_ra8_ipc_test_sem_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_ring_init(&r));

    r = makeRing();
    r.notify_id = @as(c.ra8_ipc_irq_event_id_t, c.k_ra8_ipc_irq_event_count);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_ring_init(&r));
}

test "ipc ring produce/consume" {
    prep();
    var r = makeRing();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_init(&r));

    var got: u32 = k_ipc_ring_lit_xff;
    try std.testing.expectEqual(c.k_ra8_err_no_data, c.ra8_ipc_ring_consume(&r, &got));
    try std.testing.expectEqual(@as(u32, 0xFF), got);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_produce(&r, k_ra8_ipc_test_msg_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_produce(&r, k_ra8_ipc_test_msg_b));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_consume(&r, &got));
    try std.testing.expectEqual(k_ra8_ipc_test_msg_a, got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_consume(&r, &got));
    try std.testing.expectEqual(k_ra8_ipc_test_msg_b, got);
}

test "ipc ring full -> busy" {
    prep();
    var r = makeRing();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_init(&r));
    for (0..k_ra8_ipc_test_ring_cap) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_produce(&r, k_ra8_ipc_test_msg_a + @as(u32, @intCast(i))));
    }
    var full: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_ring_is_full(&r, &full));
    try std.testing.expect(full);
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_ipc_ring_produce(&r, 0xFF));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_produce(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_consume(null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_ring_consume(&r, null));
}

test "ipc send through channel_for_send (happy)" {
    prep();
    var send_ch: u8 = @intCast(k_ipc_ring_lit_xff);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, 0, &send_ch));
    try std.testing.expect(send_ch < k_ra8_ipc_test_ch_bad);

    const cfg = makeCfg(send_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_send_message(send_ch, k_ra8_ipc_test_msg_c));
}

test "ipc recv through channel_for_recv (happy)" {
    prep();
    var recv_ch: u8 = @intCast(k_ipc_ring_lit_xff);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_channel_for_recv(c.k_ra8_ipc_core_cpu0, 0, &recv_ch));
    try std.testing.expect(recv_ch < k_ra8_ipc_test_ch_bad);

    const cfg = makeCfg(recv_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));

    const reg = c.ra8_ipc_channel(recv_ch);
    try std.testing.expect(reg != null);
    reg.?.*.STA = c.k_ra8_ipc_sta_mask_rdy;
    reg.?.*.RXD = k_ra8_ipc_test_msg_a;

    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_recv_message(recv_ch, &got));
    try std.testing.expectEqual(k_ra8_ipc_test_msg_a, got);
}

test "ipc attach recv handler -> dispatch" {
    prep();
    const cfg = makeCfg(k_ra8_ipc_test_ch_first);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_attach_event_handler(
            k_ra8_ipc_test_ch_first,
            c.k_ra8_ipc_irq_event_0,
            stubIpcIrqCb,
            @ptrFromInt(k_ra8_ipc_test_irq_ctx),
        ),
    );
    const reg = c.ra8_ipc_channel(k_ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = c.k_ra8_ipc_sta_mask_irq0;
    c.ra8_ipc_dispatch(k_ra8_ipc_test_ch_first);
    try std.testing.expect(s_ipc_irq_cb_count >= 1);
    try std.testing.expectEqual(k_ra8_ipc_test_ch_first, s_ipc_irq_cb_last_channel);
    try std.testing.expectEqual(@as(u8, c.k_ra8_ipc_irq_event_0), s_ipc_irq_cb_last_event);
}

test "ipc NULL-arg sweep" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_init(null));

    var out_ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_channel_for_recv(c.k_ra8_ipc_core_cpu1, 0, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, 0, &out_ch));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_recv_message(k_ra8_ipc_test_ch_first, null));

    var written: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_send_burst(k_ra8_ipc_test_ch_first, null, 1, &written));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_get_status(k_ra8_ipc_test_ch_first, null));
}

test "ipc channel out-of-range sweep" {
    prep();

    const bad_cfg = makeCfg(k_ra8_ipc_test_ch_bad);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_init(&bad_cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_deinit(k_ra8_ipc_test_ch_way));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_reset_fifo(k_ra8_ipc_test_ch_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_send_message(k_ra8_ipc_test_ch_bad, k_ra8_ipc_test_msg_a));
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_recv_message(k_ra8_ipc_test_ch_bad, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_clear_errors(k_ra8_ipc_test_ch_bad));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ipc_attach_event_handler(k_ra8_ipc_test_ch_bad, c.k_ra8_ipc_irq_event_0, stubIpcIrqCb, null),
    );
}

test "ipc mailbox full rejection" {
    prep();
    const cfg = makeCfg(k_ra8_ipc_test_ch_first);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));

    const reg = c.ra8_ipc_channel(k_ra8_ipc_test_ch_first);
    try std.testing.expect(reg != null);
    reg.?.*.STA = c.k_ra8_ipc_sta_mask_full;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_ipc_send_message(k_ra8_ipc_test_ch_first, k_ra8_ipc_test_msg_b));
}

test "ipc mailbox empty rejection" {
    prep();
    const cfg = makeCfg(k_ra8_ipc_test_ch_first);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));

    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_no_data, c.ra8_ipc_recv_message(k_ra8_ipc_test_ch_first, &got));
}

test "ipc MC/DC: can_access + dispatch 2-cond decisions" {
    prep();
    const sar = c.ra8_ipc_ipcsar();
    const par = c.ra8_ipc_ipcpar();
    var ok: bool = false;
    const live_bit: u32 = @as(u32, 1) << (@as(u5, @intCast(c.k_ra8_ipc_attr_shift_ir_base)) + @as(u5, k_ra8_ipc_test_ch_mid));
    sar.* = live_bit;
    par.* = live_bit;
    const want_v1: c.ra8_ipc_attr_t = .{
        .world = c.k_ra8_ipc_world_non_secure,
        .access = c.k_ra8_ipc_access_unprivileged,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_can_access(k_ra8_ipc_test_ch_mid, &want_v1, &ok));
    try std.testing.expect(ok);

    const want_v2: c.ra8_ipc_attr_t = .{
        .world = c.k_ra8_ipc_world_secure,
        .access = c.k_ra8_ipc_access_unprivileged,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_can_access(k_ra8_ipc_test_ch_mid, &want_v2, &ok));
    try std.testing.expect(!ok);

    const want_v3: c.ra8_ipc_attr_t = .{
        .world = c.k_ra8_ipc_world_non_secure,
        .access = c.k_ra8_ipc_access_privileged,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_can_access(k_ra8_ipc_test_ch_mid, &want_v3, &ok));
    try std.testing.expect(!ok);

    prep();
    const cfg = makeCfg(k_ra8_ipc_test_ch_first);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_attach_handler(stubIpcCb, null));
    c.ra8_ipc_dispatch(k_ra8_ipc_test_ch_first);
    try std.testing.expectEqual(@as(u32, 0), s_ipc_cb_count);
}
