//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct MMIO HAL exports for 12-bit SAR ADC (`ADC12`, RA8E1 & RA4T1; `RA8FW-2683`).

const std = @import("std");
const common = @import("../hal_common.zig");
const adc12 = @import("../internal/adc12.zig");
const device_map = @import("ra8_regs").device_map;

pub const Config = adc12.Config;
pub const DefaultHw = adc12.DefaultHw;
pub const defaultHw = adc12.defaultHw;
pub const baseAddrFor = adc12.baseAddrFor;

pub fn WithDevice(comptime dev: device_map.Ra8Device, comptime ns: bool) type {
    const base_opt = adc12.baseAddrFor(dev, ns);
    return struct {
        pub const supported: bool = base_opt != null;
        pub const reg_addr: ?usize = base_opt;

        pub fn ra8_adc12_init(cfg: ?*const Config) u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            const c = cfg orelse return common.err_null_ptr;
            return adc12.init(common.FixedMmio(base_opt.?){}, c.*);
        }

        pub fn ra8_adc12_start_and_read(channel: u8, out_raw: ?*u16) u16 {
            if (comptime base_opt == null) return common.err_not_supported;
            const dst = out_raw orelse return common.err_null_ptr;
            return adc12.startAndRead(common.FixedMmio(base_opt.?){}, channel, dst);
        }
    };
}

pub const default = WithDevice(adc12.active_device, adc12.periph_ns_alias);
pub const ra8_adc12_init = default.ra8_adc12_init;
pub const ra8_adc12_start_and_read = default.ra8_adc12_start_and_read;

test "direct/adc12 resolves RA8E1 and RA4T1 bases and rejects ADC16H MCUs" {
    const D2 = WithDevice(.ra8d2, false);
    const E1 = WithDevice(.ra8e1, false);
    const E1Ns = WithDevice(.ra8e1, true);
    const T1 = WithDevice(.ra4t1, false);

    try std.testing.expect(!D2.supported);
    try std.testing.expectEqual(common.err_not_supported, D2.ra8_adc12_init(null));
    try std.testing.expectEqual(@as(?usize, 0x4033_2000), E1.reg_addr);
    try std.testing.expectEqual(@as(?usize, 0x5033_2000), E1Ns.reg_addr);
    try std.testing.expectEqual(@as(?usize, 0x4017_0000), T1.reg_addr);
    try std.testing.expectEqual(common.err_null_ptr, T1.ra8_adc12_init(null));
    try std.testing.expectEqual(common.err_null_ptr, T1.ra8_adc12_start_and_read(0, null));
}
