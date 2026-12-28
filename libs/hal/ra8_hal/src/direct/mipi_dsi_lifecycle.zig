//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_mipi_dsi_init / deinit / enter_stop / exit_stop
//! (RA8FW-645). With this the last of ra8_mipi_dsi is in Zig and the C
//! file is gone. The event callback and pending-RX globals are defined
//! here and declared extern in ra8_mipi_dsi_internal for the dispatcher.

const common = @import("../hal_common.zig");
const lc = @import("../internal/mipi_dsi_lifecycle.zig");

const tag = "MIPI_DSI";
const base_addr: usize = 0x40346000;
/// `Ra8Mstp` k_ra8_mstp_mipi_dsi: (k_ra8_mstp_reg_c << 8) | 10.
const mstp_mipi_dsi: u16 = (2 << 8) | 10;

inline fn ra8_mipi_dsi_event_fn_ptr() *?*const anyopaque {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_event_fn_slot.ptr()));
}
inline fn ra8_mipi_dsi_event_ctx_ptr() *?*anyopaque {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_event_ctx_slot.ptr()));
}
inline fn ra8_mipi_dsi_pending_rx_buffer_ptr() *?[*]u8 {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_pending_rx_buffer_slot.ptr()));
}
inline fn ra8_mipi_dsi_pending_rx_len_ptr() *u16 {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_pending_rx_len_slot.ptr()));
}
inline fn ra8_mipi_dsi_mod_initialized_ptr() *bool {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_mod_initialized_slot.ptr()));
}

/// Defined in mipi_dsi_lanes.zig (RA8FW-643).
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
    pub const write32 = common.FixedMmio(base_addr).write32;
    /// RA8_CHECK_NULL_PTR's single log line.
    pub const err = common.Log(tag).err;
    /// Same two log lines RA8_RETURN_ON_ERROR emits.
    pub fn errVal(_: Dsi, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
    pub const info = common.Log(tag).info;
    pub fn mstpEnable(_: Dsi) u16 {
        return common.ra8_mstp_enable(mstp_mipi_dsi);
    }
    pub fn mstpDisable(_: Dsi) u16 {
        return common.ra8_mstp_disable(mstp_mipi_dsi);
    }
};

fn state() lc.State {
    return .{
        .initialized = &ra8_mipi_dsi_mod_initialized_ptr().*,
        .continuous_clock = &ra8_mipi_dsi_continuous_clock_ptr().*,
        .clock_ulps = &ra8_mipi_dsi_clock_lanes_in_ulps_ptr().*,
        .data_ulps = &ra8_mipi_dsi_data_lanes_in_ulps_ptr().*,
        .event_fn = &ra8_mipi_dsi_event_fn_ptr().*,
        .event_ctx = &ra8_mipi_dsi_event_ctx_ptr().*,
        .rx_buffer = &ra8_mipi_dsi_pending_rx_buffer_ptr().*,
        .rx_len = &ra8_mipi_dsi_pending_rx_len_ptr().*,
    };
}

pub fn ra8_mipi_dsi_init(cfg: ?*const lc.Config) u16 {
    return lc.init(Dsi{}, state(), cfg);
}

pub fn ra8_mipi_dsi_deinit() u16 {
    return lc.deinit(Dsi{}, state());
}

pub fn ra8_mipi_dsi_enter_stop() u16 {
    return lc.enterStop(Dsi{}, state());
}

pub fn ra8_mipi_dsi_exit_stop() u16 {
    return lc.exitStop(Dsi{}, state());
}
