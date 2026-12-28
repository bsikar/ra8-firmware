//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the MIPI DSI-2 command / ULPS / link-status convenience
//! surface, RA8FW-689. Replaces the last block of
//! ra8_mipi_dsi_dispatch, which is deleted. The packet senders, ULPS
//! entry/exit and link-status getter are the existing Zig exports.

const common = @import("../hal_common.zig");
const cmd = @import("../internal/mipi_dsi_command.zig");
const dsi_cmd = @import("../internal/mipi_dsi_cmd.zig");
const st = @import("../internal/mipi_dsi_status.zig");

const tag = "MIPI_DSI";

const ra8_mipi_dsi_ulps_enter = @import("mipi_dsi_lanes.zig").ra8_mipi_dsi_ulps_enter;
const ra8_mipi_dsi_ulps_exit = @import("mipi_dsi_lanes.zig").ra8_mipi_dsi_ulps_exit;

const dsi_base_addr: usize = 0x40346000;

const DsiHw = struct {
    pub const read32 = common.FixedMmio(dsi_base_addr).read32;
    pub const write32 = common.FixedMmio(dsi_base_addr).write32;
    pub const err = common.Log(tag).err;
    pub fn errMsg(_: DsiHw, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
    pub const errVal = common.Log(tag).errVal;
    pub fn setPendingRx(_: DsiHw, _: [*]u8, _: u16) void {}
};

const Tx = struct {
    pub fn short(_: Tx, dt: u8, vc: u8, p0: u8, p1: u8) u16 {
        return dsi_cmd.sendShortPacket(DsiHw{}, dt, vc, p0, p1);
    }
    pub fn long(_: Tx, dt: u8, vc: u8, data: ?[*]const u8, len: u16, low_power: bool) u16 {
        return dsi_cmd.sendLongPacket(DsiHw{}, dt, vc, data, len, low_power);
    }
    /// RA8_CHECK_NULL_PTR's single log line.
    pub const err = common.Log(tag).err;
};

const tx = Tx{};

pub fn ra8_mipi_dsi_send_command_short(dt: u8, params: ?*const [2]u8) u16 {
    return cmd.sendShort(tx, dt, params);
}

pub fn ra8_mipi_dsi_send_command_long(dt: u8, payload: ?[*]const u8, len: u16) u16 {
    return cmd.sendLong(tx, dt, payload, len);
}

pub fn ra8_mipi_dsi_send_command_payload(packet_type: u8, payload: ?[*]const u8, len: u16) u16 {
    return cmd.sendPayload(tx, packet_type, payload, len);
}

pub fn ra8_mipi_dsi_enter_ulps() u16 {
    return ra8_mipi_dsi_ulps_enter(cmd.lane_all);
}

pub fn ra8_mipi_dsi_exit_ulps() u16 {
    return ra8_mipi_dsi_ulps_exit(cmd.lane_all);
}

pub fn ra8_mipi_dsi_get_link_status(out: ?*st.LinkStatus) u16 {
    return st.linkStatusGet(DsiHw{}, out);
}
