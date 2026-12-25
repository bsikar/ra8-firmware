//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the static library: every C ABI file `fw_c6link` ships.
//!
//! The pump and dispatcher ABI files sit beside the main membrane rather than
//! inside it because they call the C RPC decoder, which the host test of the
//! membrane does not link.

comptime {
    _ = @import("fw_c6link_wire.zig");
    _ = @import("fw_c6link_pump.zig");
    _ = @import("fw_c6link_dispatch.zig");
    _ = @import("fw_c6link_field.zig");
    _ = @import("fw_c6link_emit.zig");
    _ = @import("fw_c6link_lifecycle.zig");
    _ = @import("fw_c6link_ready.zig");
    _ = @import("fw_c6link_eth.zig");
    _ = @import("fw_c6link_hci.zig");
    _ = @import("fw_c6link_bt.zig");
    _ = @import("fw_c6link_fw.zig");
    _ = @import("fw_c6link_wifi.zig");
    _ = @import("fw_c6link_bare.zig");
    _ = @import("fw_c6link_take.zig");
    _ = @import("fw_c6link_resp.zig");
    _ = @import("fw_c6link_event.zig");
    _ = @import("fw_c6link_consume.zig");
    _ = @import("fw_c6link_call.zig");
    _ = @import("fw_c6link_ap_info.zig");
    _ = @import("fw_c6link_mac.zig");
    _ = @import("fw_c6link_sta.zig");
    _ = @import("fw_c6link_scan.zig");
    _ = @import("fw_c6link_capture.zig");
}
