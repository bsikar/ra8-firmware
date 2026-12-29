//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-free BLE HCI bring-up orchestration over ble_hci_c6link.

const c6link = @import("fw_c6link");
const hal = @import("ra8_hal");
const ble = @import("ra8_ble_host");
const ok: u16 = 0;
const not_initialized: u16 = 271;
const protocol_error: u16 = 1030;
const timeout: u16 = 264;
const ra8_c6link_announce_transfers: u16 = 8;

const c6_ble_cmd_poll_ms: u32 = 5;
const c6_ble_cmd_poll_budget: u16 = 200;
const c6_ble_evt_cap_bytes: usize = 64;
const ra8_ble_addr_bytes: usize = 6;

pub const c6_ble_op_reset: u16 = 0x0C03;
pub const c6_ble_op_read_bd_addr: u16 = 0x1009;
pub const c6_ble_op_le_adv_params: u16 = 0x2006;
pub const c6_ble_op_le_adv_data: u16 = 0x2008;
pub const c6_ble_op_le_adv_enable: u16 = 0x200A;
pub const c6_ble_evt_cmd_complete: u8 = 0x0E;
const c6_ble_adv_interval_slot: u16 = 0x00A0;
const c6_ble_cmd_complete_min: usize = 4;
const c6_ble_adv_all_channels: u8 = 0x07;
const c6_ble_status_not_issued: u8 = 0xFF;

pub const Ra8C6linkFwVersion = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    chip_id: u32 = 0,
    target: [16]u8 = @splat(0),
    target_len: u8 = 0,
};

pub const Ra8C6linkTransport = extern struct {
    transfer: ?*const fn (?*anyopaque, [*]const u8, [*]u8, u16) callconv(.c) u16 = null,
    handshake_active: ?*const fn (?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

const Ra8C6linkCfg = extern struct {
    transport: Ra8C6linkTransport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    event_cb: ?*const anyopaque = null,
    rx_cb: ?*const anyopaque = null,
    cb_ctx: ?*anyopaque = null,
};

const Ra8BleConfig = extern struct {
    use_external_osc: u8 = 0,
    deep_sleep_enable: u8 = 0,
};

pub const C6BleResult = extern struct {
    link_opened: bool = false,
    ready_ok: bool = false,
    ble_opened: bool = false,
    hci_bound: bool = false,
    reset_ok: bool = false,
    bd_addr_ok: bool = false,
    adv_params_ok: bool = false,
    adv_data_ok: bool = false,
    adv_enable_ok: bool = false,
    passed: bool = false,
    fw: Ra8C6linkFwVersion = .{},
    bd_addr: [ra8_ble_addr_bytes]u8 = @splat(0),
    open_err: u16 = 0,
    ready_err: u16 = 0,
    cmd_err: u16 = 0,
    hci_status: u8 = 0,
    events_seen: u32 = 0,
};

pub const C6BleRunCfg = extern struct {
    link: ?*anyopaque = null,
    transport: Ra8C6linkTransport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    wait_ms: ?*const fn (?*anyopaque, u32) callconv(.c) void = null,
    wait_ctx: ?*anyopaque = null,
    poll_budget: u16 = 0,
};

const C6BleEvtWait = struct {
    expected_opcode: u16 = 0,
    done: bool = false,
    status: u8 = 0,
    events_seen: u32 = 0,
    ret_len: u8 = 0,
    ret_params: [c6_ble_evt_cap_bytes]u8 = @splat(0),
};

fn fw_c6link_open(link: *anyopaque, cfg: *const Ra8C6linkCfg) u16 {
    return c6link.abi.fw_c6link_open(link, cfg);
}
fn fw_c6link_await_ready(link: *anyopaque, max_transfers: u16, out_fw: *Ra8C6linkFwVersion) u16 {
    return c6link.abi.fw_c6link_await_ready(link, max_transfers, out_fw);
}
fn fw_c6link_close(link: *anyopaque) u16 {
    return c6link.abi.fw_c6link_close(link);
}
fn ra8_ble_open(cfg: *const Ra8BleConfig) u16 {
    return hal.abi.ra8_ble_open(cfg);
}
fn ra8_ble_close() u16 {
    return hal.abi.ra8_ble_close();
}
fn ra8_ble_attach_event_handler(cb: ?*const fn (?*anyopaque, u8, ?[*]const u8, u8) callconv(.c) void, ctx: ?*anyopaque) u16 {
    return hal.abi.ra8_ble_attach_event_handler(@ptrCast(cb), ctx);
}
fn ra8_ble_dispatch() u16 {
    return hal.abi.ra8_ble_dispatch();
}
fn ra8_ble_hci_send_command(opcode: u16, params: ?[*]const u8, params_len: u8) u16 {
    return hal.abi.ra8_ble_hci_send_command(opcode, @ptrCast(params), params_len);
}
fn ra8_ble_set_advertising_data(data: [*]const u8, len: u8) u16 {
    return hal.abi.ra8_ble_set_advertising_data(@ptrCast(data), len);
}
fn ra8_ble_set_advertising_enable(enable: u8) u16 {
    return hal.abi.ra8_ble_set_advertising_enable(enable);
}
const ble_hci_c6link_init = ble.hci_c6link.ble_hci_c6link_init;
const ble_hci_c6link_deinit = ble.hci_c6link.ble_hci_c6link_deinit;

fn onHciEvent(ctx: ?*anyopaque, evt_code: u8, params: ?[*]const u8, params_len: u8) callconv(.c) void {
    const wait: *C6BleEvtWait = @ptrCast(@alignCast(ctx orelse return));
    wait.events_seen +%= 1;
    const p = params orelse return;
    if (evt_code != c6_ble_evt_cmd_complete or params_len < c6_ble_cmd_complete_min) return;
    const opcode: u16 = @as(u16, p[1]) | (@as(u16, p[2]) << 8);
    if (opcode != wait.expected_opcode) return;
    wait.status = p[3];
    const trail: usize = params_len - c6_ble_cmd_complete_min;
    const copy_len: usize = @min(trail, c6_ble_evt_cap_bytes);
    wait.ret_len = @intCast(copy_len);
    if (copy_len > 0) {
        @memcpy(wait.ret_params[0..copy_len], p[c6_ble_cmd_complete_min..][0..copy_len]);
    }
    wait.done = true;
}

fn awaitCmd(cfg: *const C6BleRunCfg, wait: *C6BleEvtWait, opcode: u16, send_err: u16, out: *C6BleResult) bool {
    if (send_err != ok) {
        out.cmd_err = send_err;
        return false;
    }
    wait.expected_opcode = opcode;
    wait.done = false;
    wait.status = c6_ble_status_not_issued;
    wait.ret_len = 0;

    const budget: u16 = if (cfg.poll_budget > 0) cfg.poll_budget else c6_ble_cmd_poll_budget;
    for (0..budget) |_| {
        const poll_err = ra8_ble_dispatch();
        if (poll_err != ok) {
            out.cmd_err = poll_err;
            return false;
        }
        if (wait.done) {
            out.hci_status = wait.status;
            if (wait.status != 0x00) {
                out.cmd_err = protocol_error;
                return false;
            }
            out.cmd_err = ok;
            return true;
        }
        if (cfg.wait_ms) |wait_fn| {
            wait_fn(cfg.wait_ctx, c6_ble_cmd_poll_ms);
        }
    }
    out.cmd_err = timeout;
    return false;
}

fn setupLinkAndBle(cfg: *const C6BleRunCfg, link: *anyopaque, wait: *C6BleEvtWait, out: *C6BleResult) bool {
    const lcfg = Ra8C6linkCfg{
        .transport = cfg.transport,
        .arena = cfg.arena,
        .arena_bytes = cfg.arena_bytes,
    };
    out.open_err = fw_c6link_open(link, &lcfg);
    if (out.open_err != ok) return false;
    out.link_opened = true;

    out.ready_err = fw_c6link_await_ready(link, ra8_c6link_announce_transfers, &out.fw);
    if (out.ready_err != ok) return false;
    out.ready_ok = true;

    const bcfg = Ra8BleConfig{};
    out.cmd_err = ra8_ble_open(&bcfg);
    if (out.cmd_err != ok) return false;
    out.ble_opened = true;

    out.cmd_err = ra8_ble_attach_event_handler(onHciEvent, wait);
    if (out.cmd_err != ok) return false;

    out.cmd_err = ble_hci_c6link_init(link);
    if (out.cmd_err != ok) return false;
    out.hci_bound = true;
    return true;
}

fn runAdvSequence(cfg: *const C6BleRunCfg, wait: *C6BleEvtWait, out: *C6BleResult) bool {
    const int_lo: u8 = @truncate(c6_ble_adv_interval_slot);
    const int_hi: u8 = @truncate(c6_ble_adv_interval_slot >> 8);
    const adv_params = [_]u8{
        int_lo, int_hi,                  int_lo, int_hi,
        0,      0,                       0,      0,
        0,      0,                       0,      0,
        0,      c6_ble_adv_all_channels, 0,
    };
    const err = ra8_ble_hci_send_command(c6_ble_op_le_adv_params, &adv_params, adv_params.len);
    if (!awaitCmd(cfg, wait, c6_ble_op_le_adv_params, err, out)) return false;
    out.adv_params_ok = true;

    const adv_data = [_]u8{ 0x02, 0x01, 0x06, 0x07, 0x09, 'R', 'A', '8', '-', 'C', '6' };
    const d_err = ra8_ble_set_advertising_data(&adv_data, adv_data.len);
    if (!awaitCmd(cfg, wait, c6_ble_op_le_adv_data, d_err, out)) return false;
    out.adv_data_ok = true;

    const e_err = ra8_ble_set_advertising_enable(1);
    if (!awaitCmd(cfg, wait, c6_ble_op_le_adv_enable, e_err, out)) return false;
    out.adv_enable_ok = true;
    return true;
}

pub fn c6_ble_hci_run(cfg_opt: ?*const C6BleRunCfg, out_opt: ?*C6BleResult) bool {
    const out = out_opt orelse return false;
    out.* = .{};
    out.open_err = not_initialized;
    out.ready_err = not_initialized;
    out.cmd_err = not_initialized;
    out.hci_status = c6_ble_status_not_issued;

    const cfg = cfg_opt orelse return false;
    const link = cfg.link orelse return false;
    if (cfg.arena == null) return false;

    var wait = C6BleEvtWait{};
    defer {
        out.events_seen = wait.events_seen;
        if (out.adv_enable_ok) _ = ra8_ble_set_advertising_enable(0);
        if (out.hci_bound) _ = ble_hci_c6link_deinit();
        if (out.ble_opened) {
            _ = ra8_ble_attach_event_handler(null, null);
            _ = ra8_ble_close();
        }
        if (out.link_opened) _ = fw_c6link_close(link);
    }

    if (!setupLinkAndBle(cfg, link, &wait, out)) return false;

    const rst_err = ra8_ble_hci_send_command(c6_ble_op_reset, null, 0);
    if (!awaitCmd(cfg, &wait, c6_ble_op_reset, rst_err, out)) return false;
    out.reset_ok = true;

    const addr_err = ra8_ble_hci_send_command(c6_ble_op_read_bd_addr, null, 0);
    if (!awaitCmd(cfg, &wait, c6_ble_op_read_bd_addr, addr_err, out) or wait.ret_len < ra8_ble_addr_bytes) {
        if (out.cmd_err == ok) out.cmd_err = protocol_error;
        return false;
    }
    @memcpy(&out.bd_addr, wait.ret_params[0..ra8_ble_addr_bytes]);
    out.bd_addr_ok = true;

    if (runAdvSequence(cfg, &wait, out)) {
        out.passed = true;
    }
    return out.passed;
}
