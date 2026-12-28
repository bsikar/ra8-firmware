//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the MIPI DSI command functions (RA8FW-630).
//! The pending-RX globals live in mipi_dsi_lifecycle.zig.

const common = @import("../hal_common.zig");
const cmd = @import("../internal/mipi_dsi_cmd.zig");

const tag = "MIPI_DSI";
const base_addr: usize = 0x40346000;

inline fn ra8_mipi_dsi_pending_rx_buffer_ptr() *?[*]u8 {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_pending_rx_buffer_slot.ptr()));
}
inline fn ra8_mipi_dsi_pending_rx_len_ptr() *u16 {
    return @ptrCast(@alignCast(@import("../mipi_dsi_lifecycle.zig").ra8_mipi_dsi_pending_rx_len_slot.ptr()));
}

const Dsi = struct {
    pub const read32 = common.FixedMmio(base_addr).read32;
    pub const write32 = common.FixedMmio(base_addr).write32;
    pub fn errMsg(_: Dsi, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
    pub const errVal = common.Log(tag).errVal;
    pub fn setPendingRx(_: Dsi, buf: [*]u8, len: u16) void {
        ra8_mipi_dsi_pending_rx_buffer_ptr().* = buf;
        ra8_mipi_dsi_pending_rx_len_ptr().* = len;
    }
};

pub fn ra8_mipi_dsi_send_command(c: ?*const cmd.Command) u16 {
    return cmd.sendCommand(Dsi{}, c);
}

pub fn ra8_mipi_dsi_send_short_packet(cmd_id: u8, vc: u8, param0: u8, param1: u8) u16 {
    return cmd.sendShortPacket(Dsi{}, cmd_id, vc, param0, param1);
}

pub fn ra8_mipi_dsi_send_long_packet(cmd_id: u8, vc: u8, data: ?[*]const u8, tx_len: u16, low_power: bool) u16 {
    return cmd.sendLongPacket(Dsi{}, cmd_id, vc, data, tx_len, low_power);
}

pub fn ra8_mipi_dsi_read_packet(cmd_id: u8, vc: u8, param0: u8, param1: u8, p_rx_buffer: ?[*]u8, rx_len: u16) u16 {
    return cmd.readPacket(Dsi{}, cmd_id, vc, param0, param1, p_rx_buffer, rx_len);
}
