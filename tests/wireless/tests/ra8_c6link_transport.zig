// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Transport, framing, RPC-guard, and remote-error facade tests.

const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const fw_core = @import("fw_core");
const fw_c6link = @import("fw_c6link");
const c6_model = @import("ra8_c6_model");
const c6link_model = @import("ra8_c6link_model");
const fw_err = fw_core.err;

const RxView = @typeInfo(@typeInfo(@typeInfo(
    @TypeOf(fw_c6link.lib.wire.frameClassify),
).@"fn".param_types[1].?).optional.child).pointer.child;

fn setHciRx(link: ?*fw_c6link.Link, cb: fw_c6link.types.RxCb, ctx: ?*anyopaque) fw_err.Err {
    return fw_c6link.abi.fw_c6link_set_hci_rx(link, @ptrCast(cb), ctx);
}

fn rpcCall(link: ?*fw_c6link.Link, req: ?*anyopaque, resp_id: u32, take: fw_c6link.types.TakeFn, take_ctx: ?*anyopaque) fw_err.Err {
    return fw_c6link.lib.call.rpcCall(link, req, resp_id, take, take_ctx);
}

const stray_len: u16 = 16;
const junk_len: u16 = 3;
const hdr_off_lo: usize = 4;
const stray_first: u16 = 0xF0;
const junk_octet: u8 = 0xFF;

var oversize: [fw_c6link.types.ra8_c6link_frame_bytes]u8 = @splat(0);

const HciRxCap = struct {
    calls: u8 = 0,
    last_len: u16 = 0,
    last_pkt: [32]u8 = @splat(0),
};

fn errCode(val: anytype) fw_err.Err {
    return @intCast(val);
}

fn captureHciRx(ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void {
    const cap: *HciRxCap = @ptrCast(@alignCast(ctx));
    cap.calls += 1;
    cap.last_len = len;
    const take: usize = @min(@as(usize, len), cap.last_pkt.len);
    @memcpy(cap.last_pkt[0..take], frame.?[0..take]);
}

// MC/DC: `(len == 0) || (len > k_ra8_c6link_max_payload)` in `fw_c6link_eth_send`.
test "c6link Ethernet data plane" {
    c6link_model.bringup();
    var frame: [c6_model.c6m_eth_len]u8 = @splat(0);
    for (&frame, 0..) |*b, i| {
        b.* = @truncate(0x20 + i);
    }
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_eth_send(c6link_model.link(), &frame, frame.len),
    );
    try std.testing.expectEqual(@as(u16, @intCast(c6_model.c6m_eth_len)), c6_model.ra8_c6_model().*.eth_tx_len);
    try std.testing.expectEqualSlices(u8, &frame, c6_model.ra8_c6_model().*.eth_tx[0..frame.len]);

    try std.testing.expectEqual(
        errCode(fw_err.invalid_size),
        fw_c6link.abi.fw_c6link_eth_send(c6link_model.link(), &frame, 0),
    );
    try std.testing.expectEqual(
        errCode(fw_err.invalid_size),
        fw_c6link.abi.fw_c6link_eth_send(c6link_model.link(), &frame, @as(u16, @intCast(fw_c6link.types.ra8_c6link_max_payload)) + 1),
    );
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.abi.fw_c6link_eth_send(c6link_model.link(), null, 1),
    );
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_eth_send(null, &frame, 1));

    c6link_model.bringup();
    c6_model.ra8_c6_model_emit_eth();
    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 2, &stats));
    try std.testing.expectEqual(@as(u16, @intCast(c6_model.c6m_eth_len)), c6link_model.rxLen());
    try std.testing.expectEqual(@as(u32, 1), stats.eth_in);

    c6link_model.bringup();
    const slot = c6_model.ra8_c6_model_slot();
    fw_c6link.lib.wire.frameSeal(slot, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv))), 0, 4);
    stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 2, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.unrouted);
    try std.testing.expectEqual(@as(u16, 0), c6link_model.rxLen());

    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_close(c6link_model.link()));
    try std.testing.expectEqual(
        errCode(fw_err.not_initialized),
        fw_c6link.abi.fw_c6link_eth_send(c6link_model.link(), &frame, frame.len),
    );
}

test "c6link HCI data plane" {
    c6link_model.bringup();

    const cmd_reset = [4]u8{ 0x01, 0x03, 0x0C, 0x00 };
    const acl_pkt = [7]u8{ 0x02, 0x42, 0x00, 0x02, 0x00, 0xAA, 0xBB };
    const bad_evt = [4]u8{ 0x04, 0x0E, 0x01, 0x00 };

    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_hci_send(c6link_model.link(), &cmd_reset, cmd_reset.len),
    );
    const model = c6_model.ra8_c6_model();
    try std.testing.expectEqual(@as(u8, 0x01), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 3), model.hci_tx_len);
    try std.testing.expectEqualSlices(u8, cmd_reset[1..], model.hci_tx[0..3]);

    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.abi.fw_c6link_hci_send(c6link_model.link(), &acl_pkt, acl_pkt.len),
    );
    try std.testing.expectEqual(@as(u8, 0x02), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 6), model.hci_tx_len);
    try std.testing.expectEqualSlices(u8, acl_pkt[1..], model.hci_tx[0..6]);

    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_hci_send(null, &cmd_reset, 4));
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.abi.fw_c6link_hci_send(c6link_model.link(), null, 4),
    );
    try std.testing.expectEqual(
        errCode(fw_err.invalid_size),
        fw_c6link.abi.fw_c6link_hci_send(c6link_model.link(), &cmd_reset, 1),
    );
    try std.testing.expectEqual(
        errCode(fw_err.invalid_size),
        fw_c6link.abi.fw_c6link_hci_send(
            c6link_model.link(),
            &cmd_reset,
            @as(u16, @intCast(fw_c6link.types.ra8_c6link_hci_max_packet)) + 1,
        ),
    );
    try std.testing.expectEqual(
        errCode(fw_err.invalid_arg),
        fw_c6link.abi.fw_c6link_hci_send(c6link_model.link(), &bad_evt, 4),
    );

    c6link_model.bringup();
    var cap: HciRxCap = .{};
    try std.testing.expectEqual(errCode(fw_err.null_ptr), setHciRx(null, captureHciRx, &cap));
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        setHciRx(c6link_model.link(), captureHciRx, &cap),
    );

    const evt_cc = [7]u8{ 0x04, 0x0E, 0x04, 0x01, 0x03, 0x0C, 0x00 };
    c6_model.ra8_c6_model_emit_hci(&evt_cc, evt_cc.len);
    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 2, &stats));
    try std.testing.expectEqual(@as(u8, 1), cap.calls);
    try std.testing.expectEqual(@as(u16, evt_cc.len), cap.last_len);
    try std.testing.expectEqualSlices(u8, &evt_cc, cap.last_pkt[0..evt_cc.len]);
    try std.testing.expectEqual(@as(u16, 0), c6link_model.rxLen());
    try std.testing.expectEqual(@as(u32, 0), stats.eth_in);
    try std.testing.expectEqual(@as(u32, 0), stats.unrouted);

    try std.testing.expectEqual(errCode(fw_err.ok), setHciRx(c6link_model.link(), null, null));
    c6_model.ra8_c6_model_emit_hci(&evt_cc, evt_cc.len);
    stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 2, &stats));
    try std.testing.expectEqual(@as(u8, 1), cap.calls);
    try std.testing.expectEqual(@as(u32, 0), stats.unrouted);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_close(c6link_model.link()));
    try std.testing.expectEqual(
        errCode(fw_err.not_initialized),
        setHciRx(c6link_model.link(), captureHciRx, &cap),
    );
    try std.testing.expectEqual(
        errCode(fw_err.not_initialized),
        fw_c6link.abi.fw_c6link_hci_send(c6link_model.link(), &cmd_reset, 4),
    );
}

test "c6link transport faults" {
    c6link_model.reset();
    c6_model.ra8_c6_model().*.handshake = false;
    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(
        errCode(fw_err.hw_timeout),
        fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 8, &stats),
    );
    try std.testing.expectEqual(@as(u32, 0), stats.transfers);
    try std.testing.expectEqual(@as(u32, @intCast(fw_c6link.types.ra8_c6link_hs_giveup)), stats.hs_timeouts);

    c6link_model.reset();
    c6_model.ra8_c6_model().*.fail_transfer = true;
    stats = .{};
    try std.testing.expectEqual(
        errCode(fw_err.spi_error),
        fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 8, &stats),
    );

    c6link_model.reset();
    c6_model.ra8_c6_model().*.fail_transfer = true;
    var fw: fw_c6link.FwVersion = .{};
    try std.testing.expectEqual(
        errCode(fw_err.spi_error),
        fw_c6link.abi.fw_c6link_fw_version(c6link_model.link(), &fw),
    );

    c6link_model.reset();
    c6_model.ra8_c6_model().*.fail_transfer = true;
    const frame: [c6_model.c6m_eth_len]u8 = @splat(0);
    try std.testing.expectEqual(
        errCode(fw_err.spi_error),
        fw_c6link.abi.fw_c6link_eth_send(c6link_model.link(), &frame, frame.len),
    );

    c6link_model.reset();
    c6_model.ra8_c6_model().*.handshake = false;
    try std.testing.expectEqual(
        errCode(fw_err.hw_timeout),
        fw_c6link.abi.fw_c6link_eth_send(c6link_model.link(), &frame, frame.len),
    );

    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_poll(null, 1, null));
    c6link_model.reset();
    try std.testing.expectEqual(
        errCode(fw_err.invalid_arg),
        fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 0, null),
    );
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_close(c6link_model.link()));
    try std.testing.expectEqual(
        errCode(fw_err.not_initialized),
        fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 1, null),
    );
}

test "c6link undecodable control frames" {
    c6link_model.reset();
    var slot = c6_model.ra8_c6_model_slot();
    const hdr_bytes: usize = @intCast(fw_c6link.types.ra8_c6link_header_bytes);
    for (0..stray_len) |i| {
        slot.?[hdr_bytes + i] = @truncate(stray_first + i);
    }
    fw_c6link.lib.wire.frameSeal(slot, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, stray_len);

    slot = c6_model.ra8_c6_model_slot();
    const payload = slot.? + hdr_bytes;
    var body_at: u16 = 0;
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        fw_c6link.lib.wire.tlvOpen(payload, @intCast(fw_c6link.types.ra8_c6link_max_payload), junk_len, &body_at),
    );
    for (0..junk_len) |i| {
        payload[body_at + i] = junk_octet;
    }
    fw_c6link.lib.wire.frameSeal(slot, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, body_at + junk_len);

    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 4, &stats));
    try std.testing.expectEqual(@as(u32, 2), stats.undecodable);
    try std.testing.expectEqual(@as(u8, 0), c6link_model.eventCount());
}

test "c6link rejected and unmodelled frames" {
    c6link_model.reset();

    var slot = c6_model.ra8_c6_model_slot();
    fw_c6link.lib.wire.frameSeal(slot, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, junk_len);
    slot.?[hdr_off_lo] = 0;

    slot = c6_model.ra8_c6_model_slot();
    fw_c6link.lib.wire.frameSeal(slot, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, junk_len);
    slot.?[@intCast(fw_c6link.types.ra8_c6link_header_bytes)] +%= 1;

    c6_model.ra8_c6_model_emit_unmodelled_event();
    c6_model.ra8_c6_model_emit_inbound_request();

    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 8, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.malformed);
    try std.testing.expectEqual(@as(u32, 1), stats.bad_checksum);
    try std.testing.expectEqual(@as(u32, 2), stats.rpc_in);
    try std.testing.expectEqual(@as(u32, 1), stats.undecodable);
    try std.testing.expectEqual(@as(u8, 0), c6link_model.eventCount());

    c6link_model.reset();
    c6_model.ra8_c6_model_emit_hollow_events();
    stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 4, &stats));
    try std.testing.expectEqual(@as(u8, 2), c6link_model.eventCount());
    const ev0 = c6link_model.event(0).?;
    const ev1 = c6link_model.event(1).?;
    try std.testing.expectEqual(@as(fw_c6link.types.EventKind, @intCast(fw_c6link.types.ra8_c6link_event_sta_connected)), ev0.kind);
    try std.testing.expectEqual(@as(u8, 0), ev0.ssid_len);
    try std.testing.expectEqual(@as(fw_c6link.types.EventKind, @intCast(fw_c6link.types.ra8_c6link_event_sta_disconnected)), ev1.kind);
    try std.testing.expectEqual(@as(u16, 0), ev1.reason);
}

// MC/DC: `(link == nullptr) || (req == nullptr) || (take == nullptr)`.
test "c6link request guards" {
    c6link_model.bringup();

    var req = ra8_c6proto.schema.RpcMessage.initCmd(0, .wifi_start);
    var take = fw_c6link.rpc_types.TakeCtx{
        .link = c6link_model.link(),
        .out = null,
        .rpc_id = 0,
    };
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        rpcCall(null, &req, 0, fw_c6link.lib.take.takeResp, &take),
    );
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        rpcCall(c6link_model.link(), null, 0, fw_c6link.lib.take.takeResp, &take),
    );
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        rpcCall(c6link_model.link(), &req, 0, null, &take),
    );

    const link = c6link_model.link();
    link.tx_len = 1;
    try std.testing.expectEqual(
        errCode(fw_err.busy),
        rpcCall(link, &req, 0, fw_c6link.lib.take.takeResp, &take),
    );
    link.tx_len = 0;

    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_close(link));
    try std.testing.expectEqual(
        errCode(fw_err.not_initialized),
        rpcCall(link, &req, 0, fw_c6link.lib.take.takeResp, &take),
    );

    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.lib.pump.pumpAbi(null, 1, &stats));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.lib.pump.pumpAbi(link, 1, null));

    c6link_model.bringup();
    var big = ra8_c6proto.schema.RpcMessage.initCmd(0, .{ .ota_write = .{ .ota_data = &oversize } });
    const link2 = c6link_model.link();
    @memset(&link2.tx, junk_octet);
    try std.testing.expectEqual(
        errCode(fw_err.invalid_size),
        rpcCall(link2, &big, 0, fw_c6link.lib.take.takeResp, &take),
    );
    try std.testing.expect(std.mem.allEqual(u8, &link2.tx, 0));
}

// MC/DC: private entry-point null guards, `(if_type == ESP_STA_IF) || (if_type == ESP_AP_IF)`,
// and `armed || (tx_len != 0U)`.
test "c6link facade guard vectors" {
    c6link_model.reset();

    var ev: fw_c6link.Event = .{};
    ev.kind = @intCast(fw_c6link.types.ra8_c6link_event_boot);
    var view: RxView = std.mem.zeroInit(RxView, .{});
    view.offset = @intCast(fw_c6link.types.ra8_c6link_header_bytes);
    view.len = 1;
    view.if_type = @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.sta)));
    var payload: [4]u8 = @splat(0);

    fw_c6link.lib.emit.emitAbi(c6link_model.link(), &ev);
    try std.testing.expectEqual(@as(u8, 1), c6link_model.eventCount());
    fw_c6link.lib.emit.emitAbi(null, &ev);
    fw_c6link.lib.emit.emitAbi(c6link_model.link(), null);
    try std.testing.expectEqual(@as(u8, 1), c6link_model.eventCount());

    try std.testing.expect(!fw_c6link.lib.dispatch.dispatchAbi(c6link_model.link(), @ptrCast(&view)));
    try std.testing.expect(!fw_c6link.lib.dispatch.dispatchAbi(null, @ptrCast(&view)));
    try std.testing.expect(!fw_c6link.lib.dispatch.dispatchAbi(c6link_model.link(), null));

    try std.testing.expect(!fw_c6link.lib.consume.rpcConsume(c6link_model.link(), &payload, payload.len));
    try std.testing.expect(!fw_c6link.lib.consume.rpcConsume(null, &payload, payload.len));
    try std.testing.expect(!fw_c6link.lib.consume.rpcConsume(c6link_model.link(), null, payload.len));

    var fault: fw_c6link.Fault = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_last_fault(c6link_model.link(), &fault));
    try std.testing.expectEqual(errCode(fw_err.null_ptr), fw_c6link.abi.fw_c6link_last_fault(null, &fault));
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.abi.fw_c6link_last_fault(c6link_model.link(), null),
    );

    c6link_model.reset();
    const slot = c6_model.ra8_c6_model_slot();
    fw_c6link.lib.wire.frameSeal(slot, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.ap))), 0, @intCast(c6_model.c6m_eth_len));
    var stats: fw_c6link.Stats = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(c6link_model.link(), 2, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.eth_in);
    try std.testing.expectEqual(@as(u16, @intCast(c6_model.c6m_eth_len)), c6link_model.rxLen());

    c6link_model.reset();
    var req = ra8_c6proto.schema.RpcMessage.initCmd(0, .wifi_start);
    var take = fw_c6link.rpc_types.TakeCtx{
        .link = c6link_model.link(),
        .out = null,
        .rpc_id = 0,
    };
    const link = c6link_model.link();
    link.wait.armed = true;
    link.tx_len = 0;
    try std.testing.expectEqual(
        errCode(fw_err.busy),
        rpcCall(link, &req, 0, fw_c6link.lib.take.takeResp, &take),
    );
    link.wait.armed = false;
}

test "c6link remote error mapping" {
    c6link_model.reset();
    const link = c6link_model.link();
    try std.testing.expectEqual(errCode(fw_err.no_mem), fw_c6link.lib.resp.respAbi(link, 1, @as(i32, 0x101)));
    try std.testing.expectEqual(
        errCode(fw_err.invalid_arg),
        fw_c6link.lib.resp.respAbi(link, 2, @as(i32, 0x102)),
    );
    try std.testing.expectEqual(
        errCode(fw_err.invalid_state),
        fw_c6link.lib.resp.respAbi(link, 3, @as(i32, 0x103)),
    );
    try std.testing.expectEqual(
        errCode(fw_err.invalid_size),
        fw_c6link.lib.resp.respAbi(link, 4, @as(i32, 0x104)),
    );
    try std.testing.expectEqual(errCode(fw_err.not_found), fw_c6link.lib.resp.respAbi(link, 5, @as(i32, 0x105)));
    try std.testing.expectEqual(
        errCode(fw_err.not_supported),
        fw_c6link.lib.resp.respAbi(link, 6, @as(i32, 0x106)),
    );
    try std.testing.expectEqual(errCode(fw_err.timeout), fw_c6link.lib.resp.respAbi(link, 7, @as(i32, 0x107)));
    try std.testing.expectEqual(
        errCode(fw_err.protocol_error),
        fw_c6link.lib.resp.respAbi(link, 8, @as(i32, 0x108)),
    );
    try std.testing.expectEqual(
        errCode(fw_err.checksum_mismatch),
        fw_c6link.lib.resp.respAbi(link, 9, @as(i32, 0x109)),
    );
    try std.testing.expectEqual(
        errCode(fw_err.access_denied),
        fw_c6link.lib.resp.respAbi(link, 10, @as(i32, 0x10D)),
    );
    try std.testing.expectEqual(errCode(fw_err.protocol_error), fw_c6link.lib.resp.respAbi(link, 11, @as(i32, -1)));
    var fault: fw_c6link.Fault = .{};
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_last_fault(link, &fault));
    try std.testing.expectEqual(@as(u32, 11), fault.rpc_id);
    try std.testing.expectEqual(@as(i32, @intCast(@as(i32, -1))), fault.resp);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.lib.resp.respAbi(link, 12, @as(i32, 0)));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_last_fault(link, &fault));
    try std.testing.expectEqual(@as(u32, 0), fault.rpc_id);
    try std.testing.expectEqual(@as(i32, @intCast(@as(i32, 0))), fault.resp);
}

test "c6link RA8FW-276 bootup PRIV INIT tolerance" {
    const boot_init = [14]u8{
        @intCast(ra8_c6proto.PrivInit.event_init),
        12,
        @intCast(@as(u32, 0x12)),
        1,
        0x0D,
        @intCast(@as(u32, 0x11)),
        1,
        0x60,
        @intCast(@as(u32, 0x17)),
        4,
        11,
        12,
        2,
        0,
    };

    c6link_model.reset();
    var slot = c6_model.ra8_c6_model_slot();
    const hdr_bytes: usize = @intCast(fw_c6link.types.ra8_c6link_header_bytes);
    @memcpy(slot.?[hdr_bytes .. hdr_bytes + boot_init.len], &boot_init);
    fw_c6link.lib.wire.frameSeal(slot, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv))), 0, boot_init.len);
    slot.?[0] = @intCast((@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv)))) & 0x0F) | (1 << 4));

    var stats: fw_c6link.Stats = .{};
    var link = c6link_model.link();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(link, 2, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.data);
    try std.testing.expectEqual(@as(u32, 0), stats.bad_checksum);
    try std.testing.expectEqual(@as(u32, 0), stats.unrouted);
    try std.testing.expectEqual(@as(u32, 1), stats.events);
    try std.testing.expect(link.boot_seen);
    try std.testing.expectEqual(@as(u8, 1), c6link_model.eventCount());
    try std.testing.expectEqual(
        @as(fw_c6link.types.EventKind, @intCast(fw_c6link.types.ra8_c6link_event_boot)),
        c6link_model.event(0).?.kind,
    );

    c6link_model.reset();
    slot = c6_model.ra8_c6_model_slot();
    const non_init = [2]u8{ 0x23, 0 };
    @memcpy(slot.?[hdr_bytes .. hdr_bytes + non_init.len], &non_init);
    fw_c6link.lib.wire.frameSeal(slot, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv))), 0, non_init.len);
    slot.?[0] = @intCast((@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv)))) & 0x0F) | (1 << 4));

    stats = .{};
    link = c6link_model.link();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_poll(link, 1, &stats));
    try std.testing.expectEqual(@as(u32, 0), stats.data);
    try std.testing.expectEqual(@as(u32, 1), stats.bad_checksum);
    try std.testing.expectEqual(@as(u32, 0), stats.events);
    try std.testing.expect(!link.boot_seen);
    try std.testing.expectEqual(@as(u8, 0), c6link_model.eventCount());
}
