//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Binds ra8_ble's HCI ring onto ra8_c6link's ESP32-C6 SPI HCI stream.

const builtin = @import("builtin");

pub const k_ra8_ok: u16 = 0;
pub const k_ra8_err_not_initialized: u16 = 0x10F;
pub const k_ra8_err_hw_timeout: u16 = 0x203;
pub const k_ra8_err_null_ptr: u16 = 0x504;
pub const k_poll_budget: u16 = 8;

pub const C6LinkStats = extern struct {
    transfers: u16 = 0,
    data: u16 = 0,
    idle: u16 = 0,
    bad_checksum: u16 = 0,
    malformed: u16 = 0,
    rpc_in: u16 = 0,
    events: u16 = 0,
    eth_in: u16 = 0,
    undecodable: u16 = 0,
    unrouted: u16 = 0,
    hs_timeouts: u16 = 0,
};

comptime {
    if (@sizeOf(C6LinkStats) != 22) @compileError("ra8_c6link_stats_t size mismatch");
}

pub const BleTransport = extern struct {
    send: *const fn (ctx: ?*anyopaque, h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16,
    poll: *const fn (ctx: ?*anyopaque) callconv(.c) u16,
    ctx: ?*anyopaque,
};

pub const HciRxFn = *const fn (ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void;

extern fn ra8_ble_rx_push(h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16;
extern fn ra8_ble_bind_transport(transport: *const BleTransport) callconv(.c) u16;
extern fn ra8_ble_unbind_transport() callconv(.c) u16;
extern fn ra8_c6link_is_open(link: *const anyopaque) callconv(.c) bool;
extern fn ra8_c6link_bt_start(link: *anyopaque) callconv(.c) u16;
extern fn ra8_c6link_bt_stop(link: *anyopaque) callconv(.c) u16;
extern fn ra8_c6link_set_hci_rx(link: *anyopaque, cb: ?HciRxFn, ctx: ?*anyopaque) callconv(.c) u16;
extern fn ra8_c6link_hci_send(link: *anyopaque, h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16;
extern fn ra8_c6link_poll(link: *anyopaque, max_transactions: u16, stats: ?*C6LinkStats) callconv(.c) u16;
extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;

const target_seam = if (builtin.os.tag == .freestanding) struct {
    extern fn ra8_esp_hosted_port_rx_pending() callconv(.c) bool;
} else struct {
    fn ra8_esp_hosted_port_rx_pending() bool {
        return true;
    }
};

var s_c6link: ?*anyopaque = null;

fn internalC6linkHciRx(_: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void {
    if (frame == null or len == 0) return;
    const err = ra8_ble_rx_push(frame, len);
    if (err != k_ra8_ok) {
        ra8_log_emit_error_val("BLE", "c6link RX push failed", err);
    }
}

fn internalC6linkHciSend(ctx: ?*anyopaque, h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16 {
    const link = ctx orelse return k_ra8_err_null_ptr;
    const pkt = h4_pkt orelse return k_ra8_err_null_ptr;
    return ra8_c6link_hci_send(link, pkt, len);
}

fn internalC6linkHciPoll(ctx: ?*anyopaque) callconv(.c) u16 {
    const link = ctx orelse return k_ra8_err_null_ptr;
    if (builtin.os.tag == .freestanding) {
        if (!target_seam.ra8_esp_hosted_port_rx_pending()) return k_ra8_ok;
    }
    var stats = C6LinkStats{};
    const err = ra8_c6link_poll(link, k_poll_budget, &stats);
    return if (err == k_ra8_err_hw_timeout) k_ra8_ok else err;
}

pub export fn ble_hci_c6link_init(link_opt: ?*anyopaque) u16 {
    const link = link_opt orelse return k_ra8_err_null_ptr;
    if (!ra8_c6link_is_open(link)) return k_ra8_err_not_initialized;
    if (s_c6link) |prev| {
        if (prev != link and ra8_c6link_is_open(prev)) {
            _ = ra8_c6link_set_hci_rx(prev, null, null);
            _ = ra8_c6link_bt_stop(prev);
        }
    }
    const bt_err = ra8_c6link_bt_start(link);
    if (bt_err != k_ra8_ok) return bt_err;
    const rx_err = ra8_c6link_set_hci_rx(link, internalC6linkHciRx, link);
    if (rx_err != k_ra8_ok) {
        _ = ra8_c6link_bt_stop(link);
        return rx_err;
    }
    const transport = BleTransport{
        .send = internalC6linkHciSend,
        .poll = internalC6linkHciPoll,
        .ctx = link,
    };
    const bind_err = ra8_ble_bind_transport(&transport);
    if (bind_err != k_ra8_ok) {
        _ = ra8_c6link_set_hci_rx(link, null, null);
        _ = ra8_c6link_bt_stop(link);
        return bind_err;
    }
    s_c6link = link;
    return k_ra8_ok;
}

pub export fn ble_hci_c6link_deinit() u16 {
    const unbind_err = ra8_ble_unbind_transport();
    if (s_c6link) |link| {
        if (ra8_c6link_is_open(link)) {
            _ = ra8_c6link_set_hci_rx(link, null, null);
            _ = ra8_c6link_bt_stop(link);
        }
    }
    s_c6link = null;
    return unbind_err;
}

pub export fn ble_hci_c6link_is_bound() bool {
    return s_c6link != null;
}
