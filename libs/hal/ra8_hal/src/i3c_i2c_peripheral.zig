//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the I3C legacy-I2C responder via hw_i3c_i2c_peripheral.zig.

const hw = @import("hw_i3c_i2c_peripheral.zig");

export fn ra8_i3c_i2c_peripheral_open(channel: u8, cfg: ?*const hw.Cfg) u16 {
    return hw.open(channel, cfg);
}

export fn ra8_i3c_i2c_peripheral_close(channel: u8) u16 {
    return hw.close(channel);
}

export fn ra8_i3c_i2c_peripheral_send(channel: u8, data: ?[*]const u8, len: u32) u16 {
    return hw.send(channel, data, len);
}

export fn ra8_i3c_i2c_peripheral_receive(channel: u8, buf: ?[*]u8, len: u32) u16 {
    return hw.receive(channel, buf, len);
}

export fn ra8_i3c_i2c_peripheral_status(channel: u8, out_mask: ?*u8) u16 {
    return hw.status(channel, out_mask);
}
