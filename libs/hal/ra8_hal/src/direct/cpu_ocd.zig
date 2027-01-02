//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct MMIO HAL exports for `CPU_OCD` / CoreSight ETM trace control (`RA8FW-2683`).

const std = @import("std");
const common = @import("../hal_common.zig");
const cpu_ocd = @import("../internal/cpu_ocd.zig");
const device_map = @import("ra8_regs").device_map;

pub const DefaultHw = cpu_ocd.DefaultHw;
pub const defaultHw = cpu_ocd.defaultHw;
pub const baseAddrFor = cpu_ocd.baseAddrFor;

pub fn WithDevice(comptime dev: device_map.Ra8Device, comptime ns: bool) type {
    const base = cpu_ocd.baseAddrFor(dev, ns);
    return struct {
        pub const reg_addr: usize = base;

        pub fn ra8_cpu_ocd_unlock() void {
            cpu_ocd.unlock(common.FixedMmio(base){});
        }

        pub fn ra8_cpu_ocd_lock() void {
            cpu_ocd.lock(common.FixedMmio(base){});
        }

        pub fn ra8_cpu_ocd_is_locked() bool {
            return cpu_ocd.isLocked(common.FixedMmio(base){});
        }

        pub fn ra8_cpu_ocd_configure_trace_clock(enable: bool, div_code: u8) u16 {
            return cpu_ocd.configureTraceClock(common.FixedMmio(base){}, enable, div_code);
        }

        pub fn ra8_cpu_ocd_set_trace_enabled(enable: bool) void {
            cpu_ocd.setTraceEnabled(common.FixedMmio(base){}, enable);
        }
    };
}

pub const default = WithDevice(cpu_ocd.active_device, cpu_ocd.periph_ns_alias);
pub const ra8_cpu_ocd_unlock = default.ra8_cpu_ocd_unlock;
pub const ra8_cpu_ocd_lock = default.ra8_cpu_ocd_lock;
pub const ra8_cpu_ocd_is_locked = default.ra8_cpu_ocd_is_locked;
pub const ra8_cpu_ocd_configure_trace_clock = default.ra8_cpu_ocd_configure_trace_clock;
pub const ra8_cpu_ocd_set_trace_enabled = default.ra8_cpu_ocd_set_trace_enabled;

test "direct/cpu_ocd resolves CPU_OCD base across all MCUs and validates div_code" {
    inline for ([_]device_map.Ra8Device{ .ra8d2, .ra8p1, .ra8e1, .ra4t1 }) |dev| {
        try std.testing.expectEqual(@as(usize, 0x4001_1000), WithDevice(dev, false).reg_addr);
        try std.testing.expectEqual(@as(usize, 0x5001_1000), WithDevice(dev, true).reg_addr);
    }
    try std.testing.expectEqual(common.err_invalid_arg, ra8_cpu_ocd_configure_trace_clock(true, 8));
}
