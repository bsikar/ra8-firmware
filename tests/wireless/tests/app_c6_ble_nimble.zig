// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host integration tests driving real Apache NimBLE over `ra8_ble`,
//! `ble_hci_c6link`, and `fw_c6link` against `ra8_c6_model`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_c6link = @import("fw_c6link");
const ble_host = @import("ra8_ble_host");
const mocks = @import("ra8_test_mocks");
const c6_model = @import("ra8_c6_model");
const fw_err = fw_core.err;
const ble_nimble = @import("c6_ble_nimble_core");
const hal = @import("ra8_hal");
const npl_host = @import("nimble_npl_host.zig");

comptime {
    _ = npl_host;
}

const test_arena_bytes: usize = 4096;
const max_opcodes: usize = 24;
const max_evts: usize = 16;
const adv_buf_bytes: usize = 32;
const h4_cmd: u8 = 0x01;
const h4_acl: u8 = 0x02;
const h4_evt: u8 = 0x04;
const evt_disconn_comp: u8 = 0x05;
const evt_cmd_complete: u8 = 0x0E;
const evt_le_meta: u8 = 0x3E;
const le_sub_conn_comp: u8 = 0x01;
const test_conn_handle: u16 = 0x0001;
const pump_budget: u32 = 64;

const TransferFn = ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u16) callconv(.c) fw_err.Err;

const TestC6Responder = struct {
    base_transfer: TransferFn = null,
    seen_opcodes: [max_opcodes]u16 = @splat(0),
    seen_n: u8 = 0,
    adv_len: u8 = 0,
    adv_data: [adv_buf_bytes]u8 = @splat(0),
    adv_enabled: bool = false,
    acl_tx_seen: bool = false,
    acl_tx_att_op: u8 = 0,
    acl_tx_len: u16 = 0,
};

var rsp: TestC6Responder = .{};
var test_arena: [test_arena_bytes]u8 align(16) = @splat(0);
var evt_log: [max_evts]u8 = @splat(0);
var evt_n: u8 = 0;

const c6_bd_addr = [6]u8{ 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC };
const star_hci0_addr = [6]u8{ 0x8C, 0x04, 0x4D, 0x67, 0xCF, 0x2C };

fn errCode(val: anytype) fw_err.Err {
    return @intCast(val);
}

fn emitCcWithPayload(opcode: u16, extra: []const u8) void {
    var evt: [72]u8 align(16) = @splat(0);
    const extra_len: u8 = @intCast(extra.len);
    evt[0] = h4_evt;
    evt[1] = evt_cmd_complete;
    evt[2] = 4 + extra_len;
    evt[3] = 0x01;
    evt[4] = @truncate(opcode);
    evt[5] = @truncate(opcode >> 8);
    evt[6] = 0x00;
    if (extra.len > 0) {
        @memcpy(evt[7 .. 7 + extra.len], extra);
    }
    c6_model.ra8_c6_model_emit_hci(&evt, 7 + @as(u16, extra_len));
}

fn handleHciCmd(opcode: u16, hci_tx: [*]const u8) void {
    if (rsp.seen_n < max_opcodes) {
        rsp.seen_opcodes[rsp.seen_n] = opcode;
        rsp.seen_n += 1;
    }

    switch (opcode) {
        0x1001 => {
            const ver = [8]u8{ 11, 0x00, 0x00, 11, 0xE5, 0x02, 0x00, 0x00 };
            emitCcWithPayload(opcode, &ver);
        },
        0x1002 => {
            const cmds: [64]u8 align(16) = @splat(0);
            emitCcWithPayload(opcode, &cmds);
        },
        0x1003 => {
            var feat: [8]u8 align(16) = @splat(0);
            feat[4] = 0x60; // LE Supported (Controller)
            emitCcWithPayload(opcode, &feat);
        },
        0x2002 => {
            const le_buf = [3]u8{ 0xFB, 0x00, 0x04 };
            emitCcWithPayload(opcode, &le_buf);
        },
        0x2003 => {
            const le_feat: [8]u8 align(16) = @splat(0);
            emitCcWithPayload(opcode, &le_feat);
        },
        0x1009 => emitCcWithPayload(opcode, &c6_bd_addr),
        0x2008 => {
            rsp.adv_len = hci_tx[3];
            if (rsp.adv_len <= 31) {
                @memcpy(rsp.adv_data[0..rsp.adv_len], hci_tx[4 .. 4 + rsp.adv_len]);
            }
            emitCcWithPayload(opcode, &.{});
        },
        0x200A => {
            rsp.adv_enabled = (hci_tx[3] != 0);
            emitCcWithPayload(opcode, &.{});
        },
        else => emitCcWithPayload(opcode, &.{}),
    }
}

fn modelTransfer(
    ctx: ?*anyopaque,
    tx: ?[*]const u8,
    rx: ?[*]u8,
    len: u16,
) callconv(.c) fw_err.Err {
    const model = c6_model.ra8_c6_model();
    model.hci_tx_len = 0;
    model.hci_tx_pkt_type = 0;

    const err = rsp.base_transfer.?(ctx, tx, rx, len);
    if (err != errCode(fw_err.ok)) {
        return err;
    }

    if (model.hci_tx_pkt_type == h4_cmd and model.hci_tx_len >= 3) {
        const opcode: u16 = @as(u16, model.hci_tx[0]) | (@as(u16, model.hci_tx[1]) << 8);
        handleHciCmd(opcode, &model.hci_tx);
    } else if (model.hci_tx_pkt_type == h4_acl and model.hci_tx_len >= 9) {
        rsp.acl_tx_seen = true;
        rsp.acl_tx_len = model.hci_tx_len;
        rsp.acl_tx_att_op = model.hci_tx[8];
    }
    return err;
}

fn pumpOnce(ctx: ?*anyopaque) void {
    _ = ctx;
    std.debug.assert(ble_host.hci_ra8_ble.ble_hci_ra8_ble_dispatch() == errCode(fw_err.ok));
}

fn drainHostEvents() !void {
    const evq = ble_host.runtime.nimble_port_get_dflt_eventq();
    var i: u32 = 0;
    while (i < pump_budget) : (i += 1) {
        try std.testing.expectEqual(errCode(fw_err.ok), ble_host.hci_ra8_ble.ble_hci_ra8_ble_dispatch());
        const ev = ble_host.npl.eventqGet(evq, 0);
        if (ev != null) {
            ble_host.npl.eventRun(ev);
        } else if (ble_host.npl.eventqIsEmpty(evq)) {
            break;
        }
    }
}

fn recordEvt(
    ctx: ?*anyopaque,
    evt: u8,
    st: *const ble_nimble.C6BleNimbleState,
) callconv(.c) void {
    _ = ctx;
    _ = st;
    if (evt_n < max_evts) {
        evt_log[evt_n] = evt;
        evt_n += 1;
    }
}

test "c6_ble_nimble full GAP/GATT lifecycle over ra8_c6_model" {
    mocks.ra8_fake_mmap_reset();
    npl_host.nimble_npl_host_reset();
    ble_nimble.c6_ble_nimble_reset_state();
    evt_log = @splat(0);
    evt_n = 0;

    var transport: fw_c6link.Transport = .{};
    c6_model.ra8_c6_model_reset();
    c6_model.ra8_c6_model_bind(&transport);
    rsp = .{ .base_transfer = transport.transfer };
    transport.transfer = modelTransfer;

    var link: fw_c6link.Link = .{};
    const lcfg = ble_nimble.C6BleNimbleLinkCfg{
        .link = &link,
        .transport = @as(*const ble_nimble.Ra8C6linkTransport, @ptrCast(&transport)).*,
        .arena = &test_arena,
        .arena_bytes = @intCast(test_arena.len),
    };
    try std.testing.expect(ble_nimble.c6_ble_nimble_bind_link(&lcfg));

    const acfg = ble_nimble.C6BleNimbleAppCfg{
        .device_name = "EK-RA8D2",
        .initial_battery_pct = @intCast(ble_nimble.c6_ble_nimble_battery_init),
        .notify_cb = recordEvt,
        .notify_ctx = null,
    };
    try std.testing.expect(ble_nimble.c6_ble_nimble_stack_init(&acfg));

    npl_host.nimble_npl_host_set_pump(pumpOnce, null);
    try drainHostEvents();

    var st: ble_nimble.C6BleNimbleState = .{};
    ble_nimble.c6_ble_nimble_get_state(&st);
    try std.testing.expect(st.synced);
    try std.testing.expect(st.advertising);
    try std.testing.expect(rsp.adv_enabled);
    try std.testing.expectEqual(@as(u32, 1), st.adv_starts);
    try std.testing.expectEqualSlices(u8, &c6_bd_addr, &st.bd_addr);

    // Adv payload carries Flags + Complete Name "EK-RA8D2" + Battery UUID 0x180F (17B).
    try std.testing.expectEqual(@as(u8, 17), rsp.adv_len);
    const expected_name = [10]u8{ 0x09, 0x09, 'E', 'K', '-', 'R', 'A', '8', 'D', '2' };
    const expected_bas = [4]u8{ 0x03, 0x03, 0x0F, 0x18 };
    const adv_slice = rsp.adv_data[0..rsp.adv_len];
    try std.testing.expect(std.mem.indexOf(u8, adv_slice, &expected_name) != null);
    try std.testing.expect(std.mem.indexOf(u8, adv_slice, &expected_bas) != null);

    // Deliver synthetic LE Connection Complete from C6 controller.
    const conn_evt = [22]u8{
        h4_evt,
        evt_le_meta,
        19,
        le_sub_conn_comp,
        0x00,
        @truncate(test_conn_handle),
        @truncate(test_conn_handle >> 8),
        0x01,
        0x00,
        0x8C,
        0x04,
        0x4D,
        0x67,
        0xCF,
        0x2C,
        0x18,
        0x00,
        0x00,
        0x00,
        0xC8,
        0x00,
        0x00,
    };
    c6_model.ra8_c6_model_emit_hci(&conn_evt, conn_evt.len);
    try drainHostEvents();

    ble_nimble.c6_ble_nimble_get_state(&st);
    try std.testing.expect(st.connected);
    try std.testing.expect(!st.advertising);
    try std.testing.expectEqual(test_conn_handle, st.conn_handle);
    try std.testing.expectEqual(@as(u32, 1), st.connect_count);
    try std.testing.expectEqualSlices(u8, &star_hci0_addr, &st.peer_addr);

    // Deliver ATT Exchange MTU Request over ACL -> expect ATT MTU Response back.
    const acl_att_mtu = [12]u8{
        h4_acl,
        0x01,
        0x20,
        0x07,
        0x00,
        0x03,
        0x00,
        0x04,
        0x00,
        0x02,
        0xF7,
        0x00,
    };
    c6_model.ra8_c6_model_emit_hci(&acl_att_mtu, acl_att_mtu.len);
    try drainHostEvents();
    try std.testing.expect(rsp.acl_tx_seen);
    try std.testing.expectEqual(@as(u8, 0x03), rsp.acl_tx_att_op);

    // Deliver Disconnection Complete -> verify reconnect advertising restarts.
    const disconn_evt = [7]u8{
        h4_evt,
        evt_disconn_comp,
        0x04,
        0x00,
        @truncate(test_conn_handle),
        @truncate(test_conn_handle >> 8),
        0x13,
    };
    c6_model.ra8_c6_model_emit_hci(&disconn_evt, disconn_evt.len);
    try drainHostEvents();

    ble_nimble.c6_ble_nimble_get_state(&st);
    try std.testing.expect(!st.connected);
    try std.testing.expect(st.advertising);
    try std.testing.expectEqual(@as(u32, 1), st.disconnect_count);
    try std.testing.expectEqual(@as(u32, 2), st.adv_starts);

    ble_nimble.c6_ble_nimble_reset_state();
    _ = fw_c6link.abi.fw_c6link_close(&link);
}

// MC/DC: verifies null argument guards, mute-link failure, and that teardown
// leaves ra8_ble unbound without restoring loopback.
test "c6_ble_nimble guards and unbound post-reset contract" {
    mocks.ra8_fake_mmap_reset();
    npl_host.nimble_npl_host_reset();
    ble_nimble.c6_ble_nimble_reset_state();

    try std.testing.expect(!ble_nimble.c6_ble_nimble_bind_link(null));
    try std.testing.expect(!ble_nimble.c6_ble_nimble_stack_init(null));

    var transport: fw_c6link.Transport = .{};
    c6_model.ra8_c6_model_reset();
    c6_model.ra8_c6_model_bind(&transport);
    c6_model.ra8_c6_model().*.handshake = false;

    var link: fw_c6link.Link = .{};
    const lcfg = ble_nimble.C6BleNimbleLinkCfg{
        .link = &link,
        .transport = @as(*const ble_nimble.Ra8C6linkTransport, @ptrCast(&transport)).*,
        .arena = &test_arena,
        .arena_bytes = @intCast(test_arena.len),
    };
    try std.testing.expect(!ble_nimble.c6_ble_nimble_bind_link(&lcfg));

    // Unbound state after reset refuses ra8_ble operations cleanly.
    const bcfg = hal.ble.Config{ .use_external_osc = 0, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(errCode(fw_err.ok), hal.abi.ra8_ble_open(&bcfg));
    try std.testing.expectEqual(errCode(fw_err.not_initialized), hal.abi.ra8_ble_dispatch());
    var cap_len: u16 = 99;
    _ = hal.ble.ra8_ble_test_tx_capture(&cap_len);
    try std.testing.expectEqual(@as(u16, 0), cap_len);
    try std.testing.expectEqual(errCode(fw_err.ok), hal.abi.ra8_ble_close());
}

// MC/DC: exercises static NimBLE SRAM allocator alloc/grow/shrink/coalesce/oom bounds.
test "nimble_port_alloc static SRAM coalescing pool" {
    const p1_raw = ble_host.port_alloc.nimble_port_malloc(64) orelse return error.OutOfMemory;
    const p2_raw = ble_host.port_alloc.nimble_port_malloc(64) orelse return error.OutOfMemory;
    const p1: [*]u8 = @ptrCast(p1_raw);
    @memset(p1[0..64], 0xA5);
    ble_host.port_alloc.nimble_port_free(p2_raw);

    const p1_grown_raw = ble_host.port_alloc.nimble_port_realloc(p1_raw, 128) orelse return error.OutOfMemory;
    try std.testing.expectEqual(p1_raw, p1_grown_raw);
    const p1_grown: [*]const u8 = @ptrCast(p1_grown_raw);
    try std.testing.expectEqual(@as(u8, 0xA5), p1_grown[63]);

    try std.testing.expectEqual(@as(?*anyopaque, null), ble_host.port_alloc.nimble_port_malloc(65536));
    ble_host.port_alloc.nimble_port_free(p1_grown_raw);
    try std.testing.expectEqual(@as(?*anyopaque, null), ble_host.port_alloc.nimble_port_realloc(ble_host.port_alloc.nimble_port_malloc(16), 0));
}
