//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct MMIO HAL exports for Trigonometric Function Unit (`TFU`, RA4T1; `RA8FW-2683`).

const std = @import("std");
const common = @import("../hal_common.zig");
const tfu = @import("../internal/tfu.zig");
const device_map = @import("ra8_regs").device_map;

pub const SinCos = tfu.SinCos;
pub const Polar = tfu.Polar;
pub const DefaultHw = tfu.DefaultHw;
pub const defaultHw = tfu.defaultHw;
pub const baseAddrFor = tfu.baseAddrFor;

pub fn WithDevice(comptime dev: device_map.Ra8Device, comptime ns: bool) type {
    const base_opt = tfu.baseAddrFor(dev, ns);
    return struct {
        pub const supported: bool = base_opt != null;
        pub const reg_addr: ?usize = base_opt;

        pub fn ra8_tfu_sincos(angle_rad: f32, out: ?*SinCos) u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            const dst = out orelse return common.err_null_ptr;
            return tfu.sincos(common.FixedMmio(base_opt.?){}, angle_rad, dst);
        }

        pub fn ra8_tfu_atan2_hypot(y: f32, x: f32, out: ?*Polar) u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            const dst = out orelse return common.err_null_ptr;
            return tfu.atan2Hypot(common.FixedMmio(base_opt.?){}, y, x, dst);
        }
    };
}

pub const default = WithDevice(tfu.active_device, tfu.periph_ns_alias);
pub const ra8_tfu_sincos = default.ra8_tfu_sincos;
pub const ra8_tfu_atan2_hypot = default.ra8_tfu_atan2_hypot;

test "direct/tfu resolves RA4T1 base and rejects non-TFU MCUs" {
    const D2 = WithDevice(.ra8d2, false);
    const E1 = WithDevice(.ra8e1, false);
    const T1 = WithDevice(.ra4t1, false);
    const T1Ns = WithDevice(.ra4t1, true);

    try std.testing.expect(!D2.supported);
    try std.testing.expect(!E1.supported);
    try std.testing.expectEqual(common.err_not_supported, D2.ra8_tfu_sincos(0.0, null));
    try std.testing.expectEqual(@as(?usize, 0x4002_1000), T1.reg_addr);
    try std.testing.expectEqual(@as(?usize, 0x5002_1000), T1Ns.reg_addr);
    try std.testing.expectEqual(common.err_null_ptr, T1.ra8_tfu_sincos(0.0, null));
    try std.testing.expectEqual(common.err_null_ptr, T1.ra8_tfu_atan2_hypot(1.0, 1.0, null));
}
