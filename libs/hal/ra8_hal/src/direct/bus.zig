//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct MMIO HAL exports for External Bus Controller (`BUS` / `BSC`; `RA8FW-2683`).

const std = @import("std");
const common = @import("../hal_common.zig");
const bus = @import("../internal/bus.zig");
const device_map = @import("ra8_regs").device_map;

pub const BusWidth = bus.BusWidth;
pub const CsConfig = bus.CsConfig;
pub const BusError = bus.BusError;
pub const DefaultHw = bus.DefaultHw;
pub const defaultHw = bus.defaultHw;
pub const baseAddrFor = bus.baseAddrFor;

pub fn WithDevice(comptime dev: device_map.Ra8Device, comptime ns: bool) type {
    const base = bus.baseAddrFor(dev, ns);
    return struct {
        pub const reg_addr: usize = base;

        pub fn ra8_bus_configure_cs(cfg: ?*const CsConfig) u16 {
            const c = cfg orelse return common.err_null_ptr;
            return bus.configureCs(common.FixedMmio(base){}, c.*);
        }

        pub fn ra8_bus_set_security_attribution(bussar: u32) void {
            bus.setSecurityAttribution(common.FixedMmio(base){}, bussar);
        }

        pub fn ra8_bus_set_arbitration(master_idx: u8, priority_cfg: u16) u16 {
            return bus.setArbitration(common.FixedMmio(base){}, master_idx, priority_cfg);
        }

        pub fn ra8_bus_read_error(master_idx: u8, out: ?*BusError) u16 {
            const dst = out orelse return common.err_null_ptr;
            return bus.readBusError(common.FixedMmio(base){}, master_idx, dst);
        }

        pub fn ra8_bus_clear_error(master_idx: u8) u16 {
            return bus.clearBusError(common.FixedMmio(base){}, master_idx);
        }
    };
}

pub const default = WithDevice(bus.active_device, bus.periph_ns_alias);
pub const ra8_bus_configure_cs = default.ra8_bus_configure_cs;
pub const ra8_bus_set_security_attribution = default.ra8_bus_set_security_attribution;
pub const ra8_bus_set_arbitration = default.ra8_bus_set_arbitration;
pub const ra8_bus_read_error = default.ra8_bus_read_error;
pub const ra8_bus_clear_error = default.ra8_bus_clear_error;

test "direct/bus resolves BUS base across all MCUs and validates null arguments" {
    inline for ([_]device_map.Ra8Device{ .ra8d2, .ra8p1, .ra8e1, .ra4t1 }) |dev| {
        try std.testing.expectEqual(@as(usize, 0x4000_3000), WithDevice(dev, false).reg_addr);
        try std.testing.expectEqual(@as(usize, 0x5000_3000), WithDevice(dev, true).reg_addr);
    }
    try std.testing.expectEqual(common.err_null_ptr, ra8_bus_configure_cs(null));
    try std.testing.expectEqual(common.err_null_ptr, ra8_bus_read_error(0, null));
}
