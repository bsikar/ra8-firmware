//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `fw_wifi` (zero internal C-ABI externs/exports).

pub const impl = @import("internal/root.zig");
pub const types = @import("fw_wifi_types.zig");
pub const wifi = @import("wifi.zig");
pub const c6link = @import("wifi_c6link.zig");

pub const mac_bytes = impl.mac_bytes;
pub const Mac = impl.Mac;
pub const Lease = impl.Lease;
pub const IpBindFn = types.IpBindFn;
pub const Backend = types.Backend;
pub const Config = types.Config;
pub const Wifi = wifi.Wifi;

/// Compatibility namespace (direct Zig functions, zero C-ABI indirection).
pub const abi = struct {
    pub const ra8_wifi_backend_c6link = c6link.ra8_wifi_backend_c6link;
    pub fn fw_wifi_c6link_setup(self: ?*anyopaque, cfg: ?*const anyopaque, out_wcfg: ?*anyopaque) u16 {
        return c6link.fw_wifi_c6link_setup(@ptrCast(@alignCast(self)), @ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out_wcfg)));
    }
    pub fn fw_wifi_init(w: ?*anyopaque, cfg: ?*const anyopaque) u16 {
        return wifi.fw_wifi_init(@ptrCast(@alignCast(w)), @ptrCast(@alignCast(cfg)));
    }
    pub fn fw_wifi_deinit(w: ?*anyopaque) u16 {
        return wifi.fw_wifi_deinit(@ptrCast(@alignCast(w)));
    }
    pub fn fw_wifi_connect(w: ?*anyopaque, ssid: ?[*:0]const u8, psk: ?[*:0]const u8) u16 {
        return wifi.fw_wifi_connect(@ptrCast(@alignCast(w)), ssid, psk);
    }
    pub fn fw_wifi_disconnect(w: ?*anyopaque) u16 {
        return wifi.fw_wifi_disconnect(@ptrCast(@alignCast(w)));
    }
    pub fn fw_wifi_wait_ip(w: ?*anyopaque, out: ?*anyopaque) u16 {
        return wifi.fw_wifi_wait_ip(@ptrCast(@alignCast(w)), @ptrCast(@alignCast(out)));
    }
    pub fn fw_wifi_get_ip(w: ?*const anyopaque, out: ?*anyopaque) u16 {
        return wifi.fw_wifi_get_ip(@ptrCast(@alignCast(w)), @ptrCast(@alignCast(out)));
    }
    pub fn fw_wifi_status(w: ?*const anyopaque, out: ?*anyopaque) u16 {
        return wifi.fw_wifi_status(@ptrCast(@alignCast(w)), @ptrCast(@alignCast(out)));
    }
    pub fn fw_wifi_poll(w: ?*anyopaque, out: ?*u8) u16 {
        return wifi.fw_wifi_poll(@ptrCast(@alignCast(w)), out);
    }
    pub fn fw_wifi_get_mac(w: ?*anyopaque, out: ?*anyopaque) u16 {
        return wifi.fw_wifi_get_mac(@ptrCast(@alignCast(w)), @ptrCast(@alignCast(out)));
    }
    pub fn fw_wifi_get_ap(w: ?*anyopaque, out: ?*anyopaque) u16 {
        return wifi.fw_wifi_get_ap(@ptrCast(@alignCast(w)), @ptrCast(@alignCast(out)));
    }
    pub fn fw_wifi_scan(w: ?*anyopaque, out: ?*anyopaque, max: u16, count: ?*u16) u16 {
        return wifi.fw_wifi_scan(@ptrCast(@alignCast(w)), @ptrCast(@alignCast(out)), max, count);
    }
};

test "fw_wifi facade re-exports expected MAC length and types" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(usize, 6), mac_bytes);
    try testing.expectEqual(@sizeOf(impl.Mac), @sizeOf(Mac));
    try testing.expectEqual(@sizeOf(types.Config), @sizeOf(Config));
}
