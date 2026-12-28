// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host integration tests for `examples/ek_ra8d2/c6_ble_hci`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_c6link = @import("fw_c6link");
const ble_host = @import("ra8_ble_host");
const c6_model = @import("ra8_c6_model");
const fw_err = fw_core.err;
const ble_hci = @import("c6_ble_core");

const test_arena_bytes: usize = 4096;
const test_poll_budget: u16 = 16;
const test_max_seen_opcodes: usize = 12;
const test_hci_evt_hdr: usize = 4;
const test_hci_cc_base: u8 = 4;
const test_hci_cc_bd_addr: u8 = 10;
const test_hci_cmd_disallowed: u8 = 0x0C;
const test_h4_pkt_cmd: u8 = 0x01;
const test_h4_pkt_evt: u8 = 0x04;

const TransferFn = ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u16) callconv(.c) fw_err.Err;

const TestHciScript = struct {
    base_transfer: TransferFn = null,
    reply_enabled: bool = false,
    fail_opcode: u16 = 0,
    fail_status: u8 = 0,
    drop_opcode: u16 = 0,
    seen_opcodes: [test_max_seen_opcodes]u16 = @splat(0),
    seen_enables: [test_max_seen_opcodes]u8 = @splat(0),
    seen_n: u8 = 0,
    wait_calls: u32 = 0,
};

var script: TestHciScript = .{};
var test_arena: [test_arena_bytes]u8 align(16) = @splat(0);
const expected_bd_addr = [6]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 };

fn errCode(val: anytype) fw_err.Err {
    return @intCast(val);
}

fn emitCmdComplete(opcode: u16) void {
    var evt: [test_hci_evt_hdr + test_hci_cc_bd_addr]u8 align(16) = @splat(0);
    const status: u8 = if (opcode == script.fail_opcode) script.fail_status else 0x00;
    const is_read_bd_addr = opcode == @as(u16, @intCast(ble_hci.c6_ble_op_read_bd_addr));
    const param_len: u8 = if (is_read_bd_addr) test_hci_cc_bd_addr else test_hci_cc_base;

    evt[0] = test_h4_pkt_evt;
    evt[1] = @intCast(ble_hci.c6_ble_evt_cmd_complete);
    evt[2] = param_len;
    evt[3] = 0x01;
    evt[4] = @truncate(opcode);
    evt[5] = @truncate(opcode >> 8);
    evt[6] = status;
    if (is_read_bd_addr) {
        @memcpy(evt[7..13], &expected_bd_addr);
    }
    c6_model.ra8_c6_model_emit_hci(&evt, 3 + @as(u16, param_len));
}

fn interceptTransfer(
    ctx: ?*anyopaque,
    tx: ?[*]const u8,
    rx: ?[*]u8,
    len: u16,
) callconv(.c) fw_err.Err {
    const model = c6_model.ra8_c6_model();
    model.hci_tx_len = 0;

    const err = script.base_transfer.?(ctx, tx, rx, len);
    if (err != errCode(fw_err.ok) or
        model.hci_tx_pkt_type != test_h4_pkt_cmd or
        model.hci_tx_len < 3)
    {
        return err;
    }

    const opcode: u16 = @as(u16, model.hci_tx[0]) | (@as(u16, model.hci_tx[1]) << 8);
    if (script.seen_n < test_max_seen_opcodes) {
        script.seen_opcodes[script.seen_n] = opcode;
        script.seen_enables[script.seen_n] =
            if (opcode == @as(u16, @intCast(ble_hci.c6_ble_op_le_adv_enable))) model.hci_tx[3] else 0;
        script.seen_n += 1;
    }

    if (script.reply_enabled and opcode != script.drop_opcode) {
        emitCmdComplete(opcode);
    }
    return err;
}

fn waitCb(ctx: ?*anyopaque, ms: u32) callconv(.c) void {
    _ = ctx;
    _ = ms;
    script.wait_calls += 1;
}

fn makeCfg(link: *fw_c6link.Link) ble_hci.C6BleRunCfg {
    var transport: fw_c6link.Transport = .{};
    c6_model.ra8_c6_model_reset();
    c6_model.ra8_c6_model_bind(&transport);

    script = .{
        .base_transfer = transport.transfer,
        .reply_enabled = true,
    };
    transport.transfer = interceptTransfer;

    return .{
        .link = link,
        .transport = @as(*const ble_hci.Ra8C6linkTransport, @ptrCast(&transport)).*,
        .arena = &test_arena,
        .arena_bytes = @intCast(test_arena.len),
        .wait_ms = waitCb,
        .wait_ctx = null,
        .poll_budget = test_poll_budget,
    };
}

test "c6_ble_hci happy path sends HCI sequence and enables adv" {
    var link: fw_c6link.Link = .{};
    const cfg = makeCfg(&link);
    var res: ble_hci.C6BleResult = .{};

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
    try std.testing.expectEqual(errCode(fw_err.ok), res.open_err);
    try std.testing.expectEqual(errCode(fw_err.ok), res.ready_err);
    try std.testing.expectEqual(errCode(fw_err.ok), res.cmd_err);
    try std.testing.expectEqual(@as(u8, 0x00), res.hci_status);
    try std.testing.expectEqual(@as(u32, 5), res.events_seen);
    try std.testing.expectEqual(@as(u32, @intCast(c6_model.c6m_fw_major)), res.fw.major);
    try std.testing.expectEqualSlices(u8, &expected_bd_addr, &res.bd_addr);
    try std.testing.expectEqual(@as(u8, 6), script.seen_n);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.c6_ble_op_reset)), script.seen_opcodes[0]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.c6_ble_op_read_bd_addr)), script.seen_opcodes[1]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.c6_ble_op_le_adv_params)), script.seen_opcodes[2]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.c6_ble_op_le_adv_data)), script.seen_opcodes[3]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.c6_ble_op_le_adv_enable)), script.seen_opcodes[4]);
    try std.testing.expectEqual(@as(u8, 1), script.seen_enables[4]);
    try std.testing.expectEqual(@as(u16, @intCast(ble_hci.c6_ble_op_le_adv_enable)), script.seen_opcodes[5]);
    try std.testing.expectEqual(@as(u8, 0), script.seen_enables[5]);
    try std.testing.expect(!ble_host.hci_c6link.ble_hci_c6link_is_bound());
}

test "c6_ble_hci stops cleanly on non-zero HCI Command Complete status" {
    var link: fw_c6link.Link = .{};
    const cfg = makeCfg(&link);
    var res: ble_hci.C6BleResult = .{};

    script.fail_opcode = @intCast(ble_hci.c6_ble_op_le_adv_data);
    script.fail_status = test_hci_cmd_disallowed;

    try std.testing.expect(!ble_hci.c6_ble_hci_run(&cfg, &res));
    try std.testing.expect(res.reset_ok);
    try std.testing.expect(res.bd_addr_ok);
    try std.testing.expect(res.adv_params_ok);
    try std.testing.expect(!res.adv_data_ok);
    try std.testing.expect(!res.adv_enable_ok);
    try std.testing.expect(!res.passed);
    try std.testing.expectEqual(test_hci_cmd_disallowed, res.hci_status);
    try std.testing.expectEqual(errCode(fw_err.protocol_error), res.cmd_err);
    try std.testing.expect(!ble_host.hci_c6link.ble_hci_c6link_is_bound());
}

test "c6_ble_hci reports timeout when HCI Command Complete never arrives" {
    var link: fw_c6link.Link = .{};
    const cfg = makeCfg(&link);
    var res: ble_hci.C6BleResult = .{};

    script.drop_opcode = @intCast(ble_hci.c6_ble_op_reset);

    try std.testing.expect(!ble_hci.c6_ble_hci_run(&cfg, &res));
    try std.testing.expect(res.hci_bound);
    try std.testing.expect(!res.reset_ok);
    try std.testing.expect(!res.passed);
    try std.testing.expectEqual(errCode(fw_err.timeout), res.cmd_err);
    try std.testing.expect(script.wait_calls >= test_poll_budget);
    try std.testing.expect(!ble_host.hci_c6link.ble_hci_c6link_is_bound());
}

test "c6_ble_hci rejects null arguments and mute link" {
    try std.testing.expect(!ble_hci.c6_ble_hci_run(null, null));

    var res: ble_hci.C6BleResult = .{};
    try std.testing.expect(!ble_hci.c6_ble_hci_run(null, &res));
    try std.testing.expectEqual(errCode(fw_err.not_initialized), res.open_err);

    var link: fw_c6link.Link = .{};
    var bad_cfg = makeCfg(&link);
    bad_cfg.arena = null;
    try std.testing.expect(!ble_hci.c6_ble_hci_run(&bad_cfg, &res));

    const mute_cfg = makeCfg(&link);
    c6_model.ra8_c6_model().*.mute = true;
    try std.testing.expect(!ble_hci.c6_ble_hci_run(&mute_cfg, &res));
    try std.testing.expect(res.link_opened);
    try std.testing.expect(!res.ready_ok);
    try std.testing.expect(!res.ble_opened);
}
