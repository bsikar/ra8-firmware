//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` MIPI CSI/DSI/PHY ABI.

const hal_common = @import("../hal_common.zig");
const hal_abi = @import("../ra8_hal.zig").abi;
const csi_info = @import("../internal/mipi_csi_info.zig");
const dsi_lc = @import("../internal/mipi_dsi_lifecycle.zig");
const phy_mod = @import("../internal/mipi_phy.zig");

pub const CsiModuleInfo = csi_info.ModuleInfo;
pub const DsiConfig = dsi_lc.Config;
pub const PhyConfig = phy_mod.Config;

pub const csi = struct {
    inline fn ra8_mipi_csi_set_data_type_filter(low_mask: u32, high_mask: u32) u16 {
        return @import("../direct.zig").ra8_mipi_csi_set_data_type_filter(low_mask, high_mask);
    }
    inline fn ra8_mipi_csi_get_status(out_mask: ?*u32) u16 {
        return @import("../direct.zig").ra8_mipi_csi_get_status(out_mask);
    }
    inline fn ra8_mipi_csi_clear_status(mask: u32) u16 {
        return @import("../direct.zig").ra8_mipi_csi_clear_status(mask);
    }
    inline fn ra8_mipi_csi_set_rx_irq_enable(mask: u32) u16 {
        return @import("../direct.zig").ra8_mipi_csi_set_rx_irq_enable(mask);
    }
    inline fn ra8_mipi_csi_get_module_irq_status(out_mask: ?*u32) u16 {
        return @import("../direct.zig").ra8_mipi_csi_get_module_irq_status(out_mask);
    }
    inline fn ra8_mipi_csi_get_module_info(out: ?*CsiModuleInfo) u16 {
        return @import("../direct.zig").ra8_mipi_csi_get_module_info(out);
    }
    inline fn ra8_mipi_csi_set_virtual_channels(vc_mask: u16) u16 {
        return @import("../direct.zig").ra8_mipi_csi_set_virtual_channels(vc_mask);
    }

    pub const setDataTypeFilter = ra8_mipi_csi_set_data_type_filter;

    pub fn getStatus(out_mask: *u32) u16 {
        return ra8_mipi_csi_get_status(out_mask);
    }

    pub const clearStatus = ra8_mipi_csi_clear_status;

    pub const setRxIrqEnable = ra8_mipi_csi_set_rx_irq_enable;

    pub fn getModuleIrqStatus(out_mask: *u32) u16 {
        return ra8_mipi_csi_get_module_irq_status(out_mask);
    }

    pub fn getModuleInfo(out: *CsiModuleInfo) u16 {
        return ra8_mipi_csi_get_module_info(out);
    }

    pub const setVirtualChannels = ra8_mipi_csi_set_virtual_channels;
};

pub const dsi = struct {
    const ra8_mipi_dsi_init = hal_abi.ra8_mipi_dsi_init;
    inline fn ra8_mipi_dsi_deinit() u16 {
        return @import("../direct.zig").ra8_mipi_dsi_deinit();
    }
    inline fn ra8_mipi_dsi_soft_reset() u16 {
        return @import("../direct.zig").ra8_mipi_dsi_soft_reset();
    }
    const ra8_mipi_dsi_hs_clock_start = hal_abi.ra8_mipi_dsi_hs_clock_start;
    inline fn ra8_mipi_dsi_hs_clock_stop() u16 {
        return @import("../direct.zig").ra8_mipi_dsi_hs_clock_stop();
    }
    inline fn ra8_mipi_dsi_send_short_packet(cmd_id: u8, vc: u8, param0: u8, param1: u8) u16 {
        return @import("../direct.zig").ra8_mipi_dsi_send_short_packet(cmd_id, vc, param0, param1);
    }
    inline fn ra8_mipi_dsi_send_long_packet(cmd_id: u8, vc: u8, data: ?[*]const u8, tx_len: u16, low_power: bool) u16 {
        return @import("../direct.zig").ra8_mipi_dsi_send_long_packet(cmd_id, vc, data, tx_len, low_power);
    }
    inline fn ra8_mipi_dsi_read_packet(cmd_id: u8, vc: u8, param0: u8, param1: u8, rx: ?[*]u8, rx_len: u16) u16 {
        return @import("../direct.zig").ra8_mipi_dsi_read_packet(cmd_id, vc, param0, param1, rx, rx_len);
    }
    inline fn ra8_mipi_dsi_enter_ulps() u16 {
        return @import("../direct.zig").ra8_mipi_dsi_enter_ulps();
    }
    inline fn ra8_mipi_dsi_exit_ulps() u16 {
        return @import("../direct.zig").ra8_mipi_dsi_exit_ulps();
    }
    inline fn ra8_mipi_dsi_get_status(out_mask: ?*u32) u16 {
        return @import("../direct.zig").ra8_mipi_dsi_get_status(out_mask);
    }
    inline fn ra8_mipi_dsi_clear_status(mask: u32) u16 {
        return @import("../direct.zig").ra8_mipi_dsi_clear_status(mask);
    }
    inline fn ra8_mipi_dsi_video_stop() u16 {
        return @import("../direct.zig").ra8_mipi_dsi_video_stop();
    }

    pub fn init(cfg: *const DsiConfig) u16 {
        return ra8_mipi_dsi_init(cfg);
    }

    pub const deinit = ra8_mipi_dsi_deinit;

    pub const softReset = ra8_mipi_dsi_soft_reset;

    pub const hsClockStart = ra8_mipi_dsi_hs_clock_start;

    pub const hsClockStop = ra8_mipi_dsi_hs_clock_stop;

    pub const sendShortPacket = ra8_mipi_dsi_send_short_packet;

    pub fn sendLongPacket(cmd_id: u8, vc: u8, data: []const u8, low_power: bool) u16 {
        return ra8_mipi_dsi_send_long_packet(cmd_id, vc, data.ptr, @intCast(data.len), low_power);
    }

    pub fn readPacket(cmd_id: u8, vc: u8, param0: u8, param1: u8, rx: []u8) u16 {
        return ra8_mipi_dsi_read_packet(cmd_id, vc, param0, param1, rx.ptr, @intCast(rx.len));
    }

    pub const enterUlps = ra8_mipi_dsi_enter_ulps;

    pub const exitUlps = ra8_mipi_dsi_exit_ulps;

    pub fn getStatus(out_mask: *u32) u16 {
        return ra8_mipi_dsi_get_status(out_mask);
    }

    pub const clearStatus = ra8_mipi_dsi_clear_status;

    pub const videoStop = ra8_mipi_dsi_video_stop;
};

pub const phy = struct {
    const ra8_mipi_phy_init = hal_abi.ra8_mipi_phy_init;
    inline fn ra8_mipi_phy_deinit() u16 {
        const target = @import("../direct/mipi_phy.zig").ra8_mipi_phy_deinit;
        return hal_common.coerceRet(u16, target());
    }
    inline fn ra8_mipi_phy_reset() u16 {
        const target = @import("../direct/mipi_phy.zig").ra8_mipi_phy_reset;
        return hal_common.coerceRet(u16, target());
    }
    inline fn ra8_mipi_phy_get_status(_p0: ?*u32) u16 {
        const target = @import("../direct/mipi_phy.zig").ra8_mipi_phy_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    inline fn ra8_mipi_phy_is_ldo_stable() bool {
        const target = @import("../direct/mipi_phy.zig").ra8_mipi_phy_is_ldo_stable;
        return hal_common.coerceRet(bool, target());
    }
    inline fn ra8_mipi_phy_is_pll_locked() bool {
        const target = @import("../direct/mipi_phy.zig").ra8_mipi_phy_is_pll_locked;
        return hal_common.coerceRet(bool, target());
    }
    inline fn ra8_mipi_phy_wait_ready() u16 {
        const target = @import("../direct/mipi_phy.zig").ra8_mipi_phy_wait_ready;
        return hal_common.coerceRet(u16, target());
    }
    inline fn ra8_mipi_phy_set_lane_count(_p0: u8) u16 {
        const target = @import("../direct/mipi_phy.zig").ra8_mipi_phy_set_lane_count;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    inline fn ra8_mipi_phy_get_lane_count() u8 {
        const target = @import("../direct/mipi_phy.zig").ra8_mipi_phy_get_lane_count;
        return hal_common.coerceRet(u8, target());
    }
    inline fn ra8_mipi_phy_get_state() u8 {
        return @import("../direct.zig").ra8_mipi_phy_get_state();
    }

    pub fn init(cfg: *const PhyConfig) u16 {
        return ra8_mipi_phy_init(cfg);
    }

    pub const deinit = ra8_mipi_phy_deinit;

    pub const reset = ra8_mipi_phy_reset;

    pub fn getStatus(out_mask: *u32) u16 {
        return ra8_mipi_phy_get_status(out_mask);
    }

    pub const isLdoStable = ra8_mipi_phy_is_ldo_stable;

    pub const isPllLocked = ra8_mipi_phy_is_pll_locked;

    pub const waitReady = ra8_mipi_phy_wait_ready;

    pub const setLaneCount = ra8_mipi_phy_set_lane_count;

    pub const getLaneCount = ra8_mipi_phy_get_lane_count;

    pub const getState = ra8_mipi_phy_get_state;
};

test "mipi facade exposes csi, dsi, and phy namespaces" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(csi, "getStatus"));
    try std.testing.expect(@hasDecl(dsi, "sendLongPacket"));
    try std.testing.expect(@hasDecl(phy, "waitReady"));
}
