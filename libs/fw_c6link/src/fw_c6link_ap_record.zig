//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Copy one decoded `schema.WifiApRecord` into the public `fw_c6link_ap_info_t`.

const ra8_c6proto = @import("ra8_c6proto");
const field = @import("fw_c6link_field.zig");
const header = @import("c6link_rpc_c.zig");

const c = header.c;
const schema = ra8_c6proto.schema;

/// Fill `out` from `rec`. Oversized text and short addresses are bounded by
/// `fw_c6link_field`.
pub fn fill(out: *c.fw_c6link_ap_info_t, rec: *const schema.WifiApRecord) void {
    out.ssid_len = field.copyStrSlice(&out.ssid, rec.ssid.slice());
    out.channel = @truncate(rec.primary);
    out.rssi = @truncate(rec.rssi);
    out.authmode = rec.authmode;
    _ = field.copyMacSlice(@ptrCast(&out.bssid), rec.bssid.slice());
}
