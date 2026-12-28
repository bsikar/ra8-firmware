//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the static library: every C ABI file `fw_c6link` ships.

pub const arena = @import("fw_c6link_arena.zig");
pub const wire = @import("fw_c6link_wire.zig");
pub const pump = @import("fw_c6link_pump.zig");
pub const dispatch = @import("fw_c6link_dispatch.zig");
pub const field = @import("fw_c6link_field.zig");
pub const emit = @import("fw_c6link_emit.zig");
pub const lifecycle = @import("fw_c6link_lifecycle.zig");
pub const ready = @import("fw_c6link_ready.zig");
pub const eth = @import("fw_c6link_eth.zig");
pub const hci = @import("fw_c6link_hci.zig");
pub const bt = @import("fw_c6link_bt.zig");
pub const fw = @import("fw_c6link_fw.zig");
pub const wifi = @import("fw_c6link_wifi.zig");
pub const bare = @import("fw_c6link_bare.zig");
pub const take = @import("fw_c6link_take.zig");
pub const resp = @import("fw_c6link_resp.zig");
pub const event = @import("fw_c6link_event.zig");
pub const consume = @import("fw_c6link_consume.zig");
pub const call = @import("fw_c6link_call.zig");
pub const ap_info = @import("fw_c6link_ap_info.zig");
pub const mac = @import("fw_c6link_mac.zig");
pub const sta = @import("fw_c6link_sta.zig");
pub const scan = @import("fw_c6link_scan.zig");
pub const capture = @import("fw_c6link_capture.zig");
pub const tlv = @import("internal/tlv.zig");

comptime {
    _ = wire;
    _ = pump;
    _ = dispatch;
    _ = field;
    _ = emit;
    _ = lifecycle;
    _ = ready;
    _ = eth;
    _ = hci;
    _ = bt;
    _ = fw;
    _ = wifi;
    _ = bare;
    _ = take;
    _ = resp;
    _ = event;
    _ = consume;
    _ = call;
    _ = ap_info;
    _ = mac;
    _ = sta;
    _ = scan;
    _ = capture;
}

const builtin = @import("builtin");

pub fn exportIoBridge() void {
    if (!builtin.is_test) {
        @export(&eth.fw_c6link_eth_send, .{ .name = "fw_c6link_eth_send" });
        @export(&ready.fw_c6link_poll, .{ .name = "fw_c6link_poll" });
    }
}
