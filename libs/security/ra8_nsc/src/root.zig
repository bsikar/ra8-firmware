//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root compilation unit for `libs/security/ra8_nsc`.

const std = @import("std");
const nsc_options = @import("nsc_options");

fn hasModule(comptime name: []const u8) bool {
    for (nsc_options.modules) |m| {
        if (std.mem.eql(u8, m, name)) return true;
    }
    return false;
}

comptime {
    if (hasModule("cgc")) _ = @import("ra8_nsc_cgc.zig");
    if (hasModule("comms")) _ = @import("ra8_nsc_comms.zig");
    if (hasModule("drw")) _ = @import("ra8_nsc_drw.zig");
    if (hasModule("dualcore")) _ = @import("ra8_nsc_dualcore.zig");
    if (hasModule("eth")) _ = @import("ra8_nsc_eth.zig");
    if (hasModule("io")) _ = @import("ra8_nsc_io.zig");
    if (hasModule("key_vault")) _ = @import("ra8_nsc_key_vault.zig");
    if (hasModule("log")) _ = @import("ra8_nsc_log.zig");
    if (hasModule("lpm")) _ = @import("ra8_nsc_lpm.zig");
    if (hasModule("ota")) _ = @import("ra8_nsc_ota.zig");
    if (hasModule("panel")) _ = @import("ra8_nsc_panel.zig");
    if (hasModule("periph_init")) _ = @import("ra8_nsc_periph_init.zig");
    if (hasModule("wdt")) _ = @import("ra8_nsc_wdt.zig");
    if (hasModule("xspi")) _ = @import("ra8_nsc_xspi.zig");
}
