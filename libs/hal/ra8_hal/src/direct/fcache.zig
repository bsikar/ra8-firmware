//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct MMIO HAL exports for Flash Cache (`FCACHE`, RA8E1 & RA4T1; `RA8FW-2683`).

const std = @import("std");
const common = @import("../hal_common.zig");
const fcache = @import("../internal/fcache.zig");
const device_map = @import("ra8_regs").device_map;

pub const DefaultHw = fcache.DefaultHw;
pub const defaultHw = fcache.defaultHw;
pub const baseAddrFor = fcache.baseAddrFor;

pub fn WithDevice(comptime dev: device_map.Ra8Device, comptime ns: bool) type {
    const base_opt = fcache.baseAddrFor(dev, ns);
    return struct {
        pub const supported: bool = base_opt != null;
        pub const reg_addr: ?usize = base_opt;

        pub fn ra8_fcache_enable() u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            fcache.enable(common.FixedMmio(base_opt.?){});
            return common.ok;
        }

        pub fn ra8_fcache_disable() u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            fcache.disable(common.FixedMmio(base_opt.?){});
            return common.ok;
        }

        pub fn ra8_fcache_invalidate() u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            return fcache.invalidate(common.FixedMmio(base_opt.?){});
        }

        pub fn ra8_fcache_set_wait_states(wait_states: u8) u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            return fcache.setWaitStates(common.FixedMmio(base_opt.?){}, wait_states);
        }
    };
}

pub const default = WithDevice(fcache.active_device, fcache.periph_ns_alias);
pub const ra8_fcache_enable = default.ra8_fcache_enable;
pub const ra8_fcache_disable = default.ra8_fcache_disable;
pub const ra8_fcache_invalidate = default.ra8_fcache_invalidate;
pub const ra8_fcache_set_wait_states = default.ra8_fcache_set_wait_states;

test "direct/fcache resolves RA8E1 and RA4T1 bases and rejects MRAM MCUs" {
    const D2 = WithDevice(.ra8d2, false);
    const E1 = WithDevice(.ra8e1, false);
    const E1Ns = WithDevice(.ra8e1, true);
    const T1 = WithDevice(.ra4t1, false);

    try std.testing.expect(!D2.supported);
    try std.testing.expectEqual(common.err_not_supported, D2.ra8_fcache_enable());
    try std.testing.expectEqual(@as(?usize, 0x4001_C100), E1.reg_addr);
    try std.testing.expectEqual(@as(?usize, 0x5001_C100), E1Ns.reg_addr);
    try std.testing.expectEqual(@as(?usize, 0x4001_C100), T1.reg_addr);
}
