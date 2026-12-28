//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Binds ra8_ble's HCI ring onto fw_c6link's ESP32-C6 SPI HCI stream.

const builtin = @import("builtin");
const fw_core = @import("fw_core");
const fw_c6link = @import("fw_c6link");
const ra8_c6proto = @import("ra8_c6proto");

pub const k_ra8_ok: u16 = fw_core.err.k_ra8_ok;
pub const k_ra8_err_not_initialized: u16 = fw_core.err.k_ra8_err_not_initialized;
pub const k_ra8_err_hw_timeout: u16 = fw_core.err.k_ra8_err_hw_timeout;
pub const k_ra8_err_null_ptr: u16 = fw_core.err.k_ra8_err_null_ptr;
pub const poll_budget: u16 = 8;

pub const C6LinkStats = fw_c6link.Stats;
pub const HciRxFn = *const fn (?*anyopaque, ?[*]const u8, u16) callconv(.c) void;

pub const BleTransport = extern struct {
    send: *const fn (ctx: ?*anyopaque, h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16,
    poll: *const fn (ctx: ?*anyopaque) callconv(.c) u16,
    ctx: ?*anyopaque,
};

extern fn ra8_ble_rx_push(h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16;
extern fn ra8_ble_bind_transport(transport: *const BleTransport) callconv(.c) u16;
extern fn ra8_ble_unbind_transport() callconv(.c) u16;
extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;

pub const LinkOps = struct {
    is_open: *const fn (*const anyopaque) callconv(.c) bool = defaultIsOpen,
    bt_start: *const fn (*anyopaque) callconv(.c) u16 = defaultBtStart,
    bt_stop: *const fn (*anyopaque) callconv(.c) u16 = defaultBtStop,
    set_hci_rx: *const fn (*anyopaque, ?HciRxFn, ?*anyopaque) callconv(.c) u16 = defaultSetHciRx,
    hci_send: *const fn (*anyopaque, ?[*]const u8, u16) callconv(.c) u16 = defaultHciSend,
    poll: *const fn (*anyopaque, u16, ?*C6LinkStats) callconv(.c) u16 = defaultPoll,
};

pub const HalOps = struct {
    rx_push: *const fn (?[*]const u8, u16) callconv(.c) u16 = defaultRxPush,
    bind_transport: *const fn (*const BleTransport) callconv(.c) u16 = defaultBindTransport,
    unbind_transport: *const fn () callconv(.c) u16 = defaultUnbindTransport,
    log_error_val: *const fn ([*:0]const u8, [*:0]const u8, u32) callconv(.c) void = defaultLogErrorVal,
};

fn defaultIsOpen(link: *const anyopaque) callconv(.c) bool {
    return fw_c6link.abi.fw_c6link_is_open(@ptrCast(@alignCast(link)));
}

fn defaultBtStart(link: *anyopaque) callconv(.c) u16 {
    return fw_c6link.abi.fw_c6link_bt_start(@ptrCast(@alignCast(link)));
}

fn defaultBtStop(link: *anyopaque) callconv(.c) u16 {
    return fw_c6link.abi.fw_c6link_bt_stop(@ptrCast(@alignCast(link)));
}

fn defaultSetHciRx(link: *anyopaque, cb: ?HciRxFn, ctx: ?*anyopaque) callconv(.c) u16 {
    return fw_c6link.abi.fw_c6link_set_hci_rx(@ptrCast(@alignCast(link)), cb, ctx);
}

fn defaultHciSend(link: *anyopaque, h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16 {
    return fw_c6link.abi.fw_c6link_hci_send(@ptrCast(@alignCast(link)), h4_pkt, len);
}

fn defaultPoll(link: *anyopaque, max_transactions: u16, stats: ?*C6LinkStats) callconv(.c) u16 {
    return fw_c6link.abi.fw_c6link_poll(@ptrCast(@alignCast(link)), max_transactions, stats);
}

const ble_opts = @import("ble_host_options");

fn defaultRxPush(h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16 {
    if (comptime !ble_opts.link_hal_externs) return k_ra8_ok;
    return ra8_ble_rx_push(h4_pkt, len);
}

fn defaultBindTransport(transport: *const BleTransport) callconv(.c) u16 {
    if (comptime !ble_opts.link_hal_externs) return k_ra8_ok;
    return ra8_ble_bind_transport(transport);
}

fn defaultUnbindTransport() callconv(.c) u16 {
    if (comptime !ble_opts.link_hal_externs) return k_ra8_ok;
    return ra8_ble_unbind_transport();
}

fn defaultLogErrorVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void {
    if (comptime !ble_opts.link_hal_externs) return;
    ra8_log_emit_error_val(tag, message, value);
}

var link_ops: LinkOps = .{};
var hal_ops: HalOps = .{};

pub fn setLinkOps(ops: LinkOps) void {
    link_ops = ops;
}

pub fn resetLinkOps() void {
    link_ops = .{};
}

pub fn setHalOps(ops: HalOps) void {
    hal_ops = ops;
}

pub fn resetHalOps() void {
    hal_ops = .{};
}

var bound_c6link: ?*anyopaque = null;

fn internalC6linkHciRx(_: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void {
    if (frame == null or len == 0) return;
    const err = hal_ops.rx_push(frame, len);
    if (err != k_ra8_ok) {
        hal_ops.log_error_val("BLE", "c6link RX push failed", err);
    }
}

fn internalC6linkHciSend(ctx: ?*anyopaque, h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16 {
    const link = ctx orelse return k_ra8_err_null_ptr;
    const pkt = h4_pkt orelse return k_ra8_err_null_ptr;
    return link_ops.hci_send(link, pkt, len);
}

fn internalC6linkHciPoll(ctx: ?*anyopaque) callconv(.c) u16 {
    const link = ctx orelse return k_ra8_err_null_ptr;
    if (builtin.os.tag == .freestanding) {
        if (!ra8_c6proto.esp_port.port.ra8_esp_hosted_port_rx_pending()) return k_ra8_ok;
    }
    var stats = C6LinkStats{};
    const err = link_ops.poll(link, poll_budget, &stats);
    return if (err == k_ra8_err_hw_timeout) k_ra8_ok else err;
}

pub fn ble_hci_c6link_init(link_opt: ?*anyopaque) u16 {
    const link = link_opt orelse return k_ra8_err_null_ptr;
    if (!link_ops.is_open(link)) return k_ra8_err_not_initialized;
    if (bound_c6link) |prev| {
        if (prev != link and link_ops.is_open(prev)) {
            _ = link_ops.set_hci_rx(prev, null, null);
            _ = link_ops.bt_stop(prev);
        }
    }
    const bt_err = link_ops.bt_start(link);
    if (bt_err != k_ra8_ok) return bt_err;
    const rx_err = link_ops.set_hci_rx(link, internalC6linkHciRx, link);
    if (rx_err != k_ra8_ok) {
        _ = link_ops.bt_stop(link);
        return rx_err;
    }
    const transport = BleTransport{
        .send = internalC6linkHciSend,
        .poll = internalC6linkHciPoll,
        .ctx = link,
    };
    const bind_err = hal_ops.bind_transport(&transport);
    if (bind_err != k_ra8_ok) {
        _ = link_ops.set_hci_rx(link, null, null);
        _ = link_ops.bt_stop(link);
        return bind_err;
    }
    bound_c6link = link;
    return k_ra8_ok;
}

pub fn ble_hci_c6link_deinit() u16 {
    const unbind_err = hal_ops.unbind_transport();
    if (bound_c6link) |link| {
        if (link_ops.is_open(link)) {
            _ = link_ops.set_hci_rx(link, null, null);
            _ = link_ops.bt_stop(link);
        }
    }
    bound_c6link = null;
    return unbind_err;
}

pub fn ble_hci_c6link_is_bound() bool {
    return bound_c6link != null;
}
