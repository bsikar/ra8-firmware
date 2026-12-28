//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_mipi_dsi_soft_reset, hs_clock_start/stop, ulps_enter/exit
//! and waitEq (RA8FW-643), replacing that part
//! of ra8_mipi_dsi. The three lane-state flags are defined here and
//! declared extern in ra8_mipi_dsi_internal; init/deinit in
//! mipi_dsi_lifecycle.zig (RA8FW-645) set them.

const common = @import("../hal_common.zig");
const ln = @import("../internal/mipi_dsi_lanes.zig");

const tag = "MIPI_DSI";
const base_addr: usize = 0x40346000;

inline fn ra8_mipi_dsi_continuous_clock_ptr() *bool {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lanes.zig").ra8_mipi_dsi_continuous_clock_slot.ptr()));
}
inline fn ra8_mipi_dsi_clock_lanes_in_ulps_ptr() *bool {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lanes.zig").ra8_mipi_dsi_clock_lanes_in_ulps_slot.ptr()));
}
inline fn ra8_mipi_dsi_data_lanes_in_ulps_ptr() *bool {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lanes.zig").ra8_mipi_dsi_data_lanes_in_ulps_slot.ptr()));
}

const Dsi = struct {
    pub const read32 = common.FixedMmio(base_addr).read32;
    pub const write32 = common.FixedMmio(base_addr).write32;
    pub fn errMsg(_: Dsi, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
};

const PtrReader = struct {
    reg: *const volatile u32,
    pub fn read(r: PtrReader) u32 {
        return r.reg.*;
    }
};

fn flags() ln.Flags {
    return .{
        .continuous_clock = &ra8_mipi_dsi_continuous_clock_ptr().*,
        .clock_ulps = &ra8_mipi_dsi_clock_lanes_in_ulps_ptr().*,
        .data_ulps = &ra8_mipi_dsi_data_lanes_in_ulps_ptr().*,
    };
}

pub fn ra8_mipi_dsi_soft_reset() u16 {
    return ln.softReset(Dsi{});
}

pub fn ra8_mipi_dsi_hs_clock_start() u16 {
    return ln.hsClockStart(Dsi{}, flags());
}

pub fn ra8_mipi_dsi_hs_clock_stop() u16 {
    return ln.hsClockStop(Dsi{});
}

pub fn ra8_mipi_dsi_ulps_enter(lanes: u8) u16 {
    return ln.ulpsEnter(Dsi{}, flags(), lanes);
}

pub fn ra8_mipi_dsi_ulps_exit(lanes: u8) u16 {
    return ln.ulpsExit(Dsi{}, flags(), lanes);
}
