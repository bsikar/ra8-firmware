// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host integration tests for `examples/ek_ra8d2/hw_validated/c6/c6_ble_hci`.

const std = @import("std");
const c = @import("wireless_test_compat");
const c6m = @import("c6_model_api").forC(c);
const ble_hci = @import("c6_ble_core");

const k_test_arena_bytes: usize = 4096;
const k_test_poll_budget: u16 = 16;
const k_test_max_seen_opcodes: usize = 12;
const k_test_hci_evt_hdr: usize = 4;
const k_test_hci_cc_base: u8 = 4;
const k_test_hci_cc_bd_addr: u8 = 10;
const k_test_hci_cmd_disallowed: u8 = 0x0C;
const k_test_h4_pkt_cmd: u8 = 0x01;
const k_test_h4_pkt_evt: u8 = 0x04;

const TransferFn = ?*const fn (?*anyopaque, [*c]const u8, [*c]u8, u16) callconv(.c) c.ra8_err_t;

const TestHciScript = struct {
    base_transfer: TransferFn = null,
    reply_enabled: bool = false,
    fail_opcode: u16 = 0,
    fail_status: u8 = 0,
    drop_opcode: u16 = 0,
    seen_opcodes: [k_test_max_seen_opcodes]u16 = @splat(0),
    seen_enables: [k_test_max_seen_opcodes]u8 = @splat(0),
    seen_n: u8 = 0,
    wait_calls: u32 = 0,
};

var s_script: TestHciScript = .{};
var s_arena: [k_test_arena_bytes]u8 align(16) = @splat(0);
const k_expected_bd_addr = [6]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 };

fn errCode(val: anytype) c.ra8_err_t {
    return @intCast(val);
}

fn emitCmdComplete(opcode: u16) void {
    var evt: [k_test_hci_evt_hdr + k_test_hci_cc_bd_addr]u8 align(16) = @splat(0);
    const status: u8 = if (opcode == s_script.fail_opcode) s_script.fail_status else 0x00;
    const is_read_bd_addr = opcode == @as(u16, @intCast(ble_hci.k_c6_ble_op_read_bd_addr));
    const param_len: u8 = if (is_read_bd_addr) k_test_hci_cc_bd_addr else k_test_hci_cc_base;

    evt[0] = k_test_h4_pkt_evt;
    evt[1] = @intCast(ble_hci.k_c6_ble_evt_cmd_complete);
    evt[2] = param_len;
    evt[3] = 0x01;
    evt[4] = @truncate(opcode);
    evt[5] = @truncate(opcode >> 8);
    evt[6] = status;
    if (is_read_bd_addr) {
        @memcpy(evt[7..13], &k_expected_bd_addr);
    }
    c6m.ra8_c6_model_emit_hci(&evt, 3 + @as(u16, param_len));
}

fn interceptTransfer(
    ctx: ?*anyopaque,
    tx: [*c]const u8,
    rx: [*c]u8,
    len: u16,
) callconv(.c) c.ra8_err_t {
    const model = &c6m.ra8_c6_model()[0];
    model.hci_tx_len = 0;

    const err = s_script.base_transfer.?(ctx, tx, rx, len);
    if (err != errCode(c.k_ra8_ok) or
        model.hci_tx_pkt_type != k_test_h4_pkt_cmd or
        model.hci_tx_len < 3)
    {
        return err;
    }

    const opcode: u16 = @as(u16, model.hci_tx[0]) | (@as(u16, model.hci_tx[1]) << 8);
    if (s_script.seen_n < k_test_max_seen_opcodes) {
        s_script.seen_opcodes[s_script.seen_n] = opcode;
        s_script.seen_enables[s_script.seen_n] =
            if (opcode == @as(u16, @intCast(ble_hci.k_c6_ble_op_le_adv_enable))) model.hci_tx[3] else 0;
        s_script.seen_n += 1;
    }

    if (s_script.reply_enabled and opcode != s_script.drop_opcode) {
        emitCmdComplete(opcode);
    }
    return err;
}

fn waitCb(ctx: ?*anyopaque, ms: u32) callconv(.c) void {
    _ = ctx;
    _ = ms;
    s_script.wait_calls += 1;
}

fn makeCfg(link: *c.fw_c6link_t) ble_hci.c6_ble_run_cfg_t {
    var transport = std.mem.zeroes(c.fw_c6link_transport_t);
    c6m.ra8_c6_model_reset();
    c6m.ra8_c6_model_bind(&transport);

    s_script = .{
        .base_transfer = transport.transfer,
        .reply_enabled = true,
    };
    transport.transfer = interceptTransfer;

    return .{
        .link = link,
        .transport = @as(*const ble_hci.Ra8C6linkTransport, @ptrCast(&transport)).*,
        .arena = &s_arena,
        .arena_bytes = @intCast(s_arena.len),
        .wait_ms = waitCb,
        .wait_ctx = null,
        .poll_budget = k_test_poll_budget,
    };
}

test "c6_ble_hci happy path sends HCI sequence and enables adv" {
    var link = std.mem.zeroes(c.fw_c6link_t);
    const cfg = makeCfg(&link);
    var res = std.mem.zeroes(ble_hci.c6_ble_result_t);

    try std.testing.expect(ble_hci.c6_ble_hci_run(&cfg, &res));
    try std.testing.expect(res.link_opened);
    try std.testing.expect(res.ready_ok);
    try std.testing.expect(res.ble_opened);
    try std.testing.expect(res.hci_bound);
    try std.testing.expect(res.reset_ok);
    try std.testing.expect(res.bd_addr_ok);
    try std.testing.expect(res.adv_params_ok);
    try std.testing.expect(res.adv_data_ok);
    try std.testing.expect(res.adv_enable_ok);
    try std.testing.expect(res.passed);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), res.open_err);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), res.ready_err);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), res.cmd_err);
    try std.testing.expectEqual(@as(u8, 0x00), res.hci_status);
    try std.testing.expectEqual(@as(u32, 5), res.events_seen);
    try std.testing.expectEqual(@as(u32, @intCast(c6m.k_c6m_fw_major)), res.fw.major);
    try std.testing.expectEqualSlices(u8, &k_expected_bd_addr, &res.bd_addr);
    try std.testing.expectEqual(@as(u8, 6), s_script.seen_n);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.k_c6_ble_op_reset)), s_script.seen_opcodes[0]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.k_c6_ble_op_read_bd_addr)), s_script.seen_opcodes[1]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.k_c6_ble_op_le_adv_params)), s_script.seen_opcodes[2]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.k_c6_ble_op_le_adv_data)), s_script.seen_opcodes[3]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.k_c6_ble_op_le_adv_enable)), s_script.seen_opcodes[4]);
    try std.testing.expectEqual(@as(u8, 1), s_script.seen_enables[4]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.k_c6_ble_op_le_adv_enable)), s_script.seen_opcodes[5]);
    try std.testing.expectEqual(@as(u8, 0), s_script.seen_enables[5]);
    try std.testing.expect(!c.ble_hci_c6link_is_bound());
}

test "c6_ble_hci stops cleanly on non-zero HCI Command Complete status" {
    var link = std.mem.zeroes(c.fw_c6link_t);
    const cfg = makeCfg(&link);
    var res = std.mem.zeroes(ble_hci.c6_ble_result_t);

    s_script.fail_opcode = @intCast(ble_hci.k_c6_ble_op_le_adv_data);
    s_script.fail_status = k_test_hci_cmd_disallowed;

    try std.testing.expect(!ble_hci.c6_ble_hci_run(&cfg, &res));
    try std.testing.expect(res.reset_ok);
    try std.testing.expect(res.bd_addr_ok);
    try std.testing.expect(res.adv_params_ok);
    try std.testing.expect(!res.adv_data_ok);
    try std.testing.expect(!res.adv_enable_ok);
    try std.testing.expect(!res.passed);
    try std.testing.expectEqual(k_test_hci_cmd_disallowed, res.hci_status);
    try std.testing.expectEqual(errCode(c.k_ra8_err_protocol_error), res.cmd_err);
    try std.testing.expect(!c.ble_hci_c6link_is_bound());
}

test "c6_ble_hci reports timeout when HCI Command Complete never arrives" {
    var link = std.mem.zeroes(c.fw_c6link_t);
    const cfg = makeCfg(&link);
    var res = std.mem.zeroes(ble_hci.c6_ble_result_t);

    s_script.drop_opcode = @intCast(ble_hci.k_c6_ble_op_reset);

    try std.testing.expect(!ble_hci.c6_ble_hci_run(&cfg, &res));
    try std.testing.expect(res.hci_bound);
    try std.testing.expect(!res.reset_ok);
    try std.testing.expect(!res.passed);
    try std.testing.expectEqual(errCode(c.k_ra8_err_timeout), res.cmd_err);
    try std.testing.expect(s_script.wait_calls >= k_test_poll_budget);
    try std.testing.expect(!c.ble_hci_c6link_is_bound());
}

test "c6_ble_hci rejects null arguments and mute link" {
    try std.testing.expect(!ble_hci.c6_ble_hci_run(null, null));

    var res = std.mem.zeroes(ble_hci.c6_ble_result_t);
    try std.testing.expect(!ble_hci.c6_ble_hci_run(null, &res));
    try std.testing.expectEqual(errCode(c.k_ra8_err_not_initialized), res.open_err);

    var link = std.mem.zeroes(c.fw_c6link_t);
    var bad_cfg = makeCfg(&link);
    bad_cfg.arena = null;
    try std.testing.expect(!ble_hci.c6_ble_hci_run(&bad_cfg, &res));

    const mute_cfg = makeCfg(&link);
    c6m.ra8_c6_model().*.mute = true;
    try std.testing.expect(!ble_hci.c6_ble_hci_run(&mute_cfg, &res));
    try std.testing.expect(res.link_opened);
    try std.testing.expect(!res.ready_ok);
    try std.testing.expect(!res.ble_opened);
}
