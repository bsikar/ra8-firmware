//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct MMIO HAL exports for `EDMAC0`/`ETHERC0` (RA8E1; `RA8FW-2683`).

const std = @import("std");
const common = @import("../hal_common.zig");
const etherc0 = @import("../internal/etherc0.zig");
const device_map = @import("ra8_regs").device_map;

pub const Config = etherc0.Config;
pub const DefaultHw = etherc0.DefaultHw;
pub const defaultHw = etherc0.defaultHw;
pub const baseAddrFor = etherc0.baseAddrFor;

pub fn WithDevice(comptime dev: device_map.Ra8Device, comptime ns: bool) type {
    const base_opt = etherc0.baseAddrFor(dev, ns);
    return struct {
        pub const supported: bool = base_opt != null;
        pub const reg_addr: ?usize = base_opt;

        pub fn ra8_etherc0_init(cfg: ?*const Config) u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            const c = cfg orelse return common.err_null_ptr;
            return etherc0.init(common.FixedMmio(base_opt.?){}, c.*);
        }

        pub fn ra8_etherc0_kick_tx() u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            etherc0.kickTx(common.FixedMmio(base_opt.?){});
            return common.ok;
        }

        pub fn ra8_etherc0_kick_rx() u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            etherc0.kickRx(common.FixedMmio(base_opt.?){});
            return common.ok;
        }
    };
}

pub const default = WithDevice(etherc0.active_device, etherc0.periph_ns_alias);
pub const ra8_etherc0_init = default.ra8_etherc0_init;
pub const ra8_etherc0_kick_tx = default.ra8_etherc0_kick_tx;
pub const ra8_etherc0_kick_rx = default.ra8_etherc0_kick_rx;

test "direct/etherc0 resolves RA8E1 base and returns not_supported on other MCUs" {
    const D2 = WithDevice(.ra8d2, false);
    const E1 = WithDevice(.ra8e1, false);
    const E1Ns = WithDevice(.ra8e1, true);
    const T1 = WithDevice(.ra4t1, false);

    try std.testing.expect(!D2.supported);
    try std.testing.expect(!T1.supported);
    try std.testing.expectEqual(common.err_not_supported, D2.ra8_etherc0_kick_tx());
    try std.testing.expectEqual(common.err_not_supported, T1.ra8_etherc0_kick_rx());
    try std.testing.expectEqual(@as(?usize, 0x4035_4000), E1.reg_addr);
    try std.testing.expectEqual(@as(?usize, 0x5035_4000), E1Ns.reg_addr);
    try std.testing.expectEqual(common.err_null_ptr, E1.ra8_etherc0_init(null));
}
